"""Local ASR: faster-whisper int8 over the turn's bounded PCM buffer, no partials.

A full-turn recogniser cannot emit ``asr.partial`` (re-decoding a growing buffer
costs 0.7-3.4 s per update), which is exactly why the client lane has to stop
depending on partials. This adapter therefore emits **one** segment at ``end`` and
never calls ``on_partial`` -- a placeholder partial would be invented text.

Encoded defects from the benchmark (ADR-003 §8.1, RUNBOOK §8):

* decode with the **stdlib/raw-array path**, not faster-whisper's PyAV path
  (``av>=19`` + faster-whisper <=1.2.1 raises ``TypeError: metadata_errors``);
* ``vad_filter=False``: the client already VAD-gated the audio, and re-gating it
  turns real speech into an empty transcript;
* ``cpu_threads`` is 2, not the core count (4 measured slower on this host);
* the locale ``initial_prompt`` is worth -9.4 pp WER and moves with the direction;
* a cancel must discard the buffer and the decode result -- no final, ever.
"""

from __future__ import annotations

import asyncio
import threading
import time
from pathlib import Path
from typing import Any

import pytest

from app.providers.base import ProviderError
from app.providers.local_asr import (ASR_PROMPTS, FRAME_BYTES, PCM_CAP_BYTES, LocalASR,
                                     WhisperModelFiles)

FRAME = b"\x00" * FRAME_BYTES


# --------------------------------------------------------------------------- #
# Doubles
# --------------------------------------------------------------------------- #
class FakeSegment:
    def __init__(self, text: str) -> None:
        self.text = text


class FakeModel:
    def __init__(self, text: str = " Jó napot kívánok! ", *, fail: Exception | None = None,
                 delay_s: float = 0.0) -> None:
        self.text = text
        self.fail = fail
        self.delay_s = delay_s
        self.calls: list[dict[str, Any]] = []
        self.audio_lengths: list[int] = []
        self._active = 0
        self.max_active = 0
        self._guard = threading.Lock()

    def transcribe(self, audio: Any, **kwargs: Any):
        with self._guard:
            self._active += 1
            self.max_active = max(self.max_active, self._active)
        try:
            self.calls.append(kwargs)
            self.audio_lengths.append(len(audio))
            if self.delay_s:
                time.sleep(self.delay_s)
            if self.fail is not None:
                raise self.fail
            return [FakeSegment(part) for part in self.text.split("|")], None
        finally:
            with self._guard:
                self._active -= 1


def make_cache(root: Path, *, drop: str | None = None) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    for name in ("model.bin", "config.json", "tokenizer.json", "vocabulary.txt"):
        if name != drop:
            (root / name).write_bytes(b"\x00")
    return root


def build(root: Path, model: FakeModel | None = None, *, threads: int = 2,
          drop: str | None = None) -> tuple[LocalASR, FakeModel]:
    make_cache(root, drop=drop)
    model = model or FakeModel()
    asr = LocalASR(root, threads=threads,
                   model_factory=lambda _dir, _threads: model)
    return asr, model


class Collector:
    def __init__(self) -> None:
        self.partials: list[tuple[str, int]] = []
        self.segments: list[str] = []

    def on_partial(self, text: str, index: int) -> None:
        self.partials.append((text, index))

    def on_segment(self, text: str) -> None:
        self.segments.append(text)


def run_turn(asr: LocalASR, frames: int = 8, *, locale: str = "hu-HU",
             cancel_after: int | None = None, timeout_s: float = 3.0):
    """Drive one session the way the turn machine does, and return what it emitted."""
    collector = Collector()

    async def go() -> Collector:
        session = await asr.open(source_locale=locale, on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        for index in range(frames):
            await session.push(FRAME)
            if cancel_after is not None and index + 1 >= cancel_after:
                await session.cancel()
                break
        await session.end(timeout_s)
        return collector

    return asyncio.run(go())


# --------------------------------------------------------------------------- #
# The emit contract
# --------------------------------------------------------------------------- #
def test_end_emits_one_segment_and_never_a_partial(tmp_path: Path):
    asr, _model = build(tmp_path)
    result = run_turn(asr)
    assert result.segments == ["Jó napot kívánok!"]
    assert result.partials == [], "a full-turn recogniser must not invent partials"


def test_multiple_decoded_segments_are_joined_in_order(tmp_path: Path):
    asr, _ = build(tmp_path, FakeModel("Jó napot|kívánok"))
    assert run_turn(asr).segments == ["Jó napot kívánok"]


def test_an_empty_transcript_emits_nothing(tmp_path: Path):
    asr, _ = build(tmp_path, FakeModel("   "))
    assert run_turn(asr).segments == []


# --------------------------------------------------------------------------- #
# Decoding parameters are the measured ones
# --------------------------------------------------------------------------- #
def test_transcribe_uses_the_measured_parameters(tmp_path: Path):
    asr, model = build(tmp_path)
    run_turn(asr, locale="hu-HU")
    kwargs = model.calls[-1]
    assert kwargs["language"] == "hu"
    assert kwargs["beam_size"] == 5
    assert kwargs["vad_filter"] is False
    assert kwargs["without_timestamps"] is True
    assert kwargs["condition_on_previous_text"] is False
    assert kwargs["task"] == "transcribe"
    assert kwargs["initial_prompt"] == ASR_PROMPTS["hu-HU"]


def test_prompt_follows_the_direction(tmp_path: Path):
    asr, model = build(tmp_path)
    run_turn(asr, locale="de-DE")
    assert model.calls[-1]["language"] == "de"
    assert model.calls[-1]["initial_prompt"] == ASR_PROMPTS["de-DE"]
    assert ASR_PROMPTS["hu-HU"] != ASR_PROMPTS["de-DE"]


def test_worker_threads_are_the_configured_two(tmp_path: Path):
    make_cache(tmp_path)
    seen: list[int] = []
    LocalASR(tmp_path, threads=2,
             model_factory=lambda _d, threads: (seen.append(threads), FakeModel())[1])
    assert seen == [2]


# --------------------------------------------------------------------------- #
# Buffer bounds and cancellation
# --------------------------------------------------------------------------- #
def test_the_buffer_is_bounded_by_the_turn_cap(tmp_path: Path):
    asr, _ = build(tmp_path)
    collector = Collector()

    async def go() -> None:
        session = await asr.open(source_locale="hu-HU", on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        with pytest.raises(ProviderError) as excinfo:
            for _ in range(PCM_CAP_BYTES // FRAME_BYTES + 2):
                await session.push(FRAME)
        assert excinfo.value.code == "pcm.overflow"

    asyncio.run(go())


def test_cancel_discards_the_buffer_and_never_decodes(tmp_path: Path):
    asr, model = build(tmp_path)
    result = run_turn(asr, frames=8, cancel_after=3)
    assert result.segments == []
    assert model.calls == [], "a cancelled turn must not spend a decode"


def test_cancel_after_the_decode_started_still_emits_nothing(tmp_path: Path):
    """The decode cannot be interrupted mid-flight; its *result* must be thrown away."""
    asr, model = build(tmp_path, FakeModel(delay_s=0.2))
    collector = Collector()

    async def go() -> None:
        session = await asr.open(source_locale="hu-HU", on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        for _ in range(4):
            await session.push(FRAME)
        task = asyncio.create_task(session.end(3.0))
        await asyncio.sleep(0.05)          # decode is now running in its worker thread
        await session.cancel()
        await task
        assert model.calls, "the decode did run"

    asyncio.run(go())
    assert collector.segments == []


def test_the_buffer_is_released_after_end(tmp_path: Path):
    make_cache(tmp_path)
    model = FakeModel()
    asr = LocalASR(tmp_path, threads=2, model_factory=lambda _d, _t: model)
    collector = Collector()

    async def go() -> None:
        session = await asr.open(source_locale="hu-HU", on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        for _ in range(4):
            await session.push(FRAME)
        assert session.buffered_bytes == 4 * FRAME_BYTES
        await session.end(3.0)
        assert session.buffered_bytes == 0

    asyncio.run(go())


# --------------------------------------------------------------------------- #
# Fail closed
# --------------------------------------------------------------------------- #
def test_missing_model_file_is_asr_provider_unavailable(tmp_path: Path):
    asr, model = build(tmp_path, drop="model.bin")
    assert asr.ready is False
    assert asr.detail == "missing_model_files"

    async def go() -> None:
        with pytest.raises(ProviderError) as excinfo:
            await asr.open(source_locale="hu-HU", on_partial=lambda *_: None,
                           on_segment=lambda *_: None)
        assert excinfo.value.code == "asr.provider_unavailable"

    asyncio.run(go())
    assert model.calls == []


def test_missing_directory_is_asr_provider_unavailable(tmp_path: Path):
    asr = LocalASR(tmp_path / "absent", threads=2,
                   model_factory=lambda _d, _t: FakeModel())
    assert asr.ready is False
    with pytest.raises(ProviderError) as excinfo:
        asyncio.run(asr.open(source_locale="hu-HU", on_partial=lambda *_: None,
                             on_segment=lambda *_: None))
    assert excinfo.value.code == "asr.provider_unavailable"


def test_a_failed_load_is_asr_provider_unavailable(tmp_path: Path):
    make_cache(tmp_path)

    def explode(_dir: Path, _threads: int):
        raise RuntimeError("no int8 on this CPU")

    asr = LocalASR(tmp_path, threads=2, model_factory=explode)
    assert asr.ready is False
    assert asr.detail == "load_failed"


def test_a_decode_failure_is_asr_provider_unavailable(tmp_path: Path):
    asr, _ = build(tmp_path, FakeModel(fail=RuntimeError("ct2 exploded")))
    collector = Collector()

    async def go() -> None:
        session = await asr.open(source_locale="hu-HU", on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        await session.push(FRAME)
        with pytest.raises(ProviderError) as excinfo:
            await session.end(3.0)
        assert excinfo.value.code == "asr.provider_unavailable"

    asyncio.run(go())
    assert collector.segments == []


# --------------------------------------------------------------------------- #
# Threading and audio conversion
# --------------------------------------------------------------------------- #
def test_decode_runs_off_the_event_loop(tmp_path: Path):
    loop_thread = threading.get_ident()
    seen: list[int] = []

    class Probe(FakeModel):
        def transcribe(self, audio: Any, **kwargs: Any):
            seen.append(threading.get_ident())
            return super().transcribe(audio, **kwargs)

    asr, _ = build(tmp_path, Probe())
    run_turn(asr)
    assert seen and seen[0] != loop_thread


def test_one_decode_at_a_time(tmp_path: Path):
    asr, model = build(tmp_path, FakeModel(delay_s=0.05))
    collector = Collector()

    async def one() -> None:
        session = await asr.open(source_locale="hu-HU", on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        for _ in range(2):
            await session.push(FRAME)
        await session.end(3.0)

    async def both() -> None:
        await asyncio.gather(one(), one())

    asyncio.run(both())
    assert model.max_active == 1


def test_audio_length_matches_the_buffered_pcm(tmp_path: Path):
    asr, model = build(tmp_path)
    run_turn(asr, frames=4)
    assert model.audio_lengths[-1] == 4 * FRAME_BYTES // 2      # one sample per two bytes


def test_pcm_bytes_are_scaled_to_unit_range(tmp_path: Path):
    np = pytest.importorskip("numpy")
    captured: list[Any] = []

    class Capture(FakeModel):
        def transcribe(self, audio: Any, **kwargs: Any):
            captured.append(audio)
            return super().transcribe(audio, **kwargs)

    make_cache(tmp_path)
    asr = LocalASR(tmp_path, threads=2, model_factory=lambda _d, _t: Capture())
    collector = Collector()

    async def go() -> None:
        session = await asr.open(source_locale="hu-HU", on_partial=collector.on_partial,
                                 on_segment=collector.on_segment)
        await session.push(b"\x00\x40" * (FRAME_BYTES // 2))       # +0.5 in int16
        await session.end(3.0)

    asyncio.run(go())
    audio = captured[0]
    assert isinstance(audio, np.ndarray)
    assert audio.dtype == np.float32
    assert abs(float(audio[0]) - 0.5) < 1e-6


def test_model_files_contract(tmp_path: Path):
    make_cache(tmp_path)
    assert WhisperModelFiles(root=tmp_path).missing() == []
    (tmp_path / "tokenizer.json").unlink()
    assert WhisperModelFiles(root=tmp_path).missing() == ["tokenizer.json"]
