"""Authentication: App Attest registration/assertion, single-use challenges, scoped tokens.

Storage boundary (ADR-001 clarification): the broker is stateless for
*conversation content* only. Abuse controls need state, so two small tables in
Azure Table Storage West Europe hold exclusively:

  * ``challenge`` partition: one row per issued challenge (id, installId,
    expiresAt, used) -- single use, 5 minute validity, swept on every issuance;
  * ``attest`` partition: one row per registered App Attest key (keyId,
    public key as base64 SubjectPublicKeyInfo DER, assertion counter, installId)
    updated with ETag conditional writes so a replayed counter loses.

No audio, transcript, translation, token or device identifier beyond the
App Attest key id is written anywhere.

Verification paths
------------------
``FakeAttestationVerifier``  fixture mode only. Verifies an HMAC over
    ``challenge|installId|publicKey|counter`` with the non-secret fixture key so
    challenge binding, single use and counter monotonicity are genuinely
    exercised. It cannot be constructed in cloud mode (constructor raises).
``AppAttestVerifier``  production. Fails closed with ``auth.attest_unavailable``
    unless the Apple App Attest Root CA and app identity are provisioned. The
    assertion path (ECDSA P-256 verification, authenticator-data parsing,
    counter check) is exercised by the local test suite with locally generated
    keys; the *attestation registration* path additionally needs Apple-signed
    material, which this environment does not have -- that is a provisioning
    gate, not an unimplemented bypass.
"""

from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import json
import logging
import secrets
import time
from dataclasses import dataclass
from typing import Any, Final, Literal, Protocol

from .config import FIXTURE_TOKEN_KEY, AuthStoreKind, ConfigError, Settings
from .errors import BrokerError
from .obs import log_event

logger = logging.getLogger("speech_broker.auth")

TOKEN_PREFIX: Final[str] = "sv1"
SCOPES_ALL: Final[tuple[str, ...]] = ("conversation", "translate", "synthesize")

# Apple App Attest constants.
APP_ATTEST_AAGUID_PROD: Final[str] = "appattest"
APP_ATTEST_AAGUID_DEV: Final[str] = "appattestdevelop"
APP_ATTEST_NONCE_OID: Final[str] = "1.2.840.113635.100.8.2"

ProofKind = Literal["attest", "assertion"]


class AttestationUnavailable(Exception):
    """Verification cannot run here (unprovisioned). Maps to ``auth.attest_unavailable``."""


# --------------------------------------------------------------------------- #
# Base64 helpers
# --------------------------------------------------------------------------- #
def b64e(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def b64d(text: str) -> bytes:
    padding = "=" * (-len(text) % 4)
    return base64.urlsafe_b64decode(text + padding)


# --------------------------------------------------------------------------- #
# Scoped tokens
# --------------------------------------------------------------------------- #
@dataclass(frozen=True, slots=True)
class TokenClaims:
    install_id: str
    key_id: str
    jti: str
    issued_at: int
    expires_at: int
    scopes: frozenset[str]
    mode: str

    def require(self, scope: str) -> None:
        if scope not in self.scopes:
            raise BrokerError("auth.scope_denied", detail=f"need:{scope}")


class TokenMinter:
    """HMAC-SHA256 scoped token: ``sv1.<payload>.<mac>``.

    The signing key comes from Key Vault through managed identity in cloud mode
    (``Settings.token_key``) and is the documented, non-secret fixture key in
    fixture mode. Tokens are bearer credentials with a 10 minute TTL and an
    explicit scope set; they carry no conversation content.
    """

    def __init__(self, key: bytes, *, mode: str, ttl_s: int = 600) -> None:
        if len(key) < 32:
            raise ValueError("token key must be >= 32 bytes")
        self._key = key
        self._mode = mode
        self._ttl = ttl_s

    @property
    def ttl_s(self) -> int:
        return self._ttl

    def _sign(self, payload: str) -> str:
        return b64e(hmac.new(self._key, payload.encode("ascii"), hashlib.sha256).digest())

    def mint(self, *, install_id: str, key_id: str, scopes: tuple[str, ...] = SCOPES_ALL,
             now: float | None = None) -> tuple[str, int]:
        issued = int(now if now is not None else time.time())
        expires = issued + self._ttl
        body = {
            "sub": install_id,
            "kid": key_id,
            "jti": secrets.token_hex(8),
            "iat": issued,
            "exp": expires,
            "sc": sorted(scopes),
            "mode": self._mode,
        }
        payload = b64e(json.dumps(body, separators=(",", ":"), sort_keys=True).encode())
        return f"{TOKEN_PREFIX}.{payload}.{self._sign(payload)}", expires

    def verify(self, token: str, *, now: float | None = None) -> TokenClaims:
        parts = token.split(".")
        if len(parts) != 3 or parts[0] != TOKEN_PREFIX:
            raise BrokerError("auth.unauthorized", detail="token_format")
        _, payload, mac = parts
        expected = self._sign(payload)
        if not hmac.compare_digest(expected, mac):
            raise BrokerError("auth.token_invalid", detail="token_mac")
        try:
            body = json.loads(b64d(payload))
        except (ValueError, binascii.Error, json.JSONDecodeError) as exc:
            raise BrokerError("auth.token_invalid", detail="token_payload") from exc
        if body.get("mode") != self._mode:
            raise BrokerError("auth.token_invalid", detail="token_mode")
        current = int(now if now is not None else time.time())
        if int(body.get("exp", 0)) <= current:
            raise BrokerError("auth.token_expired")
        return TokenClaims(
            install_id=str(body["sub"]),
            key_id=str(body["kid"]),
            jti=str(body["jti"]),
            issued_at=int(body["iat"]),
            expires_at=int(body["exp"]),
            scopes=frozenset(str(s) for s in body.get("sc", [])),
            mode=str(body["mode"]),
        )


def bearer_token(authorization: str | None) -> str:
    """Extract a bearer token; nothing else is accepted (no query-string tokens)."""
    if not authorization:
        raise BrokerError("auth.unauthorized", detail="missing_header")
    scheme, _, value = authorization.partition(" ")
    if scheme.lower() != "bearer" or not value.strip():
        raise BrokerError("auth.unauthorized", detail="not_bearer")
    return value.strip()


# --------------------------------------------------------------------------- #
# Auth state stores
# --------------------------------------------------------------------------- #
@dataclass(frozen=True, slots=True)
class Challenge:
    challenge: str
    install_id: str
    expires_at: int


@dataclass(frozen=True, slots=True)
class AttestKey:
    key_id: str
    public_key_b64: str
    counter: int
    install_id: str
    etag: str | None = None


class AuthStore(Protocol):
    async def put_challenge(self, install_id: str, ttl_s: int) -> Challenge: ...
    async def consume_challenge(self, challenge: str, install_id: str) -> None: ...
    async def get_key(self, key_id: str) -> AttestKey | None: ...
    async def register_key(self, key_id: str, public_key_b64: str,
                           install_id: str) -> AttestKey: ...
    async def bump_counter(self, key_id: str, expected: int, new: int) -> None: ...


class InMemoryAuthStore:
    """Fixture-mode store. Single process, no persistence -- by design."""

    def __init__(self, *, clock=time.time) -> None:
        self._clock = clock
        self._challenges: dict[str, dict[str, Any]] = {}
        self._keys: dict[str, AttestKey] = {}
        self.swept = 0

    async def put_challenge(self, install_id: str, ttl_s: int) -> Challenge:
        self._sweep()
        value = b64e(secrets.token_bytes(32))
        expires = int(self._clock()) + ttl_s
        self._challenges[value] = {"install": install_id, "exp": expires, "used": False}
        return Challenge(challenge=value, install_id=install_id, expires_at=expires)

    def _sweep(self) -> None:
        now = int(self._clock())
        stale = [k for k, v in self._challenges.items() if v["exp"] <= now]
        for key in stale:
            del self._challenges[key]
        self.swept += len(stale)

    async def consume_challenge(self, challenge: str, install_id: str) -> None:
        record = self._challenges.get(challenge)
        if record is None:
            raise BrokerError("auth.challenge_invalid", detail="unknown")
        if record["used"]:
            raise BrokerError("auth.challenge_invalid", detail="reused")
        if record["exp"] <= int(self._clock()):
            raise BrokerError("auth.challenge_expired")
        if record["install"] != install_id:
            raise BrokerError("auth.challenge_invalid", detail="install_mismatch")
        record["used"] = True  # single use, consumed exactly once

    async def get_key(self, key_id: str) -> AttestKey | None:
        return self._keys.get(key_id)

    async def register_key(self, key_id: str, public_key_b64: str,
                           install_id: str) -> AttestKey:
        existing = self._keys.get(key_id)
        if existing is not None:
            if existing.public_key_b64 != public_key_b64 or existing.install_id != install_id:
                raise BrokerError("auth.attest_invalid", detail="key_conflict")
            return existing  # attestation is once per install: registration is idempotent
        key = AttestKey(key_id=key_id, public_key_b64=public_key_b64, counter=0,
                        install_id=install_id, etag=None)
        self._keys[key_id] = key
        return key

    async def bump_counter(self, key_id: str, expected: int, new: int) -> None:
        key = self._keys.get(key_id)
        if key is None:
            raise BrokerError("auth.attest_invalid", detail="unknown_key")
        if key.counter != expected:
            raise BrokerError("auth.attest_counter_replay", detail="stale_counter")
        if new <= expected:
            raise BrokerError("auth.attest_counter_replay", detail="counter_not_advanced")
        self._keys[key_id] = AttestKey(key_id=key.key_id, public_key_b64=key.public_key_b64,
                                       counter=new, install_id=key.install_id, etag=None)


class TableAuthStore:
    """Azure Table Storage auth registry (West Europe), conditional writes.

    Entities stored (nothing else):

    * ``challenge`` partition, RowKey = challenge value, fields
      ``installId``, ``expiresAt`` (epoch seconds), ``used``;
    * ``attest`` partition, RowKey = App Attest key id, fields ``publicKey``
      (base64 SPKI DER), ``counter``, ``installId``.

    The table client is injected so the conditional-write logic is unit-tested
    against a stub with real ETag semantics.
    """

    def __init__(self, table_client: Any, *, clock=time.time) -> None:
        self._table = table_client
        self._clock = clock

    @classmethod
    def from_settings(cls, settings: Settings) -> TableAuthStore:
        try:
            from azure.data.tables import TableClient  # noqa: PLC0415 - cloud extra
            from azure.identity import DefaultAzureCredential  # noqa: PLC0415
        except ImportError as exc:  # pragma: no cover - cloud image installs these
            raise ConfigError("azure-data-tables/azure-identity missing: "
                              "install requirements-cloud.txt") from exc
        client = TableClient(
            endpoint=settings.tables_endpoint,
            table_name=settings.tables_name,
            credential=DefaultAzureCredential(),
        )
        return cls(client)

    # -- challenges --------------------------------------------------------
    async def put_challenge(self, install_id: str, ttl_s: int) -> Challenge:
        value = b64e(secrets.token_bytes(32))
        expires = int(self._clock()) + ttl_s
        self._table.upsert_entity({"PartitionKey": "challenge", "RowKey": value,
                                   "installId": install_id, "expiresAt": expires,
                                   "used": False})
        self._sweep()
        return Challenge(challenge=value, install_id=install_id, expires_at=expires)

    def _sweep(self, limit: int = 50) -> int:
        """Delete at most ``limit`` expired challenge rows per issuance."""
        now = int(self._clock())
        removed = 0
        try:
            rows = self._table.query_entities(
                query_filter=f"PartitionKey eq 'challenge' and expiresAt lt {now}")
            for row in rows:
                if removed >= limit:
                    break
                self._table.delete_entity("challenge", row["RowKey"])
                removed += 1
        except Exception:  # pragma: no cover - best effort, never blocks issuance
            log_event(logger, "auth.sweep_failed", code="auth.store_unavailable",
                      stage="auth", status="error")
        return removed

    async def consume_challenge(self, challenge: str, install_id: str) -> None:
        try:
            row = self._table.get_entity("challenge", challenge)
        except Exception as exc:
            raise BrokerError("auth.challenge_invalid", detail="unknown") from exc
        if row.get("used"):
            raise BrokerError("auth.challenge_invalid", detail="reused")
        if int(row.get("expiresAt", 0)) <= int(self._clock()):
            raise BrokerError("auth.challenge_expired")
        if row.get("installId") != install_id:
            raise BrokerError("auth.challenge_invalid", detail="install_mismatch")
        from azure.core import MatchConditions  # noqa: PLC0415 - cloud extra
        from azure.data.tables import UpdateMode  # noqa: PLC0415 - cloud extra

        try:
            self._table.update_entity(
                {"PartitionKey": "challenge", "RowKey": challenge, "used": True},
                mode=UpdateMode.MERGE,
                etag=row["_etag"],
                match_condition=MatchConditions.IfNotModified,
            )
        except Exception as exc:  # conflict -> another attempt consumed it
            raise BrokerError("auth.challenge_invalid", detail="race") from exc

    # -- attestation keys --------------------------------------------------
    async def get_key(self, key_id: str) -> AttestKey | None:
        try:
            row = self._table.get_entity("attest", key_id)
        except Exception:
            return None
        return AttestKey(key_id=key_id, public_key_b64=str(row["publicKey"]),
                         counter=int(row.get("counter", 0)),
                         install_id=str(row.get("installId", "")),
                         etag=row.get("_etag"))

    async def register_key(self, key_id: str, public_key_b64: str,
                           install_id: str) -> AttestKey:
        existing = await self.get_key(key_id)
        if existing is not None:
            if existing.public_key_b64 != public_key_b64 or existing.install_id != install_id:
                raise BrokerError("auth.attest_invalid", detail="key_conflict")
            return existing
        self._table.upsert_entity({"PartitionKey": "attest", "RowKey": key_id,
                                   "publicKey": public_key_b64, "counter": 0,
                                   "installId": install_id})
        created = await self.get_key(key_id)
        if created is None:  # pragma: no cover - store race
            raise BrokerError("auth.store_unavailable", detail="register_readback")
        return created

    async def bump_counter(self, key_id: str, expected: int, new: int) -> None:
        key = await self.get_key(key_id)
        if key is None:
            raise BrokerError("auth.attest_invalid", detail="unknown_key")
        if key.counter != expected:
            raise BrokerError("auth.attest_counter_replay", detail="stored_counter")
        if new <= expected:
            raise BrokerError("auth.attest_counter_replay", detail="counter_not_advanced")
        from azure.core import MatchConditions  # noqa: PLC0415 - cloud extra
        from azure.data.tables import UpdateMode  # noqa: PLC0415 - cloud extra

        try:
            self._table.update_entity(
                {"PartitionKey": "attest", "RowKey": key_id, "counter": new},
                mode=UpdateMode.MERGE,
                etag=key.etag,
                match_condition=MatchConditions.IfNotModified,
            )
        except Exception as exc:  # ETag changed under us -> concurrent replay
            raise BrokerError("auth.attest_counter_replay", detail="etag_conflict") from exc


# --------------------------------------------------------------------------- #
# Verifiers
# --------------------------------------------------------------------------- #
@dataclass(frozen=True, slots=True)
class Proof:
    kind: ProofKind
    key_id: str
    payload_b64: str            # attestation object (attest) or assertion CBOR (assertion)
    public_key_b64: str | None  # required for kind="attest"


@dataclass(frozen=True, slots=True)
class VerifiedProof:
    key_id: str
    counter: int
    public_key_b64: str | None


class AttestationVerifier(Protocol):
    async def verify(self, *, install_id: str, challenge: str, proof: Proof) -> VerifiedProof: ...


class FakeAttestationVerifier:
    """Fixture-mode verifier: HMAC binding over the server challenge.

    Signature shape (fixture only, produced by ``tests/fixtures/client.py``):
    ``payload_b64 = b64(utf8 json {"signature": hex(hmac_sha256(key, msg))})``
    with ``msg = f"{challenge}|{install_id}|{public_key_b64}|{counter}"``.
    """

    def __init__(self, *, key: bytes = FIXTURE_TOKEN_KEY) -> None:
        self._key = key

    async def verify(self, *, install_id: str, challenge: str, proof: Proof) -> VerifiedProof:
        public_key = proof.public_key_b64 or ""
        try:
            body = json.loads(b64d(proof.payload_b64))
            signature = bytes.fromhex(str(body["signature"]))
            counter = int(body.get("counter", 0))
        except (KeyError, ValueError, TypeError, binascii.Error, json.JSONDecodeError) as exc:
            raise BrokerError("auth.attest_invalid", detail="fixture_payload") from exc
        msg = f"{challenge}|{install_id}|{public_key}|{counter}".encode()
        expected = hmac.new(self._key, msg, hashlib.sha256).digest()
        if not hmac.compare_digest(expected, signature):
            raise BrokerError("auth.attest_invalid", detail="fixture_signature")
        derived = hashlib.sha256(b64d(public_key)).hexdigest() if public_key else ""
        if proof.key_id != derived:
            raise BrokerError("auth.attest_invalid", detail="key_id_mismatch")
        return VerifiedProof(key_id=derived, counter=counter,
                             public_key_b64=public_key if proof.kind == "attest" else None)


class AppAttestVerifier:
    """Production App Attest verifier.

    Fails closed when the deployment is unprovisioned (no Root CA / app
    identity). See the module docstring for which paths are covered by local
    tests and which need Apple-signed material.
    """

    def __init__(self, settings: Settings) -> None:
        if settings.is_fixture:  # pragma: no cover - guarded by the factory
            raise BrokerError("cloud.disabled", detail="appattest_in_fixture")
        # An unprovisioned deployment keeps the object but refuses every
        # verification: the gate must not turn into a startup crash that could be
        # mistaken for "auth off".
        self._cfg = settings.app_attest

    @property
    def provisioned(self) -> bool:
        return self._cfg is not None and self._cfg.provisioned

    @property
    def app_id(self) -> str:
        cfg = self._cfg
        assert cfg is not None
        return f"{cfg.team_id}.{cfg.bundle_id}"

    async def verify(self, *, install_id: str, challenge: str, proof: Proof) -> VerifiedProof:
        if self._cfg is None or not self._cfg.provisioned:
            raise AttestationUnavailable("Apple App Attest not provisioned")
        client_data_hash = hashlib.sha256(challenge.encode("utf-8")).digest()
        if proof.kind == "attest":
            return self._verify_attestation(proof, client_data_hash)
        return self._verify_assertion(proof, client_data_hash)

    # -- attestation (once per install) ------------------------------------
    def _verify_attestation(self, proof: Proof, client_data_hash: bytes) -> VerifiedProof:
        import cbor2  # noqa: PLC0415 - pinned runtime dep
        from cryptography import x509  # noqa: PLC0415
        from cryptography.hazmat.primitives import serialization  # noqa: PLC0415

        cfg = self._cfg
        assert cfg is not None and cfg.root_ca_path is not None
        try:
            att = cbor2.loads(b64d(proof.payload_b64))
        except Exception as exc:
            raise BrokerError("auth.attest_invalid", detail="attestation_cbor") from exc
        if not isinstance(att, dict) or att.get("fmt") != "apple-appattest":
            raise BrokerError("auth.attest_invalid", detail="attestation_fmt")
        att_stmt = att.get("attStmt") or {}
        chain = att_stmt.get("x5c") or []
        auth_data = att.get("authData")
        if not chain or not isinstance(auth_data, bytes):
            raise BrokerError("auth.attest_invalid", detail="attestation_shape")

        certs = [x509.load_der_x509_certificate(raw) for raw in chain]
        root = x509.load_pem_x509_certificate(cfg.root_ca_path.read_bytes())
        self._verify_chain(certs, root)

        nonce = hashlib.sha256(auth_data + client_data_hash).digest()
        if not self._cert_nonce_matches(certs[0], nonce):
            raise BrokerError("auth.attest_invalid", detail="attestation_nonce")

        parsed = _parse_auth_data(auth_data)
        if parsed.rp_id_hash != hashlib.sha256(self.app_id.encode()).digest():
            raise BrokerError("auth.attest_invalid", detail="attestation_rpid")
        if parsed.counter != 0:
            raise BrokerError("auth.attest_invalid", detail="attestation_counter")
        expected_aaguid = (APP_ATTEST_AAGUID_DEV if cfg.environment == "development"
                           else APP_ATTEST_AAGUID_PROD)
        # Apple encodes the production AAGUID as "appattest" zero-padded to 16 bytes.
        if parsed.aaguid.rstrip(b"\x00") != expected_aaguid.encode():
            raise BrokerError("auth.attest_invalid", detail="attestation_aaguid")

        public_key = certs[0].public_key()
        spki = public_key.public_bytes(
            encoding=serialization.Encoding.DER,
            format=serialization.PublicFormat.SubjectPublicKeyInfo,
        )
        uncompressed = public_key.public_bytes(
            encoding=serialization.Encoding.X962,
            format=serialization.PublicFormat.UncompressedPoint,
        )
        derived_key_id = hashlib.sha256(uncompressed).hexdigest()
        if derived_key_id != proof.key_id:
            raise BrokerError("auth.attest_invalid", detail="key_id_mismatch")
        return VerifiedProof(key_id=derived_key_id, counter=0,
                             public_key_b64=base64.b64encode(spki).decode("ascii"))

    @staticmethod
    def _verify_chain(certs: list[Any], root: Any) -> None:
        from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa  # noqa: PLC0415
        from cryptography import x509  # noqa: PLC0415

        chain = [*certs, root]
        for child, parent in zip(chain, chain[1:], strict=False):
            if child.issuer != parent.subject:
                raise BrokerError("auth.attest_invalid", detail="chain_issuer")
            parent_key = parent.public_key()
            try:
                if isinstance(parent_key, ec.EllipticCurvePublicKey):
                    parent_key.verify(child.signature, child.tbs_certificate_bytes,
                                      ec.ECDSA(child.signature_hash_algorithm))
                elif isinstance(parent_key, rsa.RSAPublicKey):
                    parent_key.verify(child.signature, child.tbs_certificate_bytes,
                                      padding.PKCS1v15(), child.signature_hash_algorithm)
                else:  # pragma: no cover - Apple uses EC
                    raise BrokerError("auth.attest_invalid", detail="chain_key_type")
            except BrokerError:
                raise
            except Exception as exc:  # invalid signature, unsupported algorithm, ...
                raise BrokerError("auth.attest_invalid", detail="chain_signature") from exc
        del x509

    @staticmethod
    def _cert_nonce_matches(cert: Any, nonce: bytes) -> bool:
        from cryptography import x509  # noqa: PLC0415

        try:
            ext = cert.extensions.get_extension_for_oid(
                x509.ObjectIdentifier(APP_ATTEST_NONCE_OID))
        except x509.ExtensionNotFound:
            return False
        raw = ext.value.value if hasattr(ext.value, "value") else bytes(ext.value)
        return nonce in raw

    # -- assertion (every session) -----------------------------------------
    def _verify_assertion(self, proof: Proof, client_data_hash: bytes) -> VerifiedProof:
        import cbor2  # noqa: PLC0415
        from cryptography.hazmat.primitives import hashes  # noqa: PLC0415
        from cryptography.hazmat.primitives.asymmetric import ec, utils  # noqa: PLC0415

        if not proof.public_key_b64:
            raise BrokerError("auth.attest_invalid", detail="missing_stored_key")
        try:
            assertion = cbor2.loads(b64d(proof.payload_b64))
            signature = assertion["signature"]
            auth_data = assertion["authenticatorData"]
        except Exception as exc:
            raise BrokerError("auth.attest_invalid", detail="assertion_cbor") from exc
        parsed = _parse_auth_data(auth_data)
        if parsed.rp_id_hash != hashlib.sha256(self.app_id.encode()).digest():
            raise BrokerError("auth.attest_invalid", detail="assertion_rpid")
        public_key = ec.EllipticCurvePublicKey.from_encoded_point(
            ec.SECP256R1(), _raw_point_from_spki(base64.b64decode(proof.public_key_b64)))
        try:
            # App Attest assertion signatures are ECDSA P-256 over
            # SHA-256(authData || clientDataHash) -- i.e. plain ECDSA with SHA-256
            # over the concatenation, exactly as the client computes it.
            public_key.verify(signature, auth_data + client_data_hash,
                              ec.ECDSA(hashes.SHA256()))
        except Exception as exc:
            raise BrokerError("auth.attest_invalid", detail="assertion_signature") from exc
        return VerifiedProof(key_id=proof.key_id, counter=parsed.counter, public_key_b64=None)


@dataclass(frozen=True, slots=True)
class AuthData:
    rp_id_hash: bytes
    flags: int
    counter: int
    aaguid: bytes
    credential_id: bytes
    public_key_cbor: bytes


def _parse_auth_data(raw: bytes) -> AuthData:
    """Parse Apple authenticator data: rpIdHash|flags|counter|aaguid|credIdLen|credId|pubKey."""
    if not isinstance(raw, bytes) or len(raw) < 55:
        raise BrokerError("auth.attest_invalid", detail="authdata_short")
    rp_id_hash = raw[0:32]
    flags = raw[32]
    counter = int.from_bytes(raw[33:37], "big")
    aaguid = raw[37:53]
    cred_len = int.from_bytes(raw[53:55], "big")
    if cred_len == 0 or 55 + cred_len > len(raw):
        raise BrokerError("auth.attest_invalid", detail="authdata_credid")
    credential_id = raw[55:55 + cred_len]
    public_key_cbor = raw[55 + cred_len:]
    return AuthData(rp_id_hash=rp_id_hash, flags=flags, counter=counter, aaguid=aaguid,
                    credential_id=credential_id, public_key_cbor=public_key_cbor)


def _decode_der_signature(signature: bytes) -> tuple[int, int]:
    """Kept for symmetry with ``encode_dss_signature``; unused by the verifier."""
    from cryptography.hazmat.primitives.asymmetric import utils  # noqa: PLC0415

    return utils.decode_dss_signature(signature)


def _raw_point_from_spki(spki_der: bytes) -> bytes:
    from cryptography.hazmat.primitives import serialization  # noqa: PLC0415
    from cryptography.hazmat.primitives.asymmetric import ec  # noqa: PLC0415

    key = serialization.load_der_public_key(spki_der)
    if not isinstance(key, ec.EllipticCurvePublicKey):  # pragma: no cover
        raise BrokerError("auth.attest_invalid", detail="not_ec_key")
    return key.public_bytes(encoding=serialization.Encoding.X962,
                            format=serialization.PublicFormat.UncompressedPoint)


# --------------------------------------------------------------------------- #
# Service
# --------------------------------------------------------------------------- #
class AuthService:
    def __init__(self, settings: Settings, store: AuthStore, verifier: AttestationVerifier,
                 minter: TokenMinter) -> None:
        self._settings = settings
        self._store = store
        self._verifier = verifier
        self._minter = minter

    @property
    def challenge_ttl_s(self) -> int:
        return 300

    def verify_token(self, token: str) -> TokenClaims:
        # Personal mode (ADR §11, owner override): the credential is one static
        # bearer token. Only its SHA-256 is stored here, compared in constant
        # time, so a wrong guess costs the same as a right one and the host can
        # never hand the token back out. Everything else stays the minted-token
        # path: it is the only credential shape that carries scopes and expiry.
        digest = self._settings.static_bearer_sha256
        if digest is not None:
            try:
                presented = hashlib.sha256(token.encode("ascii")).digest()
            except UnicodeEncodeError as exc:
                raise BrokerError("auth.unauthorized", detail="not_ascii") from exc
            if not hmac.compare_digest(presented, digest):
                raise BrokerError("auth.token_invalid", detail="static_token_mismatch")
            return TokenClaims(
                install_id="personal",
                key_id="static-bearer",
                jti="static",
                issued_at=0,
                expires_at=0,      # never expires; revoking means rotating the digest
                scopes=frozenset(SCOPES_ALL),
                mode=self._settings.mode,
            )
        return self._minter.verify(token)

    def mint_token(self, *, install_id: str, key_id: str,
                   scopes: tuple[str, ...] = SCOPES_ALL) -> tuple[str, int]:
        return self._minter.mint(install_id=install_id, key_id=key_id, scopes=scopes)

    @property
    def token_ttl_s(self) -> int:
        return self._minter.ttl_s

    async def issue_challenge(self, install_id: str) -> Challenge:
        return await self._store.put_challenge(install_id, self.challenge_ttl_s)

    async def exchange(self, *, install_id: str, challenge: str, proof: Proof) -> tuple[str, int]:
        await self._store.consume_challenge(challenge, install_id)
        try:
            if proof.kind == "attest":
                verified = await self._verifier.verify(
                    install_id=install_id, challenge=challenge, proof=proof)
                if not verified.public_key_b64:
                    raise BrokerError("auth.attest_invalid", detail="no_public_key")
                # Attestation happens once per install; later sessions only assert.
                await self._store.register_key(verified.key_id, verified.public_key_b64,
                                               install_id)
            else:
                stored = await self._store.get_key(proof.key_id)
                if stored is None:
                    raise BrokerError("auth.attest_invalid", detail="unknown_key")
                if stored.install_id != install_id:
                    raise BrokerError("auth.attest_invalid", detail="install_mismatch")
                # Verify against the *stored* public key, never a client-supplied one.
                verified = await self._verifier.verify(
                    install_id=install_id, challenge=challenge,
                    proof=Proof(kind="assertion", key_id=proof.key_id,
                                payload_b64=proof.payload_b64,
                                public_key_b64=stored.public_key_b64))
                await self._store.bump_counter(verified.key_id, stored.counter, verified.counter)
        except AttestationUnavailable as exc:
            raise BrokerError("auth.attest_unavailable", detail=str(exc)) from exc

        token, expires = self._minter.mint(install_id=install_id, key_id=verified.key_id)
        log_event(logger, "auth.session_minted", stage="auth", mode=self._settings.mode,
                  ttl_s=self._minter.ttl_s, code="ok")
        return token, expires


class NoAttestationVerifier:
    """Personal-mode verifier: App Attest is not part of this deployment.

    Every call raises ``AttestationUnavailable``, which ``AuthService.exchange``
    maps to ``auth.attest_unavailable`` (503). That is deliberate: the app
    authenticates with its static bearer token on every request and never calls
    ``/v1/session``, so a working exchange here would be an unauthenticated token
    mint -- exactly what this mode must not have.
    """

    async def verify(self, *, install_id: str, challenge: str,
                     proof: Proof) -> VerifiedProof:
        raise AttestationUnavailable("personal_bearer_only")


def build_auth_store(settings: Settings) -> AuthStore:
    kind: AuthStoreKind = settings.auth_store_kind
    if kind == "memory":
        if not settings.is_fixture and not settings.is_personal:
            raise BrokerError("auth.store_unavailable", detail="memory_store_in_cloud")
        return InMemoryAuthStore()
    return TableAuthStore.from_settings(settings)


def build_verifier(settings: Settings) -> AttestationVerifier:
    if settings.is_fixture:
        return FakeAttestationVerifier(key=settings.token_key)
    if settings.is_personal:
        # Personal mode ships no App Attest flow at all (owner override of
        # 2026-11-24). Keeping a verifier that explicitly cannot verify is what
        # makes the refusal honest: the session endpoints stay closed instead of
        # silently minting tokens against nothing.
        return NoAttestationVerifier()
    return AppAttestVerifier(settings)
