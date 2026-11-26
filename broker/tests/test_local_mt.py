"""Local MT: direct Apache-2.0 OPUS-MT pair in CTranslate2, one hop, fail closed.

The adapter's job is narrow and every branch of it is a known failure mode from the
benchmark (ADR-003 §5.5, RUNBOOK-LOCAL-STACK.md §3.4):

* **the source sentence must be closed with ``</s>``** -- CT2's Marian conversion
  sets ``add_source_eos=false``, and without the token the decoder loops
  ("danke, danke, danke") at int8, int8_float32 *and* float32;
* ``decoder_start_token`` must be ``<pad>``, not ``</s>`` -- same visible symptom,
  different cause, so the directory is validated at load time;
* a missing or half-copied model directory is ``mt.provider_unavailable``, never an
  empty translation and never a fallback engine;
* one decode at a time: two concurrent int8 decodes at 2 threads starve this host.

The backend and tokeniser are injected so the adapter's own logic is tested without
a 76 MiB model, and the real model is exercised separately in the live lane.
"""

from __future__ import annotations

import asyncio
import json
import threading
import time
from pathlib import Path

import pytest

from app.errors import BrokerError
from app.providers.base import ProviderError
from app.providers.local_mt import LocalMT, MTModelFiles

MODEL_FILES = ("model.bin", "config.json", "shared_vocabulary.json", "source.spm", "target.spm")


# --------------------------------------------------------------------------- #
# Doubles: a whitespace tokeniser and a backend that records what it was given
# --------------------------------------------------------------------------- #
class FakeSP:
    def __init__(self, mapping: dict[str, str] | None = None) -> None:
        self.mapping = mapping or {}

    def encode(self, text: str) -> list[str]:
        return text.split()

    def decode(self, tokens: list[str]) -> str:
        return self.mapping.get(" ".join(tokens), " ".join(tokens))


class RecordingBackend:
    def __init__(self, *, delay_s: float = 0.0, output: list[str] | None = None) -> None:
        self.calls: list[list[str]] = []
        self.beams: list[int] = []
        self.delay_s = delay_s
        self.output = output if output is not None else ["Ich", "will", "keinen", "Kaffee"]
        self._active = 0
        self.max_active = 0
        self._guard = threading.Lock()

    def translate(self, tokens: list[str], beam_size: int) -> list[str]:
        with self._guard:
            self._active += 1
            self.max_active = max(self.max_active, self._active)
        try:
            self.calls.append(list(tokens))
            self.beams.append(beam_size)
            if self.delay_s:
                time.sleep(self.delay_s)
            return list(self.output)
        finally:
            with self._guard:
                self._active -= 1


def make_cache(root: Path, *, decoder_start_token: str = "<pad>",
               drop: str | None = None) -> Path:
    """A model cache that looks exactly like the deployed one on disk."""
    (root / "hu-de").mkdir(parents=True, exist_ok=True)
    (root / "de-hu").mkdir(parents=True, exist_ok=True)
    for direction in ("hu-de", "de-hu"):
        for name in MODEL_FILES:
            if direction == "hu-de" and name == drop:
                continue
            payload = b"\x00"
            if name == "config.json":
                payload = json.dumps({"add_source_eos": False,
                                      "decoder_start_token": decoder_start_token,
                                      "eos_token": "</s>"}).encode()
            (root / direction / name).write_bytes(payload)
    return root


def build(root: Path, backend: RecordingBackend | None = None, *,
          decoder_start_token: str = "<pad>", drop: str | None = None) -> LocalMT:
    make_cache(root, decoder_start_token=decoder_start_token, drop=drop)
    return LocalMT(root, threads=2, beam_size=4,
                   backend_factory=lambda _dir, _threads: backend or RecordingBackend(),
                   sp_factory=lambda _path: FakeSP())


def translate(mt: LocalMT, text: str, source: str = "hu-HU", target: str = "de-DE"):
    return asyncio.run(mt.translate(text=text, source_locale=source, target_locale=target,
                                    deadline_s=1.0))


# --------------------------------------------------------------------------- #
# Happy path and the two conversion regressions
# --------------------------------------------------------------------------- #
def test_translate_hu_to_de_returns_the_target_text(tmp_path: Path):
    backend = RecordingBackend()
    mt = build(tmp_path, backend)
    assert mt.ready is True
    result = translate(mt, "Nem kérek kávét, köszönöm.")
    assert result.text == "Ich will keinen Kaffee"
    assert result.engine == "local:opus-mt-hu-de-int8"
    assert result.attempts == 1


def test_source_sentence_is_closed_with_eos(tmp_path: Path):
    """The single defect that silently degenerates every translation."""
    backend = RecordingBackend()
    mt = build(tmp_path, backend)
    translate(mt, "Nem kérek kávét, köszönöm.")
    sent = backend.calls[-1]
    assert sent[-1] == "</s>", sent
    assert sent[:-1] == ["Nem", "kérek", "kávét,", "köszönöm."]


def test_both_directions_use_their_own_model_directory(tmp_path: Path):
    seen: list[str] = []

    def factory(directory: Path, _threads: int) -> RecordingBackend:
        seen.append(Path(directory).name)
        return RecordingBackend()

    make_cache(tmp_path)
    mt = LocalMT(tmp_path, threads=2, beam_size=4, backend_factory=factory,
                 sp_factory=lambda _p: FakeSP())
    translate(mt, "Nem kérek kávét.", "hu-HU", "de-DE")
    translate(mt, "Ich möchte keinen Kaffee.", "de-DE", "hu-HU")
    assert seen == ["hu-de", "de-hu"]
    assert translate(mt, "Ich möchte keinen Kaffee.", "de-DE", "hu-HU").engine == \
        "local:opus-mt-de-hu-int8"


def test_beam_size_is_the_measured_one(tmp_path: Path):
    backend = RecordingBackend()
    translate(build(tmp_path, backend), "Szia.")
    assert backend.beams[-1] == 4


# --------------------------------------------------------------------------- #
# Fail closed: missing files, wrong conversion, unsupported pair, empty text
# --------------------------------------------------------------------------- #
def test_missing_model_file_marks_the_provider_unavailable(tmp_path: Path):
    backend = RecordingBackend()
    mt = build(tmp_path, backend, drop="model.bin")
    assert mt.ready is False
    assert mt.detail == "missing_model_files"
    with pytest.raises(ProviderError) as excinfo:
        translate(mt, "Szia.")
    assert excinfo.value.code == "mt.provider_unavailable"
    assert backend.calls == [], "no decode may happen without a model"


def test_missing_directory_marks_the_provider_unavailable(tmp_path: Path):
    mt = LocalMT(tmp_path / "absent", threads=2, beam_size=4,
                 backend_factory=lambda _d, _t: RecordingBackend(),
                 sp_factory=lambda _p: FakeSP())
    assert mt.ready is False
    with pytest.raises(ProviderError) as excinfo:
        translate(mt, "Szia.")
    assert excinfo.value.code == "mt.provider_unavailable"


def test_wrong_decoder_start_token_is_refused_at_load(tmp_path: Path):
    """``decoder_start_token: </s>`` produces the same loop as a missing EOS."""
    mt = build(tmp_path, RecordingBackend(), decoder_start_token="</s>")
    assert mt.ready is False
    assert mt.detail == "bad_conversion"
    with pytest.raises(ProviderError) as excinfo:
        translate(mt, "Szia.")
    assert excinfo.value.code == "mt.provider_unavailable"


def test_unsupported_pair_is_refused_by_the_adapter(tmp_path: Path):
    mt = build(tmp_path, RecordingBackend())
    with pytest.raises(ProviderError) as excinfo:
        translate(mt, "Hallo.", "de-DE", "de-DE")
    assert excinfo.value.code == "mt.unsupported_pair"


def test_empty_text_is_never_translated(tmp_path: Path):
    backend = RecordingBackend()
    mt = build(tmp_path, backend)
    with pytest.raises(ProviderError) as excinfo:
        translate(mt, "   ")
    assert excinfo.value.code == "mt.empty_text"
    assert backend.calls == []


def test_a_crashing_backend_fails_closed_not_wrong(tmp_path: Path):
    class Boom(RecordingBackend):
        def translate(self, tokens: list[str], beam_size: int) -> list[str]:
            raise RuntimeError("ct2 exploded")

    mt = build(tmp_path, Boom())
    with pytest.raises(ProviderError) as excinfo:
        translate(mt, "Szia.")
    assert excinfo.value.code == "mt.provider_unavailable"


# --------------------------------------------------------------------------- #
# One decode at a time, and no work on the event loop thread
# --------------------------------------------------------------------------- #
def test_concurrent_calls_are_serialised(tmp_path: Path):
    backend = RecordingBackend(delay_s=0.05)
    mt = build(tmp_path, backend)

    async def both() -> None:
        await asyncio.gather(
            mt.translate(text="Egy.", source_locale="hu-HU", target_locale="de-DE", deadline_s=2),
            mt.translate(text="Kettő.", source_locale="hu-HU", target_locale="de-DE", deadline_s=2),
        )

    asyncio.run(both())
    assert backend.max_active == 1, "two int8 decodes at once starve this host"


def test_translation_runs_off_the_event_loop(tmp_path: Path):
    loop_thread = threading.get_ident()
    seen: list[int] = []

    class ThreadProbe(RecordingBackend):
        def translate(self, tokens: list[str], beam_size: int) -> list[str]:
            seen.append(threading.get_ident())
            return super().translate(tokens, beam_size)

    mt = build(tmp_path, ThreadProbe())
    translate(mt, "Szia.")
    assert seen and seen[0] != loop_thread


def test_model_files_contract_names_what_the_cache_must_hold(tmp_path: Path):
    make_cache(tmp_path)
    files = MTModelFiles(root=tmp_path / "hu-de")
    assert files.missing() == []
    assert files.config()["decoder_start_token"] == "<pad>"
    files.root = tmp_path / "hu-de"          # type: ignore[misc]
    (tmp_path / "hu-de" / "source.spm").unlink()
    assert files.missing() == ["source.spm"]


def test_adapter_never_touches_the_network(tmp_path: Path, monkeypatch):
    """A local stack that silently downloads is not a local stack."""
    import socket

    def refuse(*_a, **_k):  # pragma: no cover - only reached on a real regression
        raise AssertionError("local MT opened a socket")

    monkeypatch.setattr(socket.socket, "connect", refuse)
    monkeypatch.setattr(socket, "create_connection", refuse)
    mt = build(tmp_path, RecordingBackend())
    assert translate(mt, "Szia.").text


def test_broker_error_is_not_swallowed_by_the_adapter(tmp_path: Path):
    """The MT stage maps ProviderError; a BrokerError must not be re-wrapped."""
    class Broken(RecordingBackend):
        def translate(self, tokens: list[str], beam_size: int) -> list[str]:
            raise BrokerError("mt.timeout", detail="attempt_deadline")

    mt = build(tmp_path, Broken())
    with pytest.raises(BrokerError) as excinfo:
        translate(mt, "Szia.")
    assert excinfo.value.code == "mt.timeout"
