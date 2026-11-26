"""Real-model integration: the actual int8 weights, the actual audio, no doubles.

These are the acceptance tests for the local stack (ADR-003). They run against the
deployed cache (``~/.local/share/hid-models`` or ``$HID_LOCAL_MODELS``) and skip when
it is absent, so a lean clone still runs the unit suite.

The audio is **synthetic speech** (Piper, 22.05 kHz rendered to 16 kHz mono PCM16):
it proves the path end to end, and it is not a claim about human speech. Reference
texts and digests are the ones recorded in ``docs/evidence/local-benchmark-fixtures.json``.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import os
import wave
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import settings_from_env
from app.main import create_app
from app.providers.local_asr import LocalASR
from app.providers.local_mt import LocalMT
from app.providers.registry import Providers, NoTTS

pytestmark = pytest.mark.real

MODELS = Path(os.environ.get("HID_LOCAL_MODELS",
                             Path.home() / ".local" / "share" / "hid-models"))
FIXTURES = Path(__file__).resolve().parent / "fixtures" / "local"

MODELS_PRESENT = ((MODELS / "whisper" / "base" / "model.bin").is_file()
                  and (MODELS / "mt" / "hu-de" / "model.bin").is_file())
requires_models = pytest.mark.skipif(
    not MODELS_PRESENT, reason=f"local model cache not installed at {MODELS}")

#: Reference text (Piper input) and the transcript this model produces on this host.
CASES = {
    "hu_01_greeting": {
        "sha256": "ea1e5d26fda370f09a7bb000158687da90f9fcf221c7963fbfc44dd40086a135",
        "locale": "hu-HU", "target": "de-DE",
        "reference": "Jó napot kívánok! Hogyan jutok el a főpályaudvarra?",
        "transcript": "Jó napot kívánok, hogyan jutok el a főpályaudvar.",
        "translation": "Guten Tag, wie komme ich zum Hauptbahnhof?",
    },
    "de_01_greeting": {
        "sha256": "d8d1015da7c4bb7c4d8a02c2db2b11234d40ca00d4d0833a1a96b17e37e52bc5",
        "locale": "de-DE", "target": "hu-HU",
        "reference": "Guten Tag! Wie komme ich zum Hauptbahnhof?",
        "transcript": "Guten Tag, wie komme ich zum Hauptbahnhof?",
        "translation": "Jó napot, hogy jutok el a pályaudvarra?",
    },
    "de_03_negation": {
        "sha256": "3bc0705ab7265744404a87b1b2feb5097ef24691ce6835d3f27bff48dccb6c75",
        "locale": "de-DE", "target": "hu-HU",
        "reference": "Ich möchte keinen Kaffee, danke.",
        "transcript": "Ich möchte kein Kaffee, danke.",
        "translation": "Nem kérek kávét, köszönöm.",
    },
}


# --------------------------------------------------------------------------- #
# One load for the whole module (0.8 s ASR + 0.44 s MT on this host)
# --------------------------------------------------------------------------- #
@pytest.fixture(scope="module")
def providers() -> Providers:
    if not MODELS_PRESENT:
        pytest.skip(f"local model cache not installed at {MODELS}")
    return Providers(
        asr=LocalASR(MODELS / "whisper" / "base", threads=2),
        mt=LocalMT(MODELS / "mt", threads=2),
        tts=NoTTS(),
        mode="local",
    )


def read_wav(name: str) -> bytes:
    path = FIXTURES / f"{name}.16k.wav"
    with wave.open(str(path), "rb") as handle:
        assert handle.getnchannels() == 1 and handle.getsampwidth() == 2
        assert handle.getframerate() == 16000
        return handle.readframes(handle.getnframes())


def run_turn(providers: Providers, name: str) -> dict[str, Any]:
    case = CASES[name]
    pcm = read_wav(name)
    partials: list[str] = []
    segments: list[str] = []

    async def go() -> str:
        session = await providers.asr.open(
            source_locale=case["locale"],
            on_partial=lambda text, index: partials.append(text),
            on_segment=segments.append)
        for offset in range(0, len(pcm), 640):
            await session.push(pcm[offset:offset + 640])
        await session.end(3.0)
        transcript = " ".join(segments)
        result = await providers.mt.translate(text=transcript, source_locale=case["locale"],
                                             target_locale=case["target"], deadline_s=1.0)
        return result.text

    translation = asyncio.run(go())
    return {"transcript": " ".join(segments), "translation": translation,
            "partials": partials, "pcm_bytes": len(pcm)}


# --------------------------------------------------------------------------- #
# The audio in the repository is the audio the benchmark used
# --------------------------------------------------------------------------- #
@pytest.mark.parametrize("name", sorted(CASES))
def test_fixture_digest_matches_the_recorded_one(name: str):
    raw = (FIXTURES / f"{name}.16k.wav").read_bytes()
    assert hashlib.sha256(raw).hexdigest() == CASES[name]["sha256"]


# --------------------------------------------------------------------------- #
# ASR on the real model
# --------------------------------------------------------------------------- #
@requires_models
@pytest.mark.parametrize("name", sorted(CASES))
def test_real_asr_transcribes_the_expected_text(providers: Providers, name: str):
    out = run_turn(providers, name)
    assert out["transcript"] == CASES[name]["transcript"]
    assert out["partials"] == [], "the local recogniser emits no partials"


def test_the_fixture_audio_is_speech_not_noise():
    """A guard on the fixtures themselves: 2-4 s of voiced PCM, not silence."""
    pcm = read_wav("hu_01_greeting")
    samples = memoryview(pcm).cast("h")
    loud = sum(1 for sample in samples if abs(sample) > 2000)
    assert loud > len(samples) * 0.2


# --------------------------------------------------------------------------- #
# MT on the real models: the two regressions from RUNBOOK §3.4
# --------------------------------------------------------------------------- #
@requires_models
def test_real_mt_hu_de_exact_sentence(providers: Providers):
    """Runbook §3.4 assertion 1 -- fails loudly if the source ``</s>`` regresses."""
    result = asyncio.run(providers.mt.translate(text="Nem kérek kávét, köszönöm.",
                                                source_locale="hu-HU",
                                                target_locale="de-DE", deadline_s=1.0))
    assert result.text == "Ich will keinen Kaffee, danke."
    assert result.engine == "local:opus-mt-hu-de-int8"


@requires_models
def test_real_mt_de_hu_does_not_loop(providers: Providers):
    """Runbook §3.4 assertion 2 -- loop degeneration is ~450 ms and unbounded text."""
    result = asyncio.run(providers.mt.translate(text="Herr Kovács wird morgen in Budapest sein.",
                                                source_locale="de-DE",
                                                target_locale="hu-HU", deadline_s=1.0))
    words = result.text.split()
    assert len(words) < 12, result.text
    assert "Kovács" in result.text and "Budapest" in result.text


# --------------------------------------------------------------------------- #
# Whole turn, both directions
# --------------------------------------------------------------------------- #
@requires_models
@pytest.mark.parametrize("name", sorted(CASES))
def test_real_pipeline_recognises_then_translates(providers: Providers, name: str):
    out = run_turn(providers, name)
    assert out["transcript"] == CASES[name]["transcript"]
    assert out["translation"] == CASES[name]["translation"]


# --------------------------------------------------------------------------- #
# Health against the real cache, through the real app factory
# --------------------------------------------------------------------------- #
@requires_models
def test_healthz_reports_the_real_cache_as_ready(providers: Providers):
    settings = settings_from_env({
        "BROKER_MODE": "personal",
        "BROKER_STATIC_TOKEN_SHA256": "a" * 64,
        "HID_ASR_MODEL": str(MODELS / "whisper" / "base"),
        "HID_MT_DIR": str(MODELS / "mt"),
    })
    with TestClient(create_app(settings, providers=providers)) as client:
        body = client.get("/v1/healthz").json()
    assert body["providers"] == {"asr": "local:faster-whisper/base-int8",
                                 "mt": "local:opus-mt/hu-de+de-hu-int8",
                                 "tts": "none"}
    assert body["local"]["asr"]["ready"] is True
    assert body["local"]["mt"]["ready"] is True
    assert body["deadlinesMs"]["asrFinal"] == 3000
    assert json.dumps(body).count("model.bin") == 0
