"""Personal mode: one owner, one static bearer token, no App Attest.

These tests are the acceptance criteria for the home-hosted deployment
(owner override of 2026-11-24): the broker on the owner's own box accepts
exactly one credential, keeps only its SHA-256, and refuses to mint anything.
"""

from __future__ import annotations

import hashlib
from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient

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
    with pytest.raises(Exception):
        with client.websocket_connect("/v1/conversation"):
            pass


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
