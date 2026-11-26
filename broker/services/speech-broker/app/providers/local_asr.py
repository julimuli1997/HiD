"""Local ASR provider: faster-whisper (int8, CPU) over one bounded turn buffer.

Speech never leaves this host: the turn's PCM is accumulated in memory, decoded
once at ``end`` and released. There is no streaming recogniser, so this provider
emits **no** ``asr.partial`` -- inventing one would be inventing text. The client
lane compensates from its own VAD truth (SPEECH-V1-LOCAL-DELTA §2).

Hard-won details from the benchmark, each a way to lose a turn silently:

* **decode from a float32 array, not a file.** faster-whisper's own decoding uses
  PyAV, and ``av>=19`` with faster-whisper <=1.2.1 raises
  ``TypeError: open() got an unexpected keyword argument 'metadata_errors'``.
* **``vad_filter=False``.** The client already VAD-gated the audio; a second gate
  turns real speech into ``asr.no_speech``.
* **``cpu_threads`` = 2 on this host**, not the core count: 4 threads measured
  *slower* under load, and the unit caps CPU with ``CPUQuota``.
* **The locale ``initial_prompt`` is part of the model** (-9.4 pp WER overall).
* **One decode at a time**, enforced by a lock: a second concurrent decode on a
  2-core box doubles both latencies.

A missing file, a failed load or a decode exception is ``asr.provider_unavailable``;
no engine is substituted and nothing is fetched from the network.
"""

from __future__ import annotations

import asyncio
import logging
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final

from ..config import PCM_CAP_BYTES, SAMPLE_RATE_HZ, FRAME_BYTES
from ..obs import log_event
from .base import ProviderError

logger = logging.getLogger("speech_broker.providers.local_asr")

#: Measured with these exact strings: -9.4 pp WER overall, -9.4 pp Hungarian.
ASR_PROMPTS: Final[dict[str, str]] = {
    "hu-HU": "Magyar nyelvű beszélgetés. Kovács úr, főpályaudvar, vonat, jegy, forint.",
    "de-DE": "Deutschsprachiges Gespräch. Herr Kovács, Hauptbahnhof, Zug, Fahrkarte, Forint.",
}

WHISPER_LANGUAGE: Final[dict[str, str]] = {"hu-HU": "hu", "de-DE": "de"}

#: A usable faster-whisper snapshot directory (model.bin is the weights).
REQUIRED_FILES: Final[tuple[str, ...]] = (
    "model.bin", "config.json", "tokenizer.json", "vocabulary.txt",
)

DEFAULT_BEAM_SIZE: Final[int] = 5
SAMPLE_BYTES: Final[int] = 2            # PCM16
_INT16_SCALE: Final[float] = 32768.0
_INT16_DTYPE: Final[str] = "<i2"


@dataclass
class WhisperModelFiles:
    root: Path

    def missing(self) -> list[str]:
        return [name for name in REQUIRED_FILES if not (self.root / name).is_file()]


def _numpy() -> Any:  # pragma: no cover - trivial import shim
    import numpy  # noqa: PLC0415 - optional dependency at import time

    return numpy


def _load_model(model_dir: Path, threads: int) -> Any:  # pragma: no cover - real model
    from faster_whisper import WhisperModel  # noqa: PLC0415 - optional dependency

    return WhisperModel(str(model_dir), device="cpu", compute_type="int8",
                        cpu_threads=threads, num_workers=1,
                        local_files_only=True)


# --------------------------------------------------------------------------- #
# One turn's buffer
# --------------------------------------------------------------------------- #
class LocalASRSession:
    """Accumulate, decode once, emit one segment. Bounded by ``PCM_CAP_BYTES``."""

    __slots__ = ("_model", "_lock", "_language", "_prompt", "_beam_size", "_on_partial",
                 "_on_segment", "_buffer", "_buffered", "_cancelled")

    def __init__(self, model: Any, lock: threading.Lock, *, source_locale: str,
                 beam_size: int, on_partial: Callable[[str, int], None],
                 on_segment: Callable[[str], None]) -> None:
        self._model = model
        self._lock = lock
        self._language = WHISPER_LANGUAGE[source_locale]
        self._prompt = ASR_PROMPTS[source_locale]
        self._beam_size = beam_size
        self._on_partial = on_partial
        self._on_segment = on_segment
        self._buffer = bytearray()
        self._buffered = 0
        self._cancelled = False

    @property
    def buffered_bytes(self) -> int:
        return self._buffered

    async def push(self, audio: bytes) -> None:
        if self._cancelled:
            return
        if len(audio) % SAMPLE_BYTES:
            raise ProviderError("asr.bad_audio", detail="odd_pcm_length")
        if self._buffered + len(audio) > PCM_CAP_BYTES:
            raise ProviderError("pcm.overflow", detail="asr_buffer")
        self._buffer += audio
        self._buffered += len(audio)

    async def end(self, timeout_s: float) -> None:
        """Decode the buffered turn once and hand the transcript to the turn machine.

        ``timeout_s`` is the turn deadline; the turn machine wraps this call in its
        own ``wait_for`` so a slow decode is reported as ``asr.timeout`` there. The
        decode itself runs in a worker thread and cannot be interrupted, which is
        why :meth:`cancel` also rejects its *result*.
        """
        if self._cancelled:
            return
        audio = bytes(self._buffer)
        self._buffer = bytearray()
        self._buffered = 0
        if not audio:
            return                       # turn machine reports pcm.empty before this
        started = time.perf_counter()
        try:
            text = await asyncio.to_thread(self._decode, audio)
        except ProviderError:
            raise
        except Exception:  # noqa: BLE001 - any decode fault is an unavailable provider
            log_event(logger, "asr.local_decode_failed", stage="asr",
                      code="asr.provider_unavailable", status="error")
            raise ProviderError("asr.provider_unavailable", detail="decode_failed") from None
        if self._cancelled:
            log_event(logger, "asr.local_decode_discarded", stage="asr", status="ok",
                      ms=round((time.perf_counter() - started) * 1000, 1))
            return
        log_event(logger, "asr.local_decoded", stage="asr", status="ok",
                  ms=round((time.perf_counter() - started) * 1000, 1),
                  samples=len(audio) // SAMPLE_BYTES)
        text = text.strip()
        if text:
            self._on_segment(text)

    async def cancel(self) -> None:
        self._cancelled = True
        self._buffer = bytearray()
        self._buffered = 0

    # -- worker-thread side ------------------------------------------------
    def _decode(self, audio: bytes) -> str:
        numpy = _numpy()
        samples = numpy.frombuffer(audio, dtype=_INT16_DTYPE).astype(numpy.float32) / _INT16_SCALE
        with self._lock:
            segments, _info = self._model.transcribe(
                samples,
                language=self._language,
                task="transcribe",
                beam_size=self._beam_size,
                without_timestamps=True,
                condition_on_previous_text=False,
                vad_filter=False,
                initial_prompt=self._prompt,
            )
            return " ".join(segment.text.strip() for segment in segments).strip()


# --------------------------------------------------------------------------- #
# Provider
# --------------------------------------------------------------------------- #
class LocalASR:
    """One resident int8 Whisper model, read-only, shared by successive turns."""

    def __init__(self, model_dir: Path | str, *, threads: int = 2,
                 beam_size: int = DEFAULT_BEAM_SIZE,
                 model_factory: Callable[[Path, int], Any] | None = None) -> None:
        self._root = Path(model_dir)
        self._threads = threads
        self._beam_size = beam_size
        self._model_factory = model_factory or _load_model
        self._lock = threading.Lock()
        self._model: Any = None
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

    @property
    def name(self) -> str:
        tier = self._root.name or "model"
        return f"local:faster-whisper/{tier}-int8"

    def _unavailable(self, detail: str) -> None:
        self._error = detail
        self.detail = detail
        log_event(logger, "asr.local_unavailable", stage="asr",
                  code="asr.provider_unavailable", reason=detail, status="error")

    def _load(self) -> None:
        missing = WhisperModelFiles(root=self._root).missing()
        if missing:
            self._unavailable("missing_model_files")
            return
        started = time.perf_counter()
        try:
            self._model = self._model_factory(self._root, self._threads)
        except Exception:  # noqa: BLE001 - refuse to serve a model we could not load
            self._unavailable("load_failed")
            return
        log_event(logger, "asr.local_loaded", stage="asr", engine=self.name,
                  ms=round((time.perf_counter() - started) * 1000, 1),
                  threads=self._threads, status="ok")

    # -- provider interface ------------------------------------------------
    async def open(self, *, source_locale: str,
                   on_partial: Callable[[str, int], None],
                   on_segment: Callable[[str], None]) -> LocalASRSession:
        if not self.ready:
            raise ProviderError("asr.provider_unavailable", detail=self.detail)
        if source_locale not in WHISPER_LANGUAGE:  # pragma: no cover - guarded upstream
            raise ProviderError("asr.bad_audio", detail="unsupported_locale")
        return LocalASRSession(self._model, self._lock, source_locale=source_locale,
                               beam_size=self._beam_size, on_partial=on_partial,
                               on_segment=on_segment)


__all__ = ["LocalASR", "LocalASRSession", "ASR_PROMPTS", "WhisperModelFiles",
           "REQUIRED_FILES", "PCM_CAP_BYTES", "FRAME_BYTES", "SAMPLE_RATE_HZ"]
