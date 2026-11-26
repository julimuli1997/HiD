"""Wiring: how the local engines show up on the wire, and what the client can see.

What is pinned here is the honesty of the deployment:

* ``/v1/healthz`` stops saying ``unconfigured`` and names the engines it actually
  runs, plus whether the model cache on disk is usable;
* a missing model file is *not* a degraded state -- it is a closed provider
  (``asr.provider_unavailable``), never another engine and never a fake;
* the ASR deadline advertised in ``ready`` and in ``healthz`` is the one the turn
  machine enforces (one source: ``Budgets``);
* ``/v1/synthesize`` is closed with the existing ``tts.voice_unavailable`` -- there
  is no cloud TTS in this deployment and no Azure-shaped header set on a response
  that never exists;
* legacy Azure keys in the environment are ignored, not required and not read.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Budgets, Settings, settings_from_env
from app.main import create_app
from app.providers.base import MTResult
from app.providers.local_asr import LocalASR
from app.providers.local_mt import LocalMT
from app.providers.registry import Providers, build_providers

TOKEN = "local-wiring-bearer-token-000000001"
DIGEST = hashlib.sha256(TOKEN.encode("ascii")).hexdigest()


# --------------------------------------------------------------------------- #
# Doubles and app builders
# --------------------------------------------------------------------------- #
class Segment:
    def __init__(self, text: str) -> None:
        self.text = text


class FakeWhisper:
    def __init__(self, text: str = "Jó napot kívánok!") -> None:
        self.text = text

    def transcribe(self, audio: Any, **_kwargs: Any):
        return [Segment(self.text)], None


class FakeSP:
    def encode(self, text: str) -> list[str]:
        return text.split()

    def decode(self, tokens: list[str]) -> str:
        return " ".join(tokens)


class FakeBackend:
    def __init__(self, output: list[str] | None = None) -> None:
        self.output = output or ["Guten", "Tag!"]

    def translate(self, tokens: list[str], beam_size: int) -> list[str]:
        return list(self.output)


def whisper_cache(root: Path) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    for name in ("model.bin", "config.json", "tokenizer.json", "vocabulary.txt"):
        (root / name).write_bytes(b"\x00")
    return root


def mt_cache(root: Path) -> Path:
    for direction in ("hu-de", "de-hu"):
        (root / direction).mkdir(parents=True, exist_ok=True)
        for name in ("model.bin", "shared_vocabulary.json", "source.spm", "target.spm"):
            (root / direction / name).write_bytes(b"\x00")
        (root / direction / "config.json").write_text(
            json.dumps({"add_source_eos": False, "decoder_start_token": "<pad>"}))
    return root


def local_providers(tmp_path: Path, *, text: str = "Jó napot kívánok!",
                    translation: str = "Guten Tag!") -> Providers:
    asr = LocalASR(whisper_cache(tmp_path / "whisper" / "base"), threads=2,
                   model_factory=lambda _d, _t: FakeWhisper(text))
    mt = LocalMT(mt_cache(tmp_path / "mt"), threads=2,
                 backend_factory=lambda _d, _t: FakeBackend(translation.split()),
                 sp_factory=lambda _p: FakeSP())
    from app.providers.registry import NoTTS  # noqa: PLC0415 - asserted below

    return Providers(asr=asr, mt=mt, tts=NoTTS(), mode="local")


def personal_settings(tmp_path: Path, *, budgets: Budgets | None = None, **extra: Any) -> Settings:
    return Settings(
        mode="personal",
        auth_store_kind="memory",
        token_key=b"w" * 32,
        static_bearer_sha256=bytes.fromhex(DIGEST),
        budgets=budgets or Budgets(asr_final_deadline_s=3.0),
        local_asr_dir=tmp_path / "whisper" / "base",
        local_mt_dir=tmp_path / "mt",
        local_asr_threads=2,
        local_mt_threads=2,
        build="local-test",
        **extra,
    )


def local_app(tmp_path: Path, **kwargs: Any) -> TestClient:
    providers = kwargs.pop("providers", None) or local_providers(tmp_path)
    return TestClient(create_app(personal_settings(tmp_path, **kwargs), providers=providers))


HEADERS = {"authorization": f"Bearer {TOKEN}"}


# --------------------------------------------------------------------------- #
# Provider selection
# --------------------------------------------------------------------------- #
def test_local_paths_select_the_local_engines(tmp_path: Path):
    whisper_cache(tmp_path / "whisper" / "base")
    mt_cache(tmp_path / "mt")
    settings = settings_from_env({
        "BROKER_MODE": "personal",
        "BROKER_STATIC_TOKEN_SHA256": DIGEST,
        "HID_ASR_MODEL": str(tmp_path / "whisper" / "base"),
        "HID_MT_DIR": str(tmp_path / "mt"),
    })
    providers = build_providers(settings)
    assert providers.mode == "local"
    assert isinstance(providers.asr, LocalASR)
    assert isinstance(providers.mt, LocalMT)
    assert providers.tts.name == "none"
    assert providers.tts_enabled is False


def test_no_local_paths_keep_the_previous_provider_selection(tmp_path: Path):
    settings = settings_from_env({"BROKER_MODE": "personal",
                                  "BROKER_STATIC_TOKEN_SHA256": DIGEST})
    providers = build_providers(settings)
    assert providers.mode == "cloud"          # unchanged legacy path
    assert providers.asr.name == "unconfigured"


# --------------------------------------------------------------------------- #
# Health
# --------------------------------------------------------------------------- #
def test_healthz_names_the_local_engines_and_their_readiness(tmp_path: Path):
    with local_app(tmp_path) as client:
        body = client.get("/v1/healthz").json()
    assert body["mode"] == "personal"
    assert body["providers"] == {
        "asr": "local:faster-whisper/base-int8",
        "mt": "local:opus-mt/hu-de+de-hu-int8",
        "tts": "none",
    }
    assert body["local"] == {
        "asr": {"ready": True, "detail": "ready", "threads": 2},
        "mt": {"ready": True, "detail": "ready", "threads": 2, "directions": ["hu-de", "de-hu"]},
    }
    # No key, no token, no content in the health body.
    assert TOKEN not in json.dumps(body)


def test_healthz_reports_a_missing_model_honestly(tmp_path: Path):
    providers = local_providers(tmp_path)
    asr = LocalASR(tmp_path / "absent", threads=2, model_factory=lambda _d, _t: FakeWhisper())
    providers = Providers(asr=asr, mt=providers.mt, tts=providers.tts, mode="local")
    with local_app(tmp_path, providers=providers) as client:
        body = client.get("/v1/healthz").json()
    assert body["local"]["asr"] == {"ready": False, "detail": "missing_model_files",
                                    "threads": 2}
    assert body["providers"]["asr"].startswith("local:faster-whisper/")
    assert body["status"] == "ok"      # the socket is fine; the provider is the gate


def test_healthz_reflects_the_enforced_deadline(tmp_path: Path):
    with local_app(tmp_path) as client:
        body = client.get("/v1/healthz").json()
    assert body["deadlinesMs"]["asrFinal"] == 3000
    assert body["deadlinesMs"]["mt"] == 1000


# --------------------------------------------------------------------------- #
# The ready frame advertises what is enforced
# --------------------------------------------------------------------------- #
def _ready_event(client: TestClient, direction: str = "hu-de") -> dict[str, Any]:
    import uuid

    with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
        ws.send_json({"v": 1, "type": "start", "turnId": str(uuid.uuid4()), "seq": 1,
                      "direction": direction, "sampleRate": 16000, "format": "pcm_s16le",
                      "channels": 1})
        return json.loads(ws.receive()["text"])


def test_ready_advertises_the_enforced_deadline(tmp_path: Path):
    with local_app(tmp_path) as client:
        ready = _ready_event(client)
        health = client.get("/v1/healthz").json()
    assert ready["type"] == "ready"
    assert ready["asrFinalDeadlineMs"] == 3000 == health["deadlinesMs"]["asrFinal"]
    assert ready["mtDeadlineMs"] == 1000 == health["deadlinesMs"]["mt"]
    assert ready["providerMode"] == "local"
    assert ready["pcmCapBytes"] == 640000


def test_ready_deadline_follows_a_configured_budget(tmp_path: Path):
    """One source of truth: change the budget, both surfaces move."""
    with local_app(tmp_path, budgets=Budgets(asr_final_deadline_s=2.5)) as client:
        ready = _ready_event(client)
        health = client.get("/v1/healthz").json()
    assert ready["asrFinalDeadlineMs"] == 2500 == health["deadlinesMs"]["asrFinal"]


# --------------------------------------------------------------------------- #
# Full turn over the local engines
# --------------------------------------------------------------------------- #
def test_a_turn_transcribes_and_translates_on_the_local_engines(tmp_path: Path):
    import uuid

    with local_app(tmp_path) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
            turn = str(uuid.uuid4())
            ws.send_json({"v": 1, "type": "start", "turnId": turn, "seq": 1,
                          "direction": "hu-de", "sampleRate": 16000,
                          "format": "pcm_s16le", "channels": 1})
            assert json.loads(ws.receive()["text"])["type"] == "ready"
            for _ in range(8):
                ws.send_bytes(b"\x00\x40" * 320)
            ws.send_json({"v": 1, "type": "end", "turnId": turn, "seq": 2, "reason": "stop"})
            asr_final = json.loads(ws.receive()["text"])
            mt_final = json.loads(ws.receive()["text"])

    assert asr_final["type"] == "asr.final"
    assert asr_final["text"] == "Jó napot kívánok!"
    assert asr_final["sourceLocale"] == "hu-HU"
    assert mt_final["type"] == "mt.final"
    assert mt_final["text"] == "Guten Tag!"
    assert mt_final["engine"] == "local:opus-mt-hu-de-int8"
    assert mt_final["targetLocale"] == "de-DE"


def test_no_partial_events_are_emitted_by_the_local_engines(tmp_path: Path):
    import uuid

    with local_app(tmp_path) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
            turn = str(uuid.uuid4())
            ws.send_json({"v": 1, "type": "start", "turnId": turn, "seq": 1,
                          "direction": "hu-de", "sampleRate": 16000,
                          "format": "pcm_s16le", "channels": 1})
            ws.receive()
            for _ in range(6):
                ws.send_bytes(b"\x00\x40" * 320)
            ws.send_json({"v": 1, "type": "end", "turnId": turn, "seq": 2, "reason": "stop"})
            types = [json.loads(ws.receive()["text"])["type"] for _ in range(2)]
    assert "asr.partial" not in types


def test_a_missing_model_fails_the_turn_closed(tmp_path: Path):
    import uuid

    providers = local_providers(tmp_path)
    asr = LocalASR(tmp_path / "absent", threads=2, model_factory=lambda _d, _t: FakeWhisper())
    with local_app(tmp_path, providers=Providers(asr=asr, mt=providers.mt,
                                                 tts=providers.tts, mode="local")) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
            ws.send_json({"v": 1, "type": "start", "turnId": str(uuid.uuid4()), "seq": 1,
                          "direction": "hu-de", "sampleRate": 16000,
                          "format": "pcm_s16le", "channels": 1})
            assert json.loads(ws.receive()["text"])["type"] == "ready"
            error = json.loads(ws.receive()["text"])
    assert error["type"] == "error"
    assert error["code"] == "asr.provider_unavailable"
    assert error["stage"] == "asr"


# --------------------------------------------------------------------------- #
# Synthesis is closed, typed translation still works
# --------------------------------------------------------------------------- #
def test_synthesize_is_closed_with_the_existing_voice_unavailable_code(tmp_path: Path):
    with local_app(tmp_path) as client:
        response = client.post("/v1/synthesize", headers=HEADERS,
                               json={"locale": "de-DE", "text": "Guten Tag"})
    assert response.status_code == 422
    assert response.json()["code"] == "tts.voice_unavailable"
    assert response.headers.get("cache-control") == "no-store"
    assert not [name for name in response.headers if name.lower().startswith("x-speech-")]


def test_synthesize_still_requires_the_bearer(tmp_path: Path):
    with local_app(tmp_path) as client:
        response = client.post("/v1/synthesize",
                               json={"locale": "de-DE", "text": "Guten Tag"})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.unauthorized"


def test_typed_translation_runs_on_the_local_mt(tmp_path: Path):
    with local_app(tmp_path) as client:
        response = client.post("/v1/translate", headers=HEADERS,
                               json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                     "text": "Nem kérek kávét, köszönöm."})
    assert response.status_code == 200
    body = response.json()
    assert body["text"] == "Guten Tag!"
    assert body["engine"] == "local:opus-mt-hu-de-int8"
    assert body["attempts"] == 1


# --------------------------------------------------------------------------- #
# Legacy cloud keys: ignored, not required, never echoed
# --------------------------------------------------------------------------- #
def test_legacy_azure_keys_are_ignored_and_reported(tmp_path: Path):
    whisper_cache(tmp_path / "whisper" / "base")
    mt_cache(tmp_path / "mt")
    settings = settings_from_env({
        "BROKER_MODE": "personal",
        "BROKER_STATIC_TOKEN_SHA256": DIGEST,
        "BROKER_ALLOW_ENV_SECRETS": "1",
        "HID_ASR_MODEL": str(tmp_path / "whisper" / "base"),
        "HID_MT_DIR": str(tmp_path / "mt"),
        "AZURE_SPEECH_KEY": "legacy-speech-value",
        "AZURE_TRANSLATOR_KEY": "legacy-translator-value",
    })
    with TestClient(create_app(settings)) as client:
        body = client.get("/v1/healthz").json()
    assert body["providers"]["asr"].startswith("local:")
    assert body["legacy"] == {"providerKeysPresent": 2, "used": False}
    dumped = json.dumps(body)
    assert "legacy-speech-value" not in dumped
    assert "legacy-translator-value" not in dumped


def test_cloud_build_is_untouched_without_local_paths():
    """The cloud provider table must not start reporting `local`."""
    settings = settings_from_env({"BROKER_MODE": "personal",
                                  "BROKER_STATIC_TOKEN_SHA256": DIGEST})
    assert build_providers(settings).mode == "cloud"
    assert settings.legacy_provider_key_count == 0
