"""Test-side fixture client: App Attest proof builder + WSS driver.

This module lives with the fixtures on purpose: the fixture attestation proof is
*client* material, not broker code. It signs with the documented, non-secret
fixture key so that challenge binding, single use and counter monotonicity are
genuinely exercised while no production key or Apple material is involved.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from starlette.testclient import TestClient

FIXTURE_KEY = b"fixture-only-token-key-not-a-secret-32b"


def b64e(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def b64d(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def public_key_for(install_id: str) -> str:
    """Deterministic pseudo public key: b64 of install-derived bytes."""
    return b64e(hashlib.sha256(f"pub:{install_id}".encode()).digest() * 2)


def key_id_for(public_key_b64: str) -> str:
    return hashlib.sha256(b64d(public_key_b64)).hexdigest()


def make_proof(*, kind: str, install_id: str, challenge: str, public_key_b64: str,
               counter: int) -> dict[str, Any]:
    message = f"{challenge}|{install_id}|{public_key_b64}|{counter}".encode()
    signature = hmac.new(FIXTURE_KEY, message, hashlib.sha256).hexdigest()
    payload = b64e(json.dumps({"signature": signature, "counter": counter}).encode())
    return {
        "kind": kind,
        "keyId": key_id_for(public_key_b64),
        "payloadB64": payload,
        "publicKeyB64": public_key_b64,
    }


@dataclass
class Broker:
    client: TestClient
    install_id: str = "install-fixture-0001"
    public_key: str = ""
    counter: int = 0
    tokens: list[str] = field(default_factory=list)

    def __post_init__(self) -> None:
        if not self.public_key:
            self.public_key = public_key_for(self.install_id)

    # -- REST helpers ------------------------------------------------------
    def challenge(self) -> str:
        response = self.client.post("/v1/session/challenge", json={
            "installId": self.install_id,
            "appVersion": "1.0.0",
            "bundleId": "com.example.speechfixture",
            "platform": "ios",
        })
        assert response.status_code == 200, response.text
        return response.json()["challenge"]

    def attest(self) -> str:
        """Register the key once per install (``kind="attest"``)."""
        challenge = self.challenge()
        proof = make_proof(kind="attest", install_id=self.install_id, challenge=challenge,
                           public_key_b64=self.public_key, counter=0)
        response = self.client.post("/v1/session", json={
            "installId": self.install_id, "challenge": challenge, "proof": proof})
        assert response.status_code == 200, response.text
        self.counter = 0
        token = response.json()["token"]
        self.tokens.append(token)
        return token

    def assert_session(self, *, counter: int | None = None, challenge: str | None = None) -> str:
        """Mint a token with a fresh assertion over a fresh challenge."""
        self.counter = self.counter + 1 if counter is None else counter
        challenge_value = challenge or self.challenge()
        proof = make_proof(kind="assertion", install_id=self.install_id,
                           challenge=challenge_value, public_key_b64=self.public_key,
                           counter=self.counter)
        response = self.client.post("/v1/session", json={
            "installId": self.install_id, "challenge": challenge_value, "proof": proof})
        assert response.status_code == 200, response.text
        token = response.json()["token"]
        self.tokens.append(token)
        return token

    def headers(self, token: str | None = None) -> dict[str, str]:
        return {"authorization": f"Bearer {token or self.tokens[-1]}"}

    @property
    def token(self) -> str:
        return self.tokens[-1]

    def translate(self, text: str, *, source: str = "hu-HU", target: str = "de-DE",
                  token: str | None = None):
        return self.client.post("/v1/translate",
                                headers=self.headers(token),
                                json={"sourceLocale": source, "targetLocale": target,
                                      "text": text})

    def synthesize(self, text: str, *, locale: str = "de-DE", token: str | None = None):
        return self.client.post("/v1/synthesize", headers=self.headers(token),
                                json={"locale": locale, "text": text})


@dataclass
class Wire:
    """Collected server events with the ordering helpers the tests need."""

    events: list[dict[str, Any]] = field(default_factory=list)

    def add(self, event: dict[str, Any]) -> None:
        self.events.append(event)

    @property
    def types(self) -> list[str]:
        return [event["type"] for event in self.events]

    def of_type(self, kind: str) -> list[dict[str, Any]]:
        return [event for event in self.events if event["type"] == kind]

    def errors(self) -> list[str]:
        return [event["code"] for event in self.of_type("error")]

    def last(self) -> dict[str, Any]:
        return self.events[-1]

    def seqs(self) -> list[int]:
        return [event["seq"] for event in self.events]


class Socket:
    """Thin driver over ``TestClient.websocket_connect`` for one turn at a time."""

    def __init__(self, client: TestClient, token: str) -> None:
        self._ctx = client.websocket_connect("/v1/conversation",
                                             headers={"authorization": f"Bearer {token}"})
        self.ws = self._ctx.__enter__()
        self.wire = Wire()
        self._terminal_types = {"mt.final", "error"}

    # -- sending -----------------------------------------------------------
    def start(self, turn_id: str, direction: str = "hu-de", seq: int = 1) -> None:
        self.ws.send_json({"v": 1, "type": "start", "turnId": turn_id, "seq": seq,
                           "direction": direction, "sampleRate": 16000,
                           "format": "pcm_s16le", "channels": 1})

    def frames(self, pcm_frames: list[bytes]) -> None:
        for frame in pcm_frames:
            self.ws.send_bytes(frame)

    def end(self, turn_id: str, seq: int = 2, reason: str = "stop") -> None:
        self.ws.send_json({"v": 1, "type": "end", "turnId": turn_id, "seq": seq,
                           "reason": reason})

    def cancel(self, turn_id: str, seq: int = 2, reason: str = "user") -> None:
        self.ws.send_json({"v": 1, "type": "cancel", "turnId": turn_id, "seq": seq,
                           "reason": reason})

    def send_raw_text(self, raw: str) -> None:
        self.ws.send_text(raw)

    # -- receiving ---------------------------------------------------------
    def receive(self) -> dict[str, Any]:
        message = self.ws.receive()
        if message.get("text") is not None:
            event = json.loads(message["text"])
            self.wire.add(event)
            return event
        return {"type": "__binary__", "bytes": message.get("bytes")}

    def drain(self, *, max_events: int = 200) -> Wire:
        """Read until a terminal event for the last turn (or the stream closes)."""
        for _ in range(max_events):
            event = self.receive()
            if event["type"] in self._terminal_types:
                break
        return self.wire

    def expect_ready(self) -> dict[str, Any]:
        event = self.receive()
        assert event["type"] == "ready", event
        return event

    def close(self) -> None:
        try:
            self._ctx.__exit__(None, None, None)
        except Exception:  # pragma: no cover - already closed
            pass

    def __enter__(self) -> Socket:
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()


def turn_id() -> str:
    return str(uuid.uuid4())


def load_manifest(fixtures_dir: Path) -> dict[str, Any]:
    return json.loads((fixtures_dir / "manifest.json").read_text(encoding="utf-8"))
