"""App Attest verification with locally generated keys and a synthetic CA chain.

Scope and honesty: Apple-signed attestation material is not available in this
environment, so the **attestation registration** path is exercised with a
locally generated three-level chain that carries the App Attest nonce extension
(OID 1.2.840.113635.100.8.2) and the real authenticator-data layout. That tests
our parsing, nonce binding, chain validation, AAGUID check and key-id derivation
-- *not* Apple's signature. The **assertion** path (what every session uses) is
verified end to end with a real ECDSA P-256 signature produced by ``cryptography``.

Without a provisioned Root CA the verifier refuses every attempt with
``auth.attest_unavailable`` (gate, never a bypass) -- covered in ``test_auth.py``.
"""

from __future__ import annotations

import base64
import hashlib
from datetime import datetime, timedelta, timezone

import cbor2
import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

from app.auth import (APP_ATTEST_NONCE_OID, AppAttestVerifier, AttestationUnavailable, Proof)
from app.config import AppAttestSettings, Settings
from app.errors import BrokerError

TEAM_ID = "TEAMID1234"
BUNDLE_ID = "com.example.speechfixture"
APP_ID = f"{TEAM_ID}.{BUNDLE_ID}"
CHALLENGE = "challenge-value-for-app-attest-test"


def _b64(raw: bytes) -> str:
    return base64.b64encode(raw).decode("ascii")


def _b64u(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _auth_data(*, rp_id: str, counter: int, aaguid: bytes) -> bytes:
    credential_id = b"credential-id-01"
    public_key_cbor = cbor2.dumps({1: 2, 3: -7, -1: 1, -2: b"\x11" * 32, -3: b"\x22" * 32})
    return (hashlib.sha256(rp_id.encode()).digest()
            + bytes([0x40])
            + counter.to_bytes(4, "big")
            + aaguid.ljust(16, b"\x00")
            + len(credential_id).to_bytes(2, "big")
            + credential_id
            + public_key_cbor)


def _make_key() -> ec.EllipticCurvePrivateKey:
    return ec.generate_private_key(ec.SECP256R1())


def _spki(key: ec.EllipticCurvePublicKey) -> bytes:
    return key.public_bytes(encoding=serialization.Encoding.DER,
                            format=serialization.PublicFormat.SubjectPublicKeyInfo)


def _nonce_extension_der(nonce: bytes) -> bytes:
    octets = b"\x04\x20" + nonce
    explicit = b"\xa1" + bytes([len(octets)]) + octets
    return b"\x30" + bytes([len(explicit)]) + explicit


def _certificate(*, subject: str, issuer: str, public_key, signing_key, is_ca: bool,
                 nonce: bytes | None = None) -> x509.Certificate:
    now = datetime.now(timezone.utc)
    builder = (x509.CertificateBuilder()
               .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, subject)]))
               .issuer_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, issuer)]))
               .public_key(public_key)
               .serial_number(x509.random_serial_number())
               .not_valid_before(now - timedelta(minutes=5))
               .not_valid_after(now + timedelta(hours=1))
               .add_extension(x509.BasicConstraints(ca=is_ca, path_length=None), critical=True))
    if nonce is not None:
        builder = builder.add_extension(
            x509.UnrecognizedExtension(x509.ObjectIdentifier(APP_ATTEST_NONCE_OID),
                                       _nonce_extension_der(nonce)),
            critical=False)
    return builder.sign(signing_key, hashes.SHA256())


@pytest.fixture()
def chain(tmp_path):
    root_key, intermediate_key, cred_key = _make_key(), _make_key(), _make_key()
    root = _certificate(subject="Test App Attest Root CA", issuer="Test App Attest Root CA",
                        public_key=root_key.public_key(), signing_key=root_key, is_ca=True)
    intermediate = _certificate(subject="Test App Attest CA 1", issuer="Test App Attest Root CA",
                                public_key=intermediate_key.public_key(),
                                signing_key=root_key, is_ca=True)
    root_path = tmp_path / "root.pem"
    root_path.write_bytes(root.public_bytes(serialization.Encoding.PEM))
    return {"root": root_path, "root_cert": root, "intermediate": intermediate,
            "intermediate_key": intermediate_key, "cred_key": cred_key,
            "intermediate_der": intermediate.public_bytes(serialization.Encoding.DER)}


def _verifier(chain, *, environment: str = "production") -> AppAttestVerifier:
    settings = Settings(
        mode="cloud",
        auth_store_kind="table",
        token_key=b"k" * 32,
        app_attest=AppAttestSettings(team_id=TEAM_ID, bundle_id=BUNDLE_ID,
                                     root_ca_path=chain["root"], environment=environment),
    )
    return AppAttestVerifier(settings)


def _run(coro):
    import asyncio

    return asyncio.run(coro)


# --------------------------------------------------------------------------- #
# Assertions (every session)
# --------------------------------------------------------------------------- #
def _assertion_proof(key: ec.EllipticCurvePrivateKey, *, challenge: str = CHALLENGE,
                     counter: int = 7, rp_id: str = APP_ID) -> Proof:
    auth_data = _auth_data(rp_id=rp_id, counter=counter, aaguid=b"appattest")
    client_data_hash = hashlib.sha256(challenge.encode()).digest()
    signature = key.sign(auth_data + client_data_hash, ec.ECDSA(hashes.SHA256()))
    payload = cbor2.dumps({"signature": signature, "authenticatorData": auth_data})
    key_id = hashlib.sha256(key.public_key().public_bytes(
        encoding=serialization.Encoding.X962,
        format=serialization.PublicFormat.UncompressedPoint)).hexdigest()
    return Proof(kind="assertion", key_id=key_id, payload_b64=_b64u(payload),
                 public_key_b64=_b64(_spki(key.public_key())))


def test_valid_assertion_is_accepted(chain):
    key = _make_key()
    verifier = _verifier(chain)
    proof = _assertion_proof(key)
    result = _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert result.counter == 7
    assert result.key_id == proof.key_id
    assert result.public_key_b64 is None       # assertions never re-register a key


def test_assertion_with_wrong_relying_party_is_rejected(chain):
    key = _make_key()
    verifier = _verifier(chain)
    proof = _assertion_proof(key, rp_id="OTHER-TEAM.com.example.other")
    with pytest.raises(BrokerError) as exc:
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert exc.value.code == "auth.attest_invalid"
    assert exc.value.detail == "assertion_rpid"


def test_assertion_signed_over_a_different_challenge_is_rejected(chain):
    key = _make_key()
    verifier = _verifier(chain)
    proof = _assertion_proof(key, challenge="a-different-server-challenge")
    with pytest.raises(BrokerError) as exc:
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert exc.value.code == "auth.attest_invalid"
    assert exc.value.detail == "assertion_signature"


def test_assertion_with_another_key_is_rejected(chain):
    signer, other = _make_key(), _make_key()
    verifier = _verifier(chain)
    proof = _assertion_proof(signer)
    # The server verifies against the *stored* key, so a swapped key must fail.
    swapped = Proof(kind="assertion", key_id=proof.key_id, payload_b64=proof.payload_b64,
                    public_key_b64=_b64(_spki(other.public_key())))
    with pytest.raises(BrokerError) as exc:
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=swapped))
    assert exc.value.detail == "assertion_signature"


def test_assertion_counter_is_reported_verbatim(chain):
    key = _make_key()
    verifier = _verifier(chain)
    proof = _assertion_proof(key, counter=42)
    result = _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert result.counter == 42          # monotonicity is enforced by the store


# --------------------------------------------------------------------------- #
# Attestation registration (synthetic chain)
# --------------------------------------------------------------------------- #
def _attestation_proof(chain, *, challenge: str = CHALLENGE,
                       environment_aaguid: str = "appattestdevelop") -> Proof:
    cred_key = chain["cred_key"]
    auth_data = _auth_data(rp_id=APP_ID, counter=0, aaguid=environment_aaguid.encode())
    nonce = hashlib.sha256(auth_data + hashlib.sha256(challenge.encode()).digest()).digest()
    cred_cert = _certificate(subject="Test App Attest Credential",
                             issuer="Test App Attest CA 1",
                             public_key=cred_key.public_key(),
                             signing_key=chain["intermediate_key"], is_ca=False, nonce=nonce)
    attestation = cbor2.dumps({
        "fmt": "apple-appattest",
        "attStmt": {"x5c": [cred_cert.public_bytes(serialization.Encoding.DER),
                            chain["intermediate_der"]],
                    "receipt": b"receipt"},
        "authData": auth_data,
    })
    key_id = hashlib.sha256(cred_key.public_key().public_bytes(
        encoding=serialization.Encoding.X962,
        format=serialization.PublicFormat.UncompressedPoint)).hexdigest()
    return Proof(kind="attest", key_id=key_id, payload_b64=_b64u(attestation),
                 public_key_b64=_b64(_spki(cred_key.public_key())))


def test_valid_attestation_registers_the_key(chain):
    verifier = _verifier(chain, environment="development")
    proof = _attestation_proof(chain)
    result = _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert result.key_id == proof.key_id
    assert result.counter == 0
    assert result.public_key_b64
    # the returned key is the credential public key, usable for later assertions
    der = base64.b64decode(result.public_key_b64)
    key = serialization.load_der_public_key(der)
    assert key.public_numbers() == chain["cred_key"].public_key().public_numbers()


def test_attestation_nonce_is_bound_to_the_challenge(chain):
    verifier = _verifier(chain, environment="development")
    proof = _attestation_proof(chain, challenge="an-old-challenge")
    with pytest.raises(BrokerError) as exc:
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert exc.value.code == "auth.attest_invalid"
    assert exc.value.detail == "attestation_nonce"


def test_attestation_with_wrong_aaguid_is_rejected(chain):
    verifier = _verifier(chain, environment="development")
    proof = _attestation_proof(chain, environment_aaguid="appattest")  # production marker
    with pytest.raises(BrokerError) as exc:
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
    assert exc.value.detail == "attestation_aaguid"


def test_attestation_with_broken_chain_is_rejected(chain):
    verifier = _verifier(chain, environment="development")
    proof = _attestation_proof(chain)
    # Re-sign nothing: replace the intermediate with an unrelated certificate.
    stranger_key = _make_key()
    stranger = _certificate(subject="Test App Attest CA 1", issuer="Someone Else",
                            public_key=stranger_key.public_key(), signing_key=stranger_key,
                            is_ca=True)
    raw = cbor2.loads(base64.urlsafe_b64decode(proof.payload_b64 + "=="))
    raw["attStmt"]["x5c"][1] = stranger.public_bytes(serialization.Encoding.DER)
    broken = Proof(kind="attest", key_id=proof.key_id, payload_b64=_b64u(cbor2.dumps(raw)),
                   public_key_b64=proof.public_key_b64)
    with pytest.raises(BrokerError) as exc:
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=broken))
    assert exc.value.code == "auth.attest_invalid"
    assert exc.value.detail in ("chain_issuer", "chain_key_type", "chain_signature")


def test_unprovisioned_verifier_gates_every_attempt():
    settings = Settings(mode="cloud", auth_store_kind="table", token_key=b"k" * 32,
                        app_attest=AppAttestSettings(team_id=TEAM_ID, bundle_id=BUNDLE_ID,
                                                     root_ca_path=None))
    verifier = AppAttestVerifier(settings)
    assert verifier.provisioned is False
    proof = Proof(kind="attest", key_id="k" * 64, payload_b64="AAAA", public_key_b64=None)
    with pytest.raises(AttestationUnavailable):
        _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))


def test_garbage_payloads_are_rejected_without_leaking(chain):
    verifier = _verifier(chain, environment="development")
    for payload in ("AAAA", _b64u(b"not cbor at all"), _b64u(cbor2.dumps({"fmt": "other"}))):
        proof = Proof(kind="attest", key_id="f" * 64, payload_b64=payload, public_key_b64="AAAA")
        with pytest.raises(BrokerError) as exc:
            _run(verifier.verify(install_id="install-a", challenge=CHALLENGE, proof=proof))
        assert exc.value.code == "auth.attest_invalid"
        assert "not cbor" not in str(exc.value)
