"""Personal mode: one owner, one static bearer token, no App Attest.

These tests are the acceptance criteria for the home-hosted deployment
(owner override of 2026-11-24): the broker on the owner's own box accepts
exactly one credential, keeps only its SHA-256, and refuses to mint anything.
"""

from __future__ import annotations

import contextlib
import hashlib
from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient
from starlette.testclient import WebSocketDenialResponse

from app.auth import (AuthService, NoAttestationVerifier, TokenMinter,
                      AttestationUnavailable)
from app.config import ConfigError, Settings, settings_from_env
from app.errors import BrokerError
from app.main import create_app

TOKEN = "hids3cret-personal-bearer-token-0001"   # >= 24 chars, printable ASCII
DIGEST = hashlib.sha256(TOKEN.encode("ascii")).hexdigest()


def personal_env(**overrides: str) -> dict[str, str]:
    # No provider keys on purpose: the HTTP tests assert that a correct token
    # passes auth and then stops at the provider gate (cloud.not_configured),
    # never that a bogus Azure key is exercised.
    env = {
        "BROKER_MODE": "personal",
        "BROKER_STATIC_TOKEN_SHA256": DIGEST,
        "BROKER_ALLOW_ENV_SECRETS": "1",
    }
    env.update(overrides)
    return env


def personal_settings(**overrides: str) -> Settings:
    return settings_from_env(personal_env(**overrides))


# --------------------------------------------------------------------------- #
# Configuration
# --------------------------------------------------------------------------- #
def test_personal_mode_parses_and_keeps_only_the_digest():
    settings = personal_settings()
    assert settings.mode == "personal" and settings.is_personal
    assert settings.static_bearer_sha256 == bytes.fromhex(DIGEST)
    assert settings.auth_store_kind == "memory"
    assert settings.tables_endpoint is None
    assert settings.app_attest is None
    assert len(settings.token_key) >= 32
    # The token itself is nowhere in the settings object.
    assert TOKEN.encode() not in repr(settings).encode()


def test_personal_mode_requires_the_digest():
    with pytest.raises(ConfigError):
        settings_from_env({"BROKER_MODE": "personal"})


@pytest.mark.parametrize("bad", ["", "zz" * 32, DIGEST[:63], DIGEST + "ab", TOKEN])
def test_personal_mode_rejects_a_malformed_digest(bad: str):
    with pytest.raises(ConfigError):
        settings_from_env({"BROKER_MODE": "personal",
                           "BROKER_STATIC_TOKEN_SHA256": bad})


def test_personal_mode_refuses_production_auth_store():
    with pytest.raises(ConfigError):
        personal_settings(BROKER_AUTH_STORE="table")


def test_personal_mode_refuses_key_vault():
    with pytest.raises(ConfigError):
        personal_settings(AZURE_KEY_VAULT_URI="https://vault.example.net")


def test_personal_mode_refuses_fake_providers():
    with pytest.raises(ConfigError):
        personal_settings(BROKER_ALLOW_FAKE_PROVIDERS="1")


def test_personal_mode_ignores_table_endpoint():
    settings = personal_settings(
        AZURE_TABLES_ENDPOINT="https://acct.table.core.windows.net")
    assert settings.tables_endpoint is None


# --------------------------------------------------------------------------- #
# Credential verification
# --------------------------------------------------------------------------- #
def service(settings: Settings) -> AuthService:
    from app.auth import build_auth_store, build_verifier
    return AuthService(settings, build_auth_store(settings), build_verifier(settings),
                       TokenMinter(settings.token_key, mode=settings.mode))


def test_static_token_grants_all_scopes():
    claims = service(personal_settings()).verify_token(TOKEN)
    assert claims.install_id == "personal"
    assert claims.scopes == frozenset({"conversation", "translate", "synthesize"})
    assert claims.mode == "personal"


@pytest.mark.parametrize("presented", [
    "",
    TOKEN + "x",
    TOKEN[:-1],
    "sv1.eyJzdWIiOiJ4In0.forged",
    TOKEN.upper(),
])
def test_any_other_token_is_refused(presented: str):
    with pytest.raises(BrokerError) as excinfo:
        service(personal_settings()).verify_token(presented)
    assert excinfo.value.spec.code in ("auth.token_invalid", "auth.unauthorized")


def test_non_ascii_token_is_unauthorized_not_a_crash():
    with pytest.raises(BrokerError) as excinfo:
        service(personal_settings()).verify_token("hid-tökén-with-umlauts-000123")
    assert excinfo.value.spec.code == "auth.unauthorized"


def test_attestation_verifier_cannot_verify():
    import asyncio
    with pytest.raises(AttestationUnavailable):
        asyncio.run(NoAttestationVerifier().verify(
            install_id="personal", challenge="c" * 32,
            proof=None))  # type: ignore[arg-type]


# --------------------------------------------------------------------------- #
# HTTP surface
# --------------------------------------------------------------------------- #
@pytest.fixture()
def client() -> Iterator[TestClient]:
    with TestClient(create_app(personal_settings())) as test_client:
        yield test_client


def test_healthz_reports_personal_mode_without_attestation(client: TestClient):
    body = client.get("/v1/healthz").json()
    assert body["mode"] == "personal"
    assert body["auth"] == {"store": "memory", "attest": "not_used"}
    assert TOKEN not in str(body) and DIGEST not in str(body)


def test_ws_upgrade_without_token_is_refused(client: TestClient):
    # The stage matters: no upgrade at all, and the code says "no credential"
    # rather than "bad credential" -- the two are deliberately different.
    with pytest.raises(WebSocketDenialResponse) as denied:
        with client.websocket_connect("/v1/conversation"):
            pass
    assert denied.value.status_code == 401
    assert denied.value.json()["code"] == "auth.unauthorized"


def test_ws_upgrade_with_a_wrong_token_is_refused(client: TestClient):
    with pytest.raises(WebSocketDenialResponse) as denied:
        with client.websocket_connect("/v1/conversation",
                                      headers={"authorization": "Bearer " + TOKEN + "x"}):
            pass
    assert denied.value.status_code == 401
    assert denied.value.json()["code"] == "auth.token_invalid"


def test_challenge_endpoint_is_closed(client: TestClient):
    response = client.post("/v1/session/challenge", json={
        "installId": "personal-owner", "appVersion": "1.1", "bundleId": "com.hid.translator.Hid",
        "platform": "ios"})
    assert response.status_code == 503
    assert response.json()["code"] == "auth.attest_unavailable"


def test_session_endpoint_is_closed(client: TestClient):
    response = client.post("/v1/session", json={
        "installId": "personal-owner", "challenge": "c" * 32,
        "proof": {"kind": "attest", "keyId": "k" * 16, "payloadB64": "AAAAAAAAAAA"}})
    assert response.status_code == 503
    assert response.json()["code"] == "auth.attest_unavailable"


def test_rest_auth_distinguishes_missing_from_wrong_credential(client: TestClient):
    body = {"text": "Szeretnék egy asztalt foglalni.", "sourceLocale": "hu-HU",
            "targetLocale": "de-DE"}
    anonymous = client.post("/v1/translate", json=body)
    assert anonymous.status_code == 401
    assert anonymous.json()["code"] == "auth.unauthorized"

    wrong = client.post("/v1/translate", json=body,
                        headers={"Authorization": "Bearer " + TOKEN + "x"})
    assert wrong.status_code == 401
    assert wrong.json()["code"] == "auth.token_invalid"

    # With the right token the credential gate opens; the request then fails at
    # the provider gate (no Azure keys in a test host), never at auth.
    good = client.post("/v1/translate", json=body,
                       headers={"Authorization": "Bearer " + TOKEN})
    assert good.status_code == 503
    assert good.json()["code"] == "cloud.not_configured"


# --------------------------------------------------------------------------- #
# Provider credentials from the host environment
#
# A home host has no managed identity and personal mode refuses a Key Vault URI,
# so the process environment (systemd ``EnvironmentFile``) is the only place an
# owner can put the two Azure keys. These are behavioural tests through the app
# factory: the point is what ``/v1/healthz`` reports, not how the resolver is
# wired. Dummy values only -- no real credential is ever used here.
# --------------------------------------------------------------------------- #
DUMMY_SPEECH = "dummy-speech-key-not-a-credential-0001"
DUMMY_TRANSLATOR = "dummy-translator-key-not-a-credential-0001"


def _healthz(monkeypatch, *, env_secrets: bool = True):
    """Boot the app the way the systemd unit does: the whole env file is exported.

    ``BROKER_ALLOW_ENV_SECRETS`` is therefore present (or absent) in the process
    environment as well as in the mapping handed to ``settings_from_env`` -- the
    resolver reads the flag from the environment it inspects for keys.
    """
    if env_secrets:
        monkeypatch.setenv("BROKER_ALLOW_ENV_SECRETS", "1")
        settings = personal_settings()
    else:
        monkeypatch.delenv("BROKER_ALLOW_ENV_SECRETS", raising=False)
        settings = personal_settings(BROKER_ALLOW_ENV_SECRETS="0")
    with TestClient(create_app(settings)) as test_client:
        response = test_client.get("/v1/healthz")
    assert response.status_code == 200
    return response


def test_personal_mode_reads_provider_keys_from_the_environment(monkeypatch):
    monkeypatch.setenv("AZURE_SPEECH_KEY", DUMMY_SPEECH)
    monkeypatch.setenv("AZURE_TRANSLATOR_KEY", DUMMY_TRANSLATOR)

    response = _healthz(monkeypatch)

    assert response.json()["providers"] == {"asr": "azure", "mt": "azure", "tts": "azure"}
    # The keys stay server-side: the health answer names providers, never values.
    assert DUMMY_SPEECH not in response.text
    assert DUMMY_TRANSLATOR not in response.text


def test_personal_mode_without_keys_reports_unconfigured(monkeypatch):
    monkeypatch.delenv("AZURE_SPEECH_KEY", raising=False)
    monkeypatch.delenv("AZURE_TRANSLATOR_KEY", raising=False)

    providers = _healthz(monkeypatch).json()["providers"]

    assert providers == {"asr": "unconfigured", "mt": "unconfigured", "tts": "unconfigured"}


def test_personal_mode_requires_the_env_secret_opt_in(monkeypatch):
    monkeypatch.setenv("AZURE_SPEECH_KEY", DUMMY_SPEECH)
    monkeypatch.setenv("AZURE_TRANSLATOR_KEY", DUMMY_TRANSLATOR)

    providers = _healthz(monkeypatch, env_secrets=False).json()["providers"]

    # Reading keys from the environment is a deliberate double opt-in; without
    # the flag a stray AZURE_* variable in the unit's environment changes nothing.
    assert providers == {"asr": "unconfigured", "mt": "unconfigured", "tts": "unconfigured"}


def test_personal_mode_gates_each_provider_on_its_own_key(monkeypatch):
    monkeypatch.setenv("AZURE_SPEECH_KEY", DUMMY_SPEECH)
    monkeypatch.delenv("AZURE_TRANSLATOR_KEY", raising=False)

    providers = _healthz(monkeypatch).json()["providers"]

    # Speech covers ASR and TTS; the typed-translation path stays gated until
    # its own key exists. One missing key must not disable the working stages.
    assert providers == {"asr": "azure", "mt": "unconfigured", "tts": "azure"}


# --------------------------------------------------------------------------- #
# Revocation, limits, sockets and redirects
# --------------------------------------------------------------------------- #
ROTATED_TOKEN = "hidr0tated-personal-bearer-token-0002"
ROTATED_DIGEST = hashlib.sha256(ROTATED_TOKEN.encode("ascii")).hexdigest()

TRANSLATE_BODY = {"text": "Szeretnék egy asztalt foglalni.", "sourceLocale": "hu-HU",
                  "targetLocale": "de-DE"}


def _bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_rotating_the_digest_revokes_the_previous_token():
    # Revocation is "write a new digest, restart": the host never stores the
    # token, so there is nothing to delete -- the old credential simply stops
    # matching.
    with TestClient(create_app(personal_settings())) as before:
        assert before.post("/v1/translate", json=TRANSLATE_BODY,
                           headers=_bearer(TOKEN)).json()["code"] == "cloud.not_configured"

    rotated = personal_settings(BROKER_STATIC_TOKEN_SHA256=ROTATED_DIGEST)
    with TestClient(create_app(rotated)) as after:
        stale = after.post("/v1/translate", json=TRANSLATE_BODY, headers=_bearer(TOKEN))
        assert stale.status_code == 401
        assert stale.json()["code"] == "auth.token_invalid"

        # The new credential clears auth and stops at the provider gate, which is
        # what proves it was authentication (not a blanket refusal) that let it in.
        fresh = after.post("/v1/translate", json=TRANSLATE_BODY,
                           headers=_bearer(ROTATED_TOKEN))
        assert fresh.status_code == 503
        assert fresh.json()["code"] == "cloud.not_configured"


def test_connection_ceiling_is_enforced_and_released_on_close():
    with TestClient(create_app(personal_settings())) as client:
        headers = _bearer(TOKEN)
        with contextlib.ExitStack() as held:
            held.enter_context(client.websocket_connect("/v1/conversation", headers=headers))
            held.enter_context(client.websocket_connect("/v1/conversation", headers=headers))

            with pytest.raises(WebSocketDenialResponse) as denied:
                with client.websocket_connect("/v1/conversation", headers=headers):
                    pass
            assert denied.value.status_code == 429
            assert denied.value.json()["code"] == "limit.concurrency"

        # Closing the two sockets returns their slots; a leaked counter would
        # lock the owner out until the service restarted.
        with client.websocket_connect("/v1/conversation", headers=headers):
            pass


def test_translate_rate_limit_applies_to_the_single_personal_identity(client: TestClient):
    headers = _bearer(TOKEN)
    for _ in range(60):
        assert client.post("/v1/translate", json=TRANSLATE_BODY,
                           headers=headers).status_code == 503

    limited = client.post("/v1/translate", json=TRANSLATE_BODY, headers=headers)

    assert limited.status_code == 429
    assert limited.json()["code"] == "limit.rate"
    assert int(limited.headers["Retry-After"]) >= 1


def test_trailing_slash_paths_are_not_redirected(client: TestClient):
    raw = client.post("/v1/translate/", json=TRANSLATE_BODY, follow_redirects=False)

    # The contract uses exact paths. Starlette's automatic slash redirect builds
    # an absolute Location from the request URL, which behind the TLS terminator
    # is http://<host>/... -- a redirect straight into ATS rejection. An unknown
    # path must be an honest 404 instead.
    assert raw.status_code == 404
