"""Auth contract: challenges, attestation vs assertion, counters, scopes, fail-closed gates."""

from __future__ import annotations

import time

import pytest
from starlette.testclient import WebSocketDenialResponse

from app.auth import (AppAttestVerifier, AttestationUnavailable, AuthService, InMemoryAuthStore,
                      Proof, TableAuthStore, TokenMinter, build_verifier)
from app.config import FIXTURE_TOKEN_KEY, settings_from_env
from app.errors import BrokerError
from app.main import create_app
from client import FIXTURE_KEY, Broker, make_proof, public_key_for

pytestmark = pytest.mark.fixture


class FakeClock:
    def __init__(self, start: float = 1_000_000.0) -> None:
        self.now = start

    def __call__(self) -> float:
        return self.now

    def advance(self, seconds: float) -> None:
        self.now += seconds


# --------------------------------------------------------------------------- #
# Challenge lifecycle (store level, deterministic clock)
# --------------------------------------------------------------------------- #
def test_challenge_is_single_use():
    clock = FakeClock()
    store = InMemoryAuthStore(clock=clock)
    challenge = _run(store.put_challenge("install-a", 300))
    _run(store.consume_challenge(challenge.challenge, "install-a"))
    with pytest.raises(BrokerError) as exc:
        _run(store.consume_challenge(challenge.challenge, "install-a"))
    assert exc.value.code == "auth.challenge_invalid"


def test_challenge_expires_after_five_minutes():
    clock = FakeClock()
    store = InMemoryAuthStore(clock=clock)
    challenge = _run(store.put_challenge("install-a", 300))
    clock.advance(301)
    with pytest.raises(BrokerError) as exc:
        _run(store.consume_challenge(challenge.challenge, "install-a"))
    assert exc.value.code == "auth.challenge_expired"


def test_challenge_is_bound_to_the_install():
    store = InMemoryAuthStore()
    challenge = _run(store.put_challenge("install-a", 300))
    with pytest.raises(BrokerError) as exc:
        _run(store.consume_challenge(challenge.challenge, "install-b"))
    assert exc.value.code == "auth.challenge_invalid"


def test_expired_challenges_are_swept():
    clock = FakeClock()
    store = InMemoryAuthStore(clock=clock)
    for _ in range(3):
        _run(store.put_challenge("install-a", 300))
    clock.advance(301)
    _run(store.put_challenge("install-a", 300))
    assert store.swept == 3


# --------------------------------------------------------------------------- #
# Token lifecycle
# --------------------------------------------------------------------------- #
def test_token_carries_scope_and_expiry():
    minter = TokenMinter(FIXTURE_TOKEN_KEY, mode="fixture", ttl_s=600)
    token, expires = minter.mint(install_id="install-a", key_id="kid")
    claims = minter.verify(token)
    assert claims.install_id == "install-a"
    assert claims.scopes == frozenset({"conversation", "translate", "synthesize"})
    assert expires - claims.issued_at == 600
    with pytest.raises(BrokerError) as exc:
        claims.require("admin")
    assert exc.value.code == "auth.scope_denied"


def test_expired_token_is_reported_as_retryable():
    minter = TokenMinter(FIXTURE_TOKEN_KEY, mode="fixture", ttl_s=600)
    token, _ = minter.mint(install_id="install-a", key_id="kid",
                           now=time.time() - 1200)
    with pytest.raises(BrokerError) as exc:
        minter.verify(token)
    assert exc.value.code == "auth.token_expired"
    assert exc.value.retryable is True


def test_token_from_another_mode_is_rejected():
    cloud_minter = TokenMinter(FIXTURE_TOKEN_KEY, mode="cloud", ttl_s=600)
    token, _ = cloud_minter.mint(install_id="install-a", key_id="kid")
    with pytest.raises(BrokerError) as exc:
        TokenMinter(FIXTURE_TOKEN_KEY, mode="fixture").verify(token)
    assert exc.value.code == "auth.token_invalid"


# --------------------------------------------------------------------------- #
# Attestation once per install, assertion per session
# --------------------------------------------------------------------------- #
def test_attest_once_then_assert_per_session(client, broker: Broker):
    attested = broker.token
    token = broker.assert_session()
    assert token != attested
    response = client.post("/v1/translate", headers={"authorization": f"Bearer {token}"},
                           json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                 "text": "Szeretnék egy asztalt foglalni holnapra."})
    assert response.status_code == 200


def test_replayed_assertion_counter_is_rejected(broker: Broker):
    broker.assert_session(counter=1)          # registry counter is now 1
    challenge = broker.challenge()
    proof = make_proof(kind="assertion", install_id=broker.install_id, challenge=challenge,
                       public_key_b64=broker.public_key, counter=1)  # replay of counter 1
    response = broker.client.post("/v1/session", json={
        "installId": broker.install_id, "challenge": challenge, "proof": proof})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.attest_counter_replay"


def test_assertion_for_an_unregistered_key_is_rejected(client):
    broker = Broker(client=client, install_id="install-unknown-key")
    challenge = broker.challenge()
    response = client.post("/v1/session", json={
        "installId": broker.install_id, "challenge": challenge,
        "proof": make_proof(kind="assertion", install_id=broker.install_id,
                            challenge=challenge, public_key_b64=broker.public_key,
                            counter=1)})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.attest_invalid"


def test_reused_challenge_over_http_is_rejected(client, broker: Broker):
    challenge = broker.challenge()
    proof = make_proof(kind="assertion", install_id=broker.install_id, challenge=challenge,
                       public_key_b64=broker.public_key, counter=1)
    first = client.post("/v1/session", json={"installId": broker.install_id,
                                            "challenge": challenge, "proof": proof})
    assert first.status_code == 200
    second = client.post("/v1/session", json={"installId": broker.install_id,
                                             "challenge": challenge, "proof": proof})
    assert second.status_code == 409
    assert second.json()["code"] == "auth.challenge_invalid"


def test_stale_challenge_binding_is_rejected(client, broker: Broker):
    """A proof signed over a *different* challenge must not mint a token."""
    challenge = broker.challenge()
    proof = make_proof(kind="assertion", install_id=broker.install_id,
                       challenge="some-other-challenge-value",
                       public_key_b64=broker.public_key, counter=1)
    response = client.post("/v1/session", json={"installId": broker.install_id,
                                               "challenge": challenge, "proof": proof})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.attest_invalid"


# --------------------------------------------------------------------------- #
# Fail-closed gates
# --------------------------------------------------------------------------- #
CLOUD_ENV = {
    "BROKER_MODE": "cloud",
    "BROKER_AUTH_STORE": "table",
    "AZURE_TABLES_ENDPOINT": "https://speechauthtest.table.core.windows.net",
    # base64 of 32 bytes; a real deployment reads this from Key Vault instead
    "BROKER_TOKEN_KEY_B64": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
}


def test_app_attest_without_provisioning_fails_closed():
    settings = settings_from_env(CLOUD_ENV)
    verifier = build_verifier(settings)
    assert isinstance(verifier, AppAttestVerifier)
    assert verifier.provisioned is False
    proof = Proof(kind="assertion", key_id="k" * 64, payload_b64="AAAA", public_key_b64=None)
    with pytest.raises(AttestationUnavailable):
        _run(verifier.verify(install_id="install-a", challenge="c", proof=proof))


def test_cloud_session_endpoint_reports_the_gate(monkeypatch):
    settings = settings_from_env(CLOUD_ENV)
    monkeypatch.setattr(TableAuthStore, "from_settings",
                        classmethod(lambda cls, s: InMemoryAuthStore()))
    with __import__("fastapi.testclient", fromlist=["TestClient"]).TestClient(
            create_app(settings)) as client:
        challenge = client.post("/v1/session/challenge", json={
            "installId": "install-cloud-1", "appVersion": "1.0.0",
            "bundleId": "com.example.speechfixture", "platform": "ios"})
        assert challenge.status_code == 200
        broker = Broker(client=client, install_id="install-cloud-1")
        # The fake verifier is impossible here: the cloud app has no fake to reach.
        response = client.post("/v1/session", json={
            "installId": "install-cloud-1", "challenge": challenge.json()["challenge"],
            "proof": make_proof(kind="attest", install_id="install-cloud-1",
                                challenge=challenge.json()["challenge"],
                                public_key_b64=broker.public_key, counter=0)})
        assert response.status_code == 503
        assert response.json()["code"] == "auth.attest_unavailable"


def test_cloud_uploads_are_refused_without_provider_credentials(monkeypatch):
    settings = settings_from_env(CLOUD_ENV)
    monkeypatch.setattr(TableAuthStore, "from_settings",
                        classmethod(lambda cls, s: InMemoryAuthStore()))
    from fastapi.testclient import TestClient

    with TestClient(create_app(settings)) as client:
        health = client.get("/v1/healthz").json()
        assert health["mode"] == "cloud"
        assert health["providers"] == {"asr": "unconfigured", "mt": "unconfigured",
                                       "tts": "unconfigured"}
        token, _ = client.app.state.broker.auth.mint_token(install_id="install-cloud-2",
                                                           key_id="kid")
        translate = client.post("/v1/translate", headers={"authorization": f"Bearer {token}"},
                                json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                      "text": "Szeretnék egy asztalt foglalni holnapra."})
        assert translate.status_code == 503
        assert translate.json()["code"] == "cloud.not_configured"


def test_fixture_verifier_is_refused_in_cloud_mode():
    from app.auth import FakeAttestationVerifier, TableAuthStore, build_auth_store
    from app.config import ConfigError, fixture_settings

    settings = settings_from_env(CLOUD_ENV)
    assert isinstance(build_verifier(settings), AppAttestVerifier)  # never the fake
    if _has_azure_tables():
        # cloud auth state lives in Table Storage, never in the in-memory fixture store
        assert isinstance(build_auth_store(settings), TableAuthStore)
    else:
        with pytest.raises(ConfigError):
            build_auth_store(settings)  # no SDK -> refuse to boot, do not fake it
    # The fake verifier class exists but is only wired in fixture mode.
    assert isinstance(build_verifier(fixture_settings("/tmp")), FakeAttestationVerifier)


# --------------------------------------------------------------------------- #
# WebSocket authentication
# --------------------------------------------------------------------------- #
def test_ws_without_token_is_denied_before_upgrade(client):
    with pytest.raises(WebSocketDenialResponse) as exc:
        with client.websocket_connect("/v1/conversation"):
            pass
    assert exc.value.status_code == 401
    assert exc.value.json()["code"] == "auth.unauthorized"


def test_ws_with_bad_token_is_denied(client):
    with pytest.raises(WebSocketDenialResponse) as exc:
        with client.websocket_connect("/v1/conversation",
                                      headers={"authorization": "Bearer nonsense"}) as ws:
            ws.receive()
    assert exc.value.status_code == 401


def test_ws_with_expired_token_is_denied(client):
    expired, _ = TokenMinter(FIXTURE_TOKEN_KEY, mode="fixture", ttl_s=600).mint(
        install_id="install-expired", key_id="kid", now=time.time() - 3600)
    with pytest.raises(WebSocketDenialResponse) as exc:
        with client.websocket_connect("/v1/conversation",
                                      headers={"authorization": f"Bearer {expired}"}):
            pass
    assert exc.value.status_code == 401
    assert exc.value.json()["code"] == "auth.token_expired"


def test_ws_requires_conversation_scope(client, app):
    token, _ = app.state.broker.auth.mint_token(install_id="install-scope", key_id="kid",
                                                scopes=("translate",))
    with pytest.raises(WebSocketDenialResponse) as exc:
        with client.websocket_connect("/v1/conversation",
                                      headers={"authorization": f"Bearer {token}"}):
            pass
    assert exc.value.status_code == 403
    assert exc.value.json()["code"] == "auth.scope_denied"


# --------------------------------------------------------------------------- #
# Table Storage conditional writes (needs the cloud extras)
# --------------------------------------------------------------------------- #
class _StubTable:
    """Minimal Table Storage stand-in with real ETag semantics."""

    class Conflict(Exception):
        pass

    def __init__(self) -> None:
        self.rows: dict[tuple[str, str], dict] = {}
        self._etag = 0

    def _next_etag(self) -> str:
        self._etag += 1
        return f"W/\"{self._etag}\""

    def upsert_entity(self, entity: dict) -> None:
        key = (entity["PartitionKey"], entity["RowKey"])
        row = dict(entity)
        row["_etag"] = self._next_etag()
        self.rows[key] = row

    def get_entity(self, partition: str, row_key: str) -> dict:
        row = self.rows.get((partition, row_key))
        if row is None:
            raise KeyError(f"{partition}/{row_key}")
        return dict(row)

    def update_entity(self, entity: dict, mode, etag: str, match_condition) -> None:
        key = (entity["PartitionKey"], entity["RowKey"])
        row = self.rows.get(key)
        if row is None or etag is None or row["_etag"] != etag:
            raise _StubTable.Conflict("etag mismatch")
        row.update({k: v for k, v in entity.items() if k not in ("PartitionKey", "RowKey")})
        row["_etag"] = self._next_etag()

    def query_entities(self, query_filter: str):
        cutoff = int(query_filter.rsplit(" ", 1)[-1])
        return [dict(row) for (partition, _), row in list(self.rows.items())
                if partition == "challenge" and int(row["expiresAt"]) < cutoff]

    def delete_entity(self, partition: str, row_key: str) -> None:
        self.rows.pop((partition, row_key), None)


def _has_azure_tables() -> bool:
    try:
        import azure.data.tables  # noqa: F401,PLC0415 - optional cloud extra
        return True
    except Exception:
        return False


requires_azure_tables = pytest.mark.skipif(
    not _has_azure_tables(),
    reason="azure-data-tables not installed (lean fixture environment; run in the cloud venv)")


@requires_azure_tables
def test_table_store_counter_update_is_conditional():
    pytest.importorskip("azure.data.tables")
    table = _StubTable()
    store = TableAuthStore(table)
    from app.auth import AttestKey  # noqa: F401  (documented shape)
    _run(store.register_key("kid-1", "cHVibGlj", "install-a"))
    key = _run(store.get_key("kid-1"))
    assert key is not None and key.counter == 0
    _run(store.bump_counter("kid-1", 0, 1))
    with pytest.raises(BrokerError) as exc:
        _run(store.bump_counter("kid-1", 0, 1))     # replayed counter, stale ETag
    assert exc.value.code == "auth.attest_counter_replay"
    assert _run(store.get_key("kid-1")).counter == 1


@requires_azure_tables
def test_table_store_challenge_consume_is_single_use():
    pytest.importorskip("azure.data.tables")
    table = _StubTable()
    store = TableAuthStore(table)
    challenge = _run(store.put_challenge("install-a", 300))
    _run(store.consume_challenge(challenge.challenge, "install-a"))
    with pytest.raises(BrokerError) as exc:
        _run(store.consume_challenge(challenge.challenge, "install-a"))
    assert exc.value.code == "auth.challenge_invalid"


# --------------------------------------------------------------------------- #
def _run(coro):
    import asyncio

    return asyncio.run(coro)
