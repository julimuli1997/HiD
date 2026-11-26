"""Local MT provider: direct HU<->DE OPUS-MT (Marian) pair in CTranslate2.

Why this pair and not Argos/LibreTranslate is recorded in ADR-003: there is no
direct ``hu<->de`` Argos package (only an English pivot), and the Argos stack
imports torch (610 MiB resident before the first word). This adapter is therefore
a thin, deliberately boring wrapper around two on-disk int8 models.

Two defects from the benchmark are encoded here, because both ship silently as
*fluent-looking garbage* rather than as an error:

1. **Marian needs the source sentence closed with ``</s>``.** The CT2 conversion
   writes ``add_source_eos=false``, so the token is never added by the runtime and
   the decoder loops ("danke, danke, danke…") at int8, int8_float32 *and* float32.
2. **``decoder_start_token`` must be ``<pad>``**, not ``</s>``; the symptom is
   identical and it looks like a quantisation problem, which it is not. A model
   directory that fails this check is refused at load time instead.

Fail-closed rules: an incomplete cache, a failed load or a decode exception is
``mt.provider_unavailable`` — never an empty string, never another engine, and never
a network fetch. Decoding runs in a worker thread under a lock: one int8 decode at a
time, because two at ``cpu_threads=2`` on this host double the latency.
"""

from __future__ import annotations

import asyncio
import json
import logging
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final, Protocol

from ..errors import BrokerError
from ..obs import log_event
from .base import MTResult, ProviderError

logger = logging.getLogger("speech_broker.providers.local_mt")

#: Locale pair -> model directory name under the cache root.
DIRECTIONS: Final[dict[tuple[str, str], str]] = {
    ("hu-HU", "de-DE"): "hu-de",
    ("de-DE", "hu-HU"): "de-hu",
}

#: Everything a convertible CT2 Marian directory must contain to be usable here.
REQUIRED_FILES: Final[tuple[str, ...]] = (
    "model.bin", "config.json", "shared_vocabulary.json", "source.spm", "target.spm",
)

SOURCE_EOS: Final[str] = "</s>"
DECODER_START_TOKEN: Final[str] = "<pad>"
DEFAULT_BEAM_SIZE: Final[int] = 4          # measured: 99 ms p50, max 137 ms
MAX_DECODING_LENGTH: Final[int] = 256


class MTBackend(Protocol):
    """The two calls this adapter needs from CTranslate2."""

    def translate(self, tokens: list[str], beam_size: int) -> list[str]: ...


class Tokenizer(Protocol):
    """The two calls this adapter needs from sentencepiece (strings, not ids)."""

    def encode(self, text: str) -> list[str]: ...

    def decode(self, tokens: list[str]) -> str: ...


@dataclass
class MTModelFiles:
    """The on-disk contract of one direction: files plus the conversion config."""

    root: Path

    def missing(self) -> list[str]:
        return [name for name in REQUIRED_FILES if not (self.root / name).is_file()]

    def config(self) -> dict[str, Any]:
        return json.loads((self.root / "config.json").read_text(encoding="utf-8"))


# --------------------------------------------------------------------------- #
# Real backends (lazy imports: the module must import without CT2 installed)
# --------------------------------------------------------------------------- #
class _CTranslate2Backend:
    __slots__ = ("_translator",)

    def __init__(self, translator: Any) -> None:
        self._translator = translator

    def translate(self, tokens: list[str], beam_size: int) -> list[str]:
        result = self._translator.translate_batch(
            [tokens], beam_size=beam_size, max_decoding_length=MAX_DECODING_LENGTH)
        return [str(token) for token in result[0].hypotheses[0]]


class _SentencePiece:
    __slots__ = ("_sp",)

    def __init__(self, processor: Any) -> None:
        self._sp = processor

    def encode(self, text: str) -> list[str]:
        return list(self._sp.encode(text, out_type=str))

    def decode(self, tokens: list[str]) -> str:
        return str(self._sp.decode(tokens))


def _load_backend(model_dir: Path, threads: int) -> MTBackend:  # pragma: no cover - real model
    import ctranslate2  # noqa: PLC0415 - optional dependency, imported where used

    translator = ctranslate2.Translator(
        str(model_dir), device="cpu", compute_type="int8",
        inter_threads=1, intra_threads=threads)
    return _CTranslate2Backend(translator)


def _load_tokenizer(path: Path) -> Tokenizer:  # pragma: no cover - real model
    import sentencepiece as spm  # noqa: PLC0415 - optional dependency

    return _SentencePiece(spm.SentencePieceProcessor(model_file=str(path)))


# --------------------------------------------------------------------------- #
# Provider
# --------------------------------------------------------------------------- #
class LocalMT:
    """Both directions of the direct pair, resident and read-only."""

    name = "local:opus-mt/hu-de+de-hu-int8"

    def __init__(self, mt_dir: Path | str, *, threads: int = 2,
                 beam_size: int = DEFAULT_BEAM_SIZE,
                 backend_factory: Callable[[Path, int], MTBackend] | None = None,
                 sp_factory: Callable[[Path], Tokenizer] | None = None) -> None:
        self._root = Path(mt_dir)
        self._threads = threads
        self._beam_size = beam_size
        self._backend_factory = backend_factory or _load_backend
        self._sp_factory = sp_factory or _load_tokenizer
        self._lock = threading.Lock()
        self._models: dict[str, tuple[MTBackend, Tokenizer, Tokenizer]] = {}
        self._error: str | None = None
        self.detail: str = "ready"
        self._load()

    # -- readiness ---------------------------------------------------------
    @property
    def ready(self) -> bool:
        return self._error is None

    @property
    def threads(self) -> int:
        return self._threads

    def _unavailable(self, detail: str) -> None:
        self._error = detail
        self.detail = detail
        log_event(logger, "mt.local_unavailable", stage="mt", code="mt.provider_unavailable",
                  reason=detail, status="error")

    def _load(self) -> None:
        """Validate both directions, then keep both resident (load is 0.23-0.29 s)."""
        for direction in ("hu-de", "de-hu"):
            files = MTModelFiles(root=self._root / direction)
            missing = files.missing()
            if missing:
                self._unavailable("missing_model_files")
                return
            try:
                config = files.config()
            except Exception:  # noqa: BLE001 - a corrupt file is an unavailable model
                self._unavailable("bad_conversion")
                return
            if config.get("decoder_start_token") != DECODER_START_TOKEN:
                self._unavailable("bad_conversion")
                return
        for direction in ("hu-de", "de-hu"):
            root = self._root / direction
            started = time.perf_counter()
            try:
                backend = self._backend_factory(root, self._threads)
                source = self._sp_factory(root / "source.spm")
                target = self._sp_factory(root / "target.spm")
            except Exception:  # noqa: BLE001 - refuse to serve a half-loaded pair
                self._unavailable("load_failed")
                return
            self._models[direction] = (backend, source, target)
            log_event(logger, "mt.local_loaded", stage="mt", engine=direction,
                      ms=round((time.perf_counter() - started) * 1000, 1),
                      threads=self._threads, status="ok")

    # -- translation -------------------------------------------------------
    async def translate(self, *, text: str, source_locale: str, target_locale: str,
                        deadline_s: float) -> MTResult:
        direction = DIRECTIONS.get((source_locale, target_locale))
        if direction is None:
            raise ProviderError("mt.unsupported_pair")
        stripped = text.strip()
        if not stripped:
            raise ProviderError("mt.empty_text")
        if not self.ready:
            raise ProviderError("mt.provider_unavailable", detail=self.detail)
        started = time.perf_counter()
        try:
            translated = await asyncio.to_thread(self._translate_blocking, direction, stripped)
        except (ProviderError, BrokerError):
            raise
        except Exception:  # noqa: BLE001 - any decode fault is an unavailable provider
            log_event(logger, "mt.local_decode_failed", stage="mt",
                      code="mt.provider_unavailable", status="error")
            raise ProviderError("mt.provider_unavailable", detail="decode_failed") from None
        return MTResult(
            text=translated,
            engine=f"local:opus-mt-{direction}-int8",
            latency_ms=max(0, int((time.perf_counter() - started) * 1000)),
            attempts=1,
        )

    def _translate_blocking(self, direction: str, text: str) -> str:
        with self._lock:
            backend, source, target = self._models[direction]
            # The regression that matters: Marian's decoder loops without it.
            tokens = source.encode(text) + [SOURCE_EOS]
            return target.decode(backend.translate(tokens, self._beam_size)).strip()


__all__ = ["LocalMT", "MTModelFiles", "DIRECTIONS", "REQUIRED_FILES", "SOURCE_EOS",
           "DECODER_START_TOKEN"]
