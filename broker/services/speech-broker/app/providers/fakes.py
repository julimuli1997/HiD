"""Deterministic fixture providers.

These are *simulators*, not provider evidence. They exist so the wire contract,
the turn state machine, the deadline handling and the error mapping can be
verified without any cloud credential. Three rules keep them honest:

1. they are only constructible in fixture mode (``providers/registry.py``);
2. every result is labelled ``engine="fixture"`` so a ``mt.final`` event can
   never masquerade as cloud output;
3. audio identity is checked by SHA-256 of the streamed bytes, so a mismatch
   between the fixture the client sent and the fixture the fake resolved is a
   hard ``asr.bad_audio`` failure instead of a silently wrong transcript.

Fixture audio is synthetic (see ``tests/fixtures/generate_audio.py``); the
sentences are written for the test, not recorded from a person.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import math
import struct
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

from .base import MTResult, ProviderError, TransientConnectionError, TTSResult

PREFIX_BYTES = 8000


@dataclass(frozen=True, slots=True)
class AudioFixture:
    id: str
    file: str
    locale: str
    sha256: str
    prefix_sha256: str
    bytes: int
    frames: int
    final_text: str
    partials: tuple[tuple[int, str], ...]
    translations: dict[str, str]
    faults: dict[str, str]

    def pcm(self, fixtures_dir: Path) -> bytes:
        return (fixtures_dir / self.file).read_bytes()


@dataclass(frozen=True, slots=True)
class TextFixture:
    id: str
    locale: str
    text: str
    translations: dict[str, str]
    faults: dict[str, str]


@dataclass(frozen=True, slots=True)
class TTSFixture:
    id: str
    locale: str
    text: str
    faults: dict[str, str]


class FixtureLibrary:
    """Index over ``tests/fixtures/manifest.json``."""

    def __init__(self, fixtures_dir: Path | str) -> None:
        self.dir = Path(fixtures_dir)
        raw = json.loads((self.dir / "manifest.json").read_text(encoding="utf-8"))
        self.manifest = raw
        self.audio: dict[str, AudioFixture] = {}
        self._by_prefix: dict[str, AudioFixture] = {}
        self._by_sha: dict[str, AudioFixture] = {}
        self._mt: dict[str, AudioFixture | TextFixture] = {}
        self._tts: dict[str, TTSFixture] = {}
        for entry in raw["audio"]:
            fixture = AudioFixture(
                id=entry["id"], file=entry["file"], locale=entry["locale"],
                sha256=entry["sha256"], prefix_sha256=entry["prefixSha256"],
                bytes=entry["bytes"], frames=entry["frames"], final_text=entry["finalText"],
                partials=tuple((p["atFrame"], p["text"]) for p in entry["partials"]),
                translations=dict(entry["translations"]), faults=dict(entry["faults"]),
            )
            self.audio[fixture.id] = fixture
            self._by_prefix[fixture.prefix_sha256] = fixture
            self._by_sha[fixture.sha256] = fixture
            if fixture.final_text:
                self._mt[fixture.final_text] = fixture
        for case in raw["textCases"]:
            fixture = TextFixture(id=case["id"], locale=case["locale"], text=case["text"],
                                  translations=dict(case["translations"]),
                                  faults=dict(case["faults"]))
            self._mt[fixture.text] = fixture
        for case in raw["ttsCases"]:
            fixture = TTSFixture(id=case["id"], locale=case["locale"], text=case["text"],
                                 faults=dict(case["faults"]))
            self._tts[fixture.text] = fixture

    # -- lookups -----------------------------------------------------------
    def by_prefix(self, digest: str) -> AudioFixture | None:
        return self._by_prefix.get(digest)

    def by_sha(self, digest: str) -> AudioFixture | None:
        return self._by_sha.get(digest)

    def by_text(self, text: str) -> AudioFixture | TextFixture | None:
        return self._mt.get(text)

    def tts_by_text(self, text: str) -> TTSFixture | None:
        return self._tts.get(text)

    def pcm(self, fixture_id: str) -> bytes:
        return self.audio[fixture_id].pcm(self.dir)

    def frames(self, fixture_id: str) -> list[bytes]:
        raw = self.pcm(fixture_id)
        return [raw[i:i + 640] for i in range(0, len(raw), 640)]

    def translation(self, fixture_id: str, target_locale: str) -> str:
        return self.audio[fixture_id].translations[target_locale]


class _FakeSession:
    def __init__(self, library: FixtureLibrary, source_locale: str,
                 on_partial: Callable[[str, int], None],
                 on_segment: Callable[[str], None]) -> None:
        self._lib = library
        self._locale = source_locale
        self._on_partial = on_partial
        self._on_segment = on_segment
        self._buffer = bytearray()
        self._frames = 0
        self._fixture: AudioFixture | None = None
        self._emitted_partials = 0
        self._segments_emitted = 0
        self._closed = False
        self.stale_callbacks = 0

    async def push(self, audio: bytes) -> None:
        if self._closed:
            return
        self._buffer.extend(audio)
        self._frames += 1
        if self._fixture is None and len(self._buffer) >= PREFIX_BYTES:
            self._fixture = self._lib.by_prefix(
                hashlib.sha256(bytes(self._buffer[:PREFIX_BYTES])).hexdigest())
            if self._fixture is not None and \
                    self._fixture.faults.get("asr") == "unavailable":
                raise ProviderError("asr.provider_unavailable", detail="fixture")
        fixture = self._fixture
        if fixture is None:
            return
        while self._emitted_partials < len(fixture.partials):
            at_frame, text = fixture.partials[self._emitted_partials]
            if self._frames < at_frame:
                break
            self._emitted_partials += 1
            self._on_partial(text, self._emitted_partials - 1)

    async def end(self, timeout_s: float) -> None:
        fixture = self._fixture
        if fixture is None:
            digest = hashlib.sha256(bytes(self._buffer)).hexdigest()
            fixture = self._lib.by_sha(digest)
        if fixture is None:
            raise ProviderError("asr.bad_audio", detail="unknown_fixture")
        digest = hashlib.sha256(bytes(self._buffer)).hexdigest()
        if digest != fixture.sha256:
            raise ProviderError("asr.bad_audio", detail="fixture_mismatch")
        fault = fixture.faults.get("asr", "")
        if fault == "timeout":
            # Never completes: the pipeline's end-of-turn deadline is what fires.
            await asyncio.sleep(timeout_s + 1.0)
            return
        if fault == "duplicate_final":
            self._on_segment(fixture.final_text)
            self._segments_emitted += 1
            loop = asyncio.get_running_loop()
            # A duplicate terminal callback arriving after the turn completed.
            loop.call_later(0.05, self._late_segment, fixture.final_text)
            self._closed = True
            return
        if fixture.final_text:
            self._on_segment(fixture.final_text)
            self._segments_emitted += 1
        self._closed = True

    def _late_segment(self, text: str) -> None:
        self.stale_callbacks += 1
        self._on_segment(text)

    async def cancel(self) -> None:
        self._closed = True
        if self._fixture is not None and self._fixture.faults.get("asr") == "late_partial":
            loop = asyncio.get_running_loop()
            loop.call_later(0.05, self._late_partial, "késői részeredmény")

    def _late_partial(self, text: str) -> None:
        self.stale_callbacks += 1
        self._on_partial(text, 99)


class FakeASRProvider:
    name = "fixture"

    def __init__(self, library: FixtureLibrary) -> None:
        self._lib = library
        self.sessions: list[_FakeSession] = []

    async def open(self, *, source_locale: str,
                   on_partial: Callable[[str, int], None],
                   on_segment: Callable[[str], None]) -> _FakeSession:
        session = _FakeSession(self._lib, source_locale, on_partial, on_segment)
        self.sessions.append(session)
        return session


class FakeMTProvider:
    name = "fixture"

    def __init__(self, library: FixtureLibrary) -> None:
        self._lib = library
        self._retried: set[str] = set()
        self.calls = 0

    async def translate(self, *, text: str, source_locale: str, target_locale: str,
                        deadline_s: float) -> MTResult:
        self.calls += 1
        started = time.perf_counter()
        case = self._lib.by_text(text)
        if case is None:
            raise ProviderError("mt.bad_request", detail="unknown_fixture_text")
        target = case.translations.get(target_locale)
        if target is None:
            raise ProviderError("mt.unsupported_pair", detail="no_fixture_translation")
        fault = case.faults.get("mt", "")
        if fault == "timeout":
            await asyncio.sleep(deadline_s + 1.0)
        if fault == "unauthorized":
            raise ProviderError("mt.unauthorized", detail="fixture")
        if fault == "unavailable":
            raise ProviderError("mt.provider_unavailable", detail="fixture")
        attempts = 1
        if fault == "transient_then_ok":
            if text not in self._retried:
                self._retried.add(text)
                raise TransientConnectionError("mt.transient_retry_exhausted", detail="fixture")
            attempts = 2
        return MTResult(text=target, engine="fixture",
                        latency_ms=int((time.perf_counter() - started) * 1000),
                        attempts=attempts)


class FakeTTSProvider:
    name = "fixture"

    def __init__(self, library: FixtureLibrary) -> None:
        self._lib = library

    async def synthesize(self, *, text: str, locale: str,
                         first_frame_deadline_s: float) -> TTSResult:
        started = time.perf_counter()
        case = self._lib.tts_by_text(text)
        fault = case.faults.get("tts", "") if case is not None else ""
        if fault == "first_frame_timeout":
            await asyncio.sleep(first_frame_deadline_s + 1.0)
        if fault == "unavailable":
            raise ProviderError("tts.provider_unavailable", detail="fixture")
        if fault == "unauthorized":
            raise ProviderError("tts.unauthorized", detail="fixture")
        pcm = _synthetic_utterance(text)
        return TTSResult(pcm=pcm, sample_rate_hz=16000, channels=1, engine="fixture",
                         first_frame_ms=int((time.perf_counter() - started) * 1000))


def _synthetic_utterance(text: str, seconds: float = 0.5) -> bytes:
    """Deterministic 16 kHz mono PCM16 tone burst derived from the text digest."""
    digest = hashlib.sha256(text.encode("utf-8")).digest()
    total = int(16000 * seconds)
    base = 180.0 + (digest[0] / 255.0) * 200.0
    samples = [0] * total
    for i in range(total):
        t = i / 16000
        window = 1.0 if 0.05 < t < seconds - 0.05 else 0.0
        value = 0.25 * window * (math.sin(2 * math.pi * base * t)
                                 + 0.4 * math.sin(4 * math.pi * base * t))
        samples[i] = int(value * 32767)
    return struct.pack(f"<{total}h", *samples)


def build_fakes(fixtures_dir: Path | str) -> tuple[FakeASRProvider, FakeMTProvider,
                                                   FakeTTSProvider, FixtureLibrary]:
    library = FixtureLibrary(fixtures_dir)
    return FakeASRProvider(library), FakeMTProvider(library), FakeTTSProvider(library), library
