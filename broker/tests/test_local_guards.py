"""Transport guards that must hold *before* any inference happens.

Every one of these is a way a single-owner broker on a small host gets hurt:

* credentials are checked on the upgrade, so an unauthenticated peer never reaches
  a model load, a decode or a translation (proved with spies, not with status codes);
* a request body is bounded *before* it is buffered -- the body is parsed before the
  bearer is verified, so an unbounded body is an unauthenticated memory amplifier;
* exactly one inference at a time (two int8 decodes at 2 threads starve the host) and
  the refusal is the retryable, client-decodable ``limit.concurrency``;
* a cancelled turn emits nothing, and a following turn never inherits its text.
"""

from __future__ import annotations

import hashlib
import json
import time
import uuid
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient
from starlette.testclient import WebSocketDenialResponse

from app.config import Budgets, Limits, Settings
from app.main import MAX_REQUEST_BODY_BYTES, _rejects_body, create_app
from app.providers.registry import NoTTS, Providers

TOKEN = "guard-bearer-token-0000000000000001"
DIGEST = hashlib.sha256(TOKEN.encode("ascii")).hexdigest()
HEADERS = {"authorization": f"Bearer {TOKEN}"}


# --------------------------------------------------------------------------- #
# Spies: they count what should never be reached
# --------------------------------------------------------------------------- #
class Segment:
    def __init__(self, text: str) -> None:
        self.text = text


class SpyWhisper:
    calls = 0

    def __init__(self, text: str = "Jó napot kívánok!") -> None:
        self.text = text

    def transcribe(self, audio: Any, **_kwargs: Any):
        type(self).calls += 1
        return [Segment(self.text)], None


class SpyASR:
    """Counts ``open`` calls; enough to prove auth short-circuits before inference."""

    name = "spy:asr"
    opens = 0

    def __init__(self) -> None:
        self.detail = "ready"
        self.ready = True

    async def open(self, *, source_locale, on_partial, on_segment):
        type(self).opens += 1
        raise RuntimeError("inference must not be reached")


class SpyMT:
    name = "spy:mt"
    calls = 0

    async def translate(self, *, text, source_locale, target_locale, deadline_s):
        type(self).calls += 1
        raise RuntimeError("translation must not be reached")


def app_with_spies(tmp_path: Path, *, limits: Limits | None = None,
                   raise_server_exceptions: bool = False) -> TestClient:
    settings = Settings(
        mode="personal", auth_store_kind="memory", token_key=b"g" * 32,
        static_bearer_sha256=bytes.fromhex(DIGEST),
        budgets=Budgets(asr_final_deadline_s=3.0),
        limits=limits or Limits(max_concurrent_turns=1),
        local_asr_dir=tmp_path, local_mt_dir=tmp_path,
    )
    providers = Providers(asr=SpyASR(), mt=SpyMT(), tts=NoTTS(), mode="local")
    return TestClient(create_app(settings, providers=providers),
                      raise_server_exceptions=raise_server_exceptions)


def reset_spies() -> None:
    SpyASR.opens = 0
    SpyMT.calls = 0
    SpyWhisper.calls = 0


@pytest.fixture(autouse=True)
def _clean_spies():
    reset_spies()
    yield
    reset_spies()


# --------------------------------------------------------------------------- #
# Authentication strictly precedes inference
# --------------------------------------------------------------------------- #
def test_websocket_without_a_token_is_denied_before_inference(tmp_path: Path):
    with app_with_spies(tmp_path) as client:
        with pytest.raises(WebSocketDenialResponse) as denial:
            with client.websocket_connect("/v1/conversation"):
                pass
    assert denial.value.status_code == 401
    assert json.loads(denial.value.content)["code"] == "auth.unauthorized"
    assert SpyASR.opens == 0


def test_websocket_with_a_wrong_token_is_denied_before_inference(tmp_path: Path):
    with app_with_spies(tmp_path) as client:
        with pytest.raises(WebSocketDenialResponse) as denial:
            with client.websocket_connect("/v1/conversation",
                                          headers={"authorization": "Bearer not-the-token"}):
                pass
    assert denial.value.status_code == 401
    # A *different* code than the missing credential: both are 401, and the stage
    # is what proves authentication ran rather than a blanket refusal.
    assert json.loads(denial.value.content)["code"] == "auth.token_invalid"
    assert SpyASR.opens == 0


def test_a_revoked_token_is_refused_before_inference(tmp_path: Path):
    """Revocation = the host's digest rotated. The old token must not open a turn."""
    settings = Settings(
        mode="personal", auth_store_kind="memory", token_key=b"g" * 32,
        static_bearer_sha256=hashlib.sha256(b"the-new-token").digest(),
        budgets=Budgets(asr_final_deadline_s=3.0),
        limits=Limits(max_concurrent_turns=1),
        local_asr_dir=tmp_path, local_mt_dir=tmp_path,
    )
    providers = Providers(asr=SpyASR(), mt=SpyMT(), tts=NoTTS(), mode="local")
    with TestClient(create_app(settings, providers=providers),
                    raise_server_exceptions=False) as client:
        with pytest.raises(WebSocketDenialResponse) as denial:
            with client.websocket_connect("/v1/conversation", headers=HEADERS):
                pass
    assert json.loads(denial.value.content)["code"] == "auth.token_invalid"
    assert SpyASR.opens == 0


def test_translate_without_a_token_never_reaches_the_mt(tmp_path: Path):
    with app_with_spies(tmp_path) as client:
        response = client.post("/v1/translate",
                               json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                     "text": "Szia"})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.unauthorized"
    assert SpyMT.calls == 0


def test_translate_with_a_wrong_token_never_reaches_the_mt(tmp_path: Path):
    with app_with_spies(tmp_path) as client:
        response = client.post("/v1/translate",
                               headers={"authorization": "Bearer nope"},
                               json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                     "text": "Szia"})
    assert response.status_code == 401
    assert response.json()["code"] == "auth.token_invalid"
    assert SpyMT.calls == 0


# --------------------------------------------------------------------------- #
# Request body is bounded before it is buffered
# --------------------------------------------------------------------------- #
def test_oversized_body_is_rejected_with_the_stable_code(tmp_path: Path):
    with app_with_spies(tmp_path) as client:
        response = client.post("/v1/translate", headers=HEADERS,
                               content=b"x" * (MAX_REQUEST_BODY_BYTES + 1),
                               )
    assert response.status_code == 422
    assert response.json()["code"] == "request.invalid"
    assert SpyMT.calls == 0


def test_a_body_within_the_cap_reaches_the_handler(tmp_path: Path):
    with app_with_spies(tmp_path) as client:
        response = client.post("/v1/translate", headers=HEADERS,
                               json={"sourceLocale": "hu-HU", "targetLocale": "de-DE",
                                     "text": "Szia"})
    # The spy raises: reaching it is the proof that the guard let the body through.
    assert response.status_code == 500
    assert SpyMT.calls == 1


@pytest.mark.parametrize("method,length,rejected", [
    ("GET", None, False),
    ("POST", "1024", False),
    ("POST", str(MAX_REQUEST_BODY_BYTES), False),
    ("POST", str(MAX_REQUEST_BODY_BYTES + 1), True),
    ("POST", None, True),          # chunked: unbounded, refused before buffering
    ("POST", "abc", True),
    ("POST", "-5", True),
])
def test_body_length_gate(method: str, length: str | None, rejected: bool):
    assert _rejects_body(method, length) is rejected


# --------------------------------------------------------------------------- #
# One inference at a time, refused with a retryable 429
# --------------------------------------------------------------------------- #
def test_a_second_concurrent_turn_is_refused_with_the_retryable_429(tmp_path: Path):
    settings = Settings(
        mode="personal", auth_store_kind="memory", token_key=b"g" * 32,
        static_bearer_sha256=bytes.fromhex(DIGEST),
        budgets=Budgets(asr_final_deadline_s=3.0),
        limits=Limits(max_concurrent_turns=1),
        local_asr_dir=tmp_path, local_mt_dir=tmp_path,
    )

    class OneSpy(SpyASR):
        """Holds the first turn open without blocking the event loop."""

        async def open(self, *, source_locale, on_partial, on_segment):
            type(self).opens += 1
            return _Idle()

    class _Idle:
        async def push(self, audio: bytes) -> None:
            return None

        async def end(self, timeout_s: float) -> None:
            return None

        async def cancel(self) -> None:
            return None

    providers = Providers(asr=OneSpy(), mt=SpyMT(), tts=NoTTS(), mode="local")
    with TestClient(create_app(settings, providers=providers)) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as first:
            first.send_json({"v": 1, "type": "start", "turnId": str(uuid.uuid4()), "seq": 1,
                             "direction": "hu-de", "sampleRate": 16000,
                             "format": "pcm_s16le", "channels": 1})
            assert json.loads(first.receive()["text"])["type"] == "ready"
            with client.websocket_connect("/v1/conversation", headers=HEADERS) as second:
                second.send_json({"v": 1, "type": "start", "turnId": str(uuid.uuid4()),
                                  "seq": 1, "direction": "de-hu", "sampleRate": 16000,
                                  "format": "pcm_s16le", "channels": 1})
                error = json.loads(second.receive()["text"])
    assert error["type"] == "error"
    assert error["code"] == "limit.concurrency"
    assert error["retryable"] is True
    assert OneSpy.opens == 1, "the refused turn must not open a second recogniser"


def test_the_turn_slot_is_released_for_the_next_turn(tmp_path: Path):
    """Sequential turns on one connection must not exhaust the single slot."""
    settings = Settings(
        mode="personal", auth_store_kind="memory", token_key=b"g" * 32,
        static_bearer_sha256=bytes.fromhex(DIGEST),
        budgets=Budgets(asr_final_deadline_s=3.0),
        limits=Limits(max_concurrent_turns=1),
        local_asr_dir=tmp_path, local_mt_dir=tmp_path,
    )
    providers = Providers(asr=EchoASR({"hu-HU": "első", "de-DE": "zweite"}),
                          mt=EchoMT(), tts=NoTTS(), mode="local")
    with TestClient(create_app(settings, providers=providers)) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
            for index in range(2):
                turn = str(uuid.uuid4())
                ws.send_json({"v": 1, "type": "start", "turnId": turn, "seq": index * 3 + 1,
                              "direction": "hu-de", "sampleRate": 16000,
                              "format": "pcm_s16le", "channels": 1})
                assert json.loads(ws.receive()["text"])["type"] == "ready"
                ws.send_json({"v": 1, "type": "cancel", "turnId": turn,
                              "seq": index * 3 + 2, "reason": "user"})
                cancelled = json.loads(ws.receive()["text"])
                assert cancelled["code"] == "turn.cancelled"


# --------------------------------------------------------------------------- #
# Cancel: nothing is emitted, and the next turn inherits no text
# --------------------------------------------------------------------------- #
class EchoASR:
    """Recognises whatever the fixture mapping says, one segment at ``end``."""

    name = "local:faster-whisper/test-int8"

    def __init__(self, mapping: dict[str, str]) -> None:
        self.mapping = mapping
        self.detail = "ready"
        self.ready = True
        self.seen: list[str] = []

    async def open(self, *, source_locale, on_partial, on_segment):
        mapping = self.mapping
        seen = self.seen

        class Session:
            cancelled = False

            async def push(self, audio: bytes) -> None:
                return None

            async def end(self, timeout_s: float) -> None:
                if Session.cancelled:
                    return None
                text = mapping[source_locale]
                seen.append(text)
                on_segment(text)
                return None

            async def cancel(self) -> None:
                Session.cancelled = True

        return Session()


class EchoMT:
    name = "local:opus-mt/hu-de+de-hu-int8"

    def __init__(self) -> None:
        self.detail = "ready"
        self.ready = True

    async def translate(self, *, text, source_locale, target_locale, deadline_s):
        from app.providers.base import MTResult

        return MTResult(text=f"[{target_locale}] {text}", engine="local:opus-mt-test",
                        latency_ms=1, attempts=1)


def test_a_cancel_after_the_final_is_answered_not_obeyed(tmp_path: Path):
    """Characterisation test for documented behaviour (LOCAL-STACK-EVIDENCE §10.7).

    The turn's receive loop is busy inside ``end()`` while the decode runs, so a
    cancel sent during finalization is handled *after* the final: the client gets
    ``asr.final`` + ``mt.final`` and then ``turn.already_finished`` for its late
    control frame. Nothing is emitted twice and no stale text appears.
    """
    settings = Settings(
        mode="personal", auth_store_kind="memory", token_key=b"g" * 32,
        static_bearer_sha256=bytes.fromhex(DIGEST),
        budgets=Budgets(asr_final_deadline_s=3.0),
        limits=Limits(max_concurrent_turns=1),
        local_asr_dir=tmp_path, local_mt_dir=tmp_path,
    )
    providers = Providers(asr=EchoASR({"hu-HU": "egy", "de-DE": "eins"}),
                          mt=EchoMT(), tts=NoTTS(), mode="local")
    with TestClient(create_app(settings, providers=providers)) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
            turn = str(uuid.uuid4())
            ws.send_json({"v": 1, "type": "start", "turnId": turn, "seq": 1,
                          "direction": "hu-de", "sampleRate": 16000,
                          "format": "pcm_s16le", "channels": 1})
            assert json.loads(ws.receive()["text"])["type"] == "ready"
            ws.send_bytes(b"\x00\x40" * 320)
            ws.send_json({"v": 1, "type": "end", "turnId": turn, "seq": 2, "reason": "stop"})
            assert json.loads(ws.receive()["text"])["type"] == "asr.final"
            assert json.loads(ws.receive()["text"])["type"] == "mt.final"
            ws.send_json({"v": 1, "type": "cancel", "turnId": turn, "seq": 3,
                          "reason": "user"})
            late = json.loads(ws.receive()["text"])
    assert late["type"] == "error"
    assert late["code"] == "turn.already_finished"


def test_a_cancelled_turn_emits_no_final_and_leaks_no_text(tmp_path: Path):
    settings = Settings(
        mode="personal", auth_store_kind="memory", token_key=b"g" * 32,
        static_bearer_sha256=bytes.fromhex(DIGEST),
        budgets=Budgets(asr_final_deadline_s=3.0),
        limits=Limits(max_concurrent_turns=1),
        local_asr_dir=tmp_path, local_mt_dir=tmp_path,
    )
    providers = Providers(asr=EchoASR({"hu-HU": "első mondat", "de-DE": "zweiter Satz"}),
                          mt=EchoMT(), tts=NoTTS(), mode="local")
    with TestClient(create_app(settings, providers=providers)) as client:
        with client.websocket_connect("/v1/conversation", headers=HEADERS) as ws:
            cancelled_turn = str(uuid.uuid4())
            ws.send_json({"v": 1, "type": "start", "turnId": cancelled_turn, "seq": 1,
                          "direction": "hu-de", "sampleRate": 16000,
                          "format": "pcm_s16le", "channels": 1})
            assert json.loads(ws.receive()["text"])["type"] == "ready"
            ws.send_bytes(b"\x00\x40" * 320)
            ws.send_json({"v": 1, "type": "cancel", "turnId": cancelled_turn, "seq": 2,
                          "reason": "user"})
            events = [json.loads(ws.receive()["text"])]
            # Nothing else may arrive for the cancelled turn.
            assert events[0]["type"] == "error"
            assert events[0]["code"] == "turn.cancelled"
            assert events[0]["turnId"] == cancelled_turn

            turn = str(uuid.uuid4())
            ws.send_json({"v": 1, "type": "start", "turnId": turn, "seq": 3,
                          "direction": "de-hu", "sampleRate": 16000,
                          "format": "pcm_s16le", "channels": 1})
            assert json.loads(ws.receive()["text"])["type"] == "ready"
            ws.send_bytes(b"\x00\x40" * 320)
            ws.send_json({"v": 1, "type": "end", "turnId": turn, "seq": 4, "reason": "stop"})
            asr_final = json.loads(ws.receive()["text"])
            mt_final = json.loads(ws.receive()["text"])

    assert asr_final["turnId"] == turn and asr_final["text"] == "zweiter Satz"
    assert mt_final["turnId"] == turn
    assert "első mondat" not in json.dumps(mt_final)
    assert mt_final["targetLocale"] == "hu-HU"
