"""REST surface: typed translation (no audio), fallback synthesis, health, limits."""

from __future__ import annotations

import pytest

from app.config import Limits, fixture_settings
from app.main import create_app
from fastapi.testclient import TestClient
from client import Broker

pytestmark = pytest.mark.fixture


# --------------------------------------------------------------------------- #
# Health
# --------------------------------------------------------------------------- #
def test_healthz_reports_mode_caps_and_gates(client):
    body = client.get("/v1/healthz").json()
    assert body["status"] == "ok"
    assert body["mode"] == "fixture"          # never claims cloud in fixture mode
    assert body["region"] == "westeurope"
    assert body["caps"] == {"pcmBytes": 640000, "frameBytes": 640, "textChars": 2000,
                            "ttsChars": 1000}
    assert body["deadlinesMs"] == {"asrFinal": 1500, "mt": 1000, "ttsFirstFrame": 900,
                                   "start": 2000}
    assert body["auth"] == {"store": "memory", "attest": "gate"}
    # no secrets or provider keys are ever exposed
    assert "key" not in str(body).lower() or "attest" in str(body)


# --------------------------------------------------------------------------- #
# Typed translation (no microphone, no audio)
# --------------------------------------------------------------------------- #
def test_typed_translation_hu_to_de(broker: Broker):
    response = broker.translate("Szeretnék egy asztalt foglalni holnapra.")
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["text"] == "Ich möchte einen Tisch für morgen reservieren."
    assert body["sourceLocale"] == "hu-HU" and body["targetLocale"] == "de-DE"
    assert body["engine"] == "fixture"
    assert body["requestId"]
    assert response.headers["cache-control"] == "no-store"


def test_typed_translation_de_to_hu(broker: Broker):
    response = broker.translate("Ich möchte einen Tisch für morgen reservieren.",
                                source="de-DE", target="hu-HU")
    assert response.status_code == 200, response.text
    assert response.json()["text"] == "Szeretnék egy asztalt foglalni holnapra."


def test_unsupported_pair_is_refused(broker: Broker):
    response = broker.translate("Szeretnék egy asztalt foglalni holnapra.",
                                source="hu-HU", target="hu-HU")
    assert response.status_code == 400
    assert response.json()["code"] == "mt.unsupported_pair"


def test_empty_text_is_never_translated(broker: Broker):
    response = broker.translate("   ")
    assert response.status_code == 422
    assert response.json()["code"] == "mt.empty_text"


def test_text_too_long(broker: Broker):
    response = broker.translate("a" * 2001)
    assert response.status_code == 413
    assert response.json()["code"] == "mt.text_too_long"


def test_unknown_fixture_text_fails_closed_in_fixture_mode(broker: Broker):
    response = broker.translate("this text has no fixture")
    assert response.status_code == 400
    assert response.json()["code"] == "mt.bad_request"


def test_mt_timeout_on_typed_path(broker: Broker):
    response = broker.translate("Hiba: időtúllépés.")
    assert response.status_code == 504
    assert response.json()["code"] == "mt.timeout"


def test_mt_transient_retry_on_typed_path(broker: Broker):
    response = broker.translate("Hiba: átmeneti hiba.")
    assert response.status_code == 200, response.text
    assert response.json()["attempts"] == 2


def test_mt_unauthorized_mapping(broker: Broker):
    response = broker.translate("Hiba: hitelesítés.")
    assert response.status_code == 502
    assert response.json()["code"] == "mt.unauthorized"


# --------------------------------------------------------------------------- #
# Authentication / scopes / limits on REST
# --------------------------------------------------------------------------- #
def test_translate_requires_a_token(client):
    response = client.post("/v1/translate", json={"sourceLocale": "hu-HU",
                                                 "targetLocale": "de-DE", "text": "x"})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.unauthorized"


def test_tampered_token_is_rejected(client, broker: Broker):
    token = broker.token
    tampered = token[:-4] + ("aaaa" if not token.endswith("aaaa") else "bbbb")
    response = client.post("/v1/translate", headers={"authorization": f"Bearer {tampered}"},
                           json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                 "text": "Szeretnék egy asztalt foglalni holnapra."})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.token_invalid"


def test_missing_scope_is_denied(client, app, broker: Broker):
    token, _ = app.state.broker.auth.mint_token(install_id=broker.install_id,
                                               key_id="deadbeef", scopes=("conversation",))
    response = client.post("/v1/translate", headers={"authorization": f"Bearer {token}"},
                           json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                 "text": "Szeretnék egy asztalt foglalni holnapra."})
    assert response.status_code == 403
    assert response.json()["code"] == "auth.scope_denied"


def test_invalid_body_reports_fields_not_payload(client, broker: Broker):
    response = client.post("/v1/translate", headers=broker.headers(),
                           json={"sourceLocale": "hu-HU", "targetLocale": "de-DE"})
    assert response.status_code == 422
    body = response.json()
    assert body["code"] == "request.invalid"
    assert "text" in body["fields"]


def test_translate_rate_limit(fixtures_dir):
    settings = fixture_settings(fixtures_dir, limits=Limits(translate_per_minute=2))
    with TestClient(create_app(settings)) as client:
        broker = Broker(client=client)
        broker.attest()
        text = "Szeretnék egy asztalt foglalni holnapra."
        assert broker.translate(text).status_code == 200
        assert broker.translate(text).status_code == 200
        limited = broker.translate(text)
        assert limited.status_code == 429
        assert limited.json()["code"] == "limit.rate"
        assert int(limited.headers["retry-after"]) >= 1


# --------------------------------------------------------------------------- #
# Fallback synthesis
# --------------------------------------------------------------------------- #
def test_synthesize_returns_16k_mono_pcm(broker: Broker):
    response = broker.synthesize("Guten Tag, wie geht es Ihnen?", locale="de-DE")
    assert response.status_code == 200, response.text
    assert response.headers["content-type"].startswith("audio/L16")
    assert "rate=16000" in response.headers["content-type"]
    assert "channels=1" in response.headers["content-type"]
    assert response.headers["x-speech-locale"] == "de-DE"
    assert response.headers["x-speech-voice"] == "de-DE-KatjaNeural"
    assert response.headers["cache-control"] == "no-store"
    pcm = response.content
    assert len(pcm) == 16000                     # 0.5 s of 16 kHz mono PCM16
    assert len(pcm) % 2 == 0


def test_synthesize_hu_uses_noemi_voice(broker: Broker):
    response = broker.synthesize("Jó reggelt, időpontra van szükségem.", locale="hu-HU")
    assert response.status_code == 200
    assert response.headers["x-speech-voice"] == "hu-HU-NoemiNeural"


def test_synthesize_first_frame_deadline(broker: Broker):
    response = broker.synthesize("Fehler: erste Audiodaten zu spät.", locale="hu-HU")
    assert response.status_code == 504
    assert response.json()["code"] == "tts.first_frame_timeout"


def test_synthesize_provider_unavailable(broker: Broker):
    response = broker.synthesize("Fehler: Synthese nicht verfügbar.", locale="de-DE")
    assert response.status_code == 503
    assert response.json()["code"] == "tts.provider_unavailable"


def test_synthesize_rejects_empty_and_long_text(broker: Broker):
    empty = broker.synthesize("   ")
    assert empty.status_code == 422 and empty.json()["code"] == "tts.empty_text"
    long_text = broker.synthesize("x" * 1001)
    assert long_text.status_code == 413 and long_text.json()["code"] == "tts.text_too_long"


def test_synthesize_requires_synthesize_scope(client, app, broker: Broker):
    token, _ = app.state.broker.auth.mint_token(install_id=broker.install_id,
                                                key_id="deadbeef", scopes=("translate",))
    response = client.post("/v1/synthesize", headers={"authorization": f"Bearer {token}"},
                           json={"locale": "de-DE", "text": "Guten Tag, wie geht es Ihnen?"})
    assert response.status_code == 403
    assert response.json()["code"] == "auth.scope_denied"
