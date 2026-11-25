#!/usr/bin/env python3
"""Deterministic smoke harness for the speech-v1 broker (fixture mode).

What this proves
----------------
The *broker contract*: turn state machine, one-final invariant, deadline
handling, error mapping, fencing, caps, auth gating and log hygiene — in both
directions, plus the typed (no-audio) path, fallback synthesis and the failure
simulators.

What this does NOT prove
------------------------
Nothing about Azure: no Speech/Translator resource, no App Attest provisioning and
no iPhone are involved. A green run here is never provider or device evidence, and
the emitted artifact says so explicitly (``cloud.exercised = false`` and a list of
the provisioning gates).

Replay
------
    python3 services/speech-broker/scripts/smoke.py \\
        --fixtures tests/fixtures \\
        --out docs/evidence/smoke-evidence.json

Exit code 0 only when every scenario passes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import logging
import platform
import sys
import time
import traceback
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

BUNDLE = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(BUNDLE))
sys.path.insert(0, str(BUNDLE / "services" / "speech-broker"))
sys.path.insert(0, str(BUNDLE / "tests" / "fixtures"))

from fastapi.testclient import TestClient  # noqa: E402
from jsonschema import Draft202012Validator  # noqa: E402
from starlette.testclient import WebSocketDenialResponse  # noqa: E402

from app.config import Limits, fixture_settings  # noqa: E402
from app.errors import REGISTRY  # noqa: E402
from app.main import create_app  # noqa: E402
from app.providers.fakes import FixtureLibrary  # noqa: E402
from client import Broker, Socket, turn_id  # noqa: E402

CONTRACTS = BUNDLE / "contracts"
PAYLOAD_MARKERS = (
    "Jó napot kívánok",
    "Guten Tag, wie geht es Ihnen",
    "Guten Morgen, ich brauche einen Termin",
    "Szeretnék egy asztalt foglalni holnapra",
    "Ich möchte einen Tisch für morgen reservieren",
    "Hiba: időtúllépés",
    "Bitte wiederholen Sie das",
    "késői részeredmény",
    "köszönöm szépen",
)


# --------------------------------------------------------------------------- #
# Evidence plumbing
# --------------------------------------------------------------------------- #
@dataclass
class Scenario:
    name: str
    title: str
    assertions: int = 0
    passed: bool = True
    error: str | None = None
    evidence: dict[str, Any] = field(default_factory=dict)
    duration_ms: int = 0

    def check(self, condition: bool, message: str) -> None:
        self.assertions += 1
        if not condition:
            raise AssertionError(message)

    def as_dict(self) -> dict[str, Any]:
        return {
            "scenario": self.name,
            "title": self.title,
            "result": "pass" if self.passed else "fail",
            "assertions": self.assertions,
            "durationMs": self.duration_ms,
            "evidence": self.evidence,
            **({"error": self.error} if self.error else {}),
        }


class LogCapture(logging.Handler):
    def __init__(self) -> None:
        super().__init__(level=logging.DEBUG)
        self.records: list[logging.LogRecord] = []

    def emit(self, record: logging.LogRecord) -> None:
        self.records.append(record)

    @property
    def text(self) -> str:
        return "\n".join(record.getMessage() for record in self.records)


class Harness:
    def __init__(self, fixtures: Path) -> None:
        self.settings = fixture_settings(fixtures)
        self.app = create_app(self.settings)
        self.client = TestClient(self.app)
        self.client.__enter__()
        self.broker = Broker(client=self.client)
        self.broker.attest()
        self.manifest = json.loads((fixtures / "manifest.json").read_text(encoding="utf-8"))
        self.library = FixtureLibrary(fixtures)
        self.logs = LogCapture()
        logging.getLogger().addHandler(self.logs)
        self.scenarios: list[Scenario] = []
        self.wire_events: list[dict[str, Any]] = []
        self.sockets: list[Socket] = []

    # -- helpers -----------------------------------------------------------
    def socket(self, token: str | None = None) -> Socket:
        # One live socket at a time: the broker caps connections per install at 2
        # and every scenario is sequential, so close the previous one first.
        for previous in self.sockets:
            previous.close()
        sock = Socket(self.client, token or self.broker.token)
        self.sockets.append(sock)
        return sock

    def run(self, name: str, title: str, body: Callable[[Scenario], None]) -> None:
        scenario = Scenario(name=name, title=title)
        started = time.perf_counter()
        try:
            body(scenario)
        except Exception as exc:  # noqa: BLE001 - a failing scenario must be recorded
            scenario.passed = False
            scenario.error = f"{type(exc).__name__}: {exc}"
            if "PYDEBUG" in __import__("os").environ:
                traceback.print_exc()
        scenario.duration_ms = int((time.perf_counter() - started) * 1000)
        self.scenarios.append(scenario)
        status = "pass" if scenario.passed else "FAIL"
        print(f"[{status}] {name} ({scenario.assertions} assertions, "
              f"{scenario.duration_ms} ms)"
              + (f" — {scenario.error}" if scenario.error else ""))

    def observed_events(self) -> list[dict[str, Any]]:
        events: list[dict[str, Any]] = []
        for sock in self.sockets:
            events.extend(event for event in sock.wire.events
                          if isinstance(event, dict) and "type" in event)
        return events

    def close(self) -> None:
        for sock in self.sockets:
            sock.close()
        logging.getLogger().removeHandler(self.logs)
        self.client.__exit__(None, None, None)


# --------------------------------------------------------------------------- #
# Scenarios
# --------------------------------------------------------------------------- #
def register_scenarios(h: Harness) -> None:
    lib = h.library
    broker = h.broker

    def happy(direction: str, fixture_id: str, expected_final: str,
              expected_translation: str) -> Callable[[Scenario], None]:
        def body(s: Scenario) -> None:
            sock = h.socket()
            tid = turn_id()
            sock.start(tid, direction)
            ready = sock.expect_ready()
            s.check(ready["turnId"] == tid, "ready must be fenced to the turn")
            s.check(ready["providerMode"] == "fixture",
                    "fixture mode must be visible on the wire")
            sock.frames(lib.frames(fixture_id))
            sock.end(tid)
            wire = sock.drain()
            types = wire.types
            s.check(types.count("asr.partial") >= 1, f"expected partials, got {types}")
            s.check(types.count("asr.final") == 1, f"exactly one asr.final, got {types}")
            s.check(types.count("mt.final") == 1, f"exactly one mt.final, got {types}")
            s.check(wire.of_type("asr.final")[0]["text"] == expected_final,
                    "source final mismatch")
            s.check(wire.of_type("mt.final")[0]["text"] == expected_translation,
                    "translation mismatch")
            s.check(wire.of_type("mt.final")[0]["engine"] == "fixture",
                    "fixture run must not claim a cloud engine")
            s.check(wire.seqs() == list(range(1, len(types) + 1)),
                    "server seq must be 1..n")
            s.check(all(event.get("turnId") == tid for event in wire.events),
                    "every event must carry the turn id")
            s.evidence = {
                "direction": direction,
                "partials": types.count("asr.partial"),
                "asrFinalCount": types.count("asr.final"),
                "mtFinalCount": types.count("mt.final"),
                "serverSeq": wire.seqs(),
                "pcmBytes": len(lib.frames(fixture_id)) * 640,
            }
        return body

    h.run("hu_de_happy_path", "HU→DE: partials, one source final, one translation",
          happy("hu-de", "hu_01_greeting", "Jó napot kívánok, hogy van?",
                "Guten Tag, wie geht es Ihnen?"))
    h.run("de_hu_happy_path", "DE→HU: partials, one source final, one translation",
          happy("de-hu", "de_01_greeting", "Guten Morgen, ich brauche einen Termin.",
                "Jó reggelt, időpontra van szükségem."))

    def typed(direction: str, text: str, target: str) -> Callable[[Scenario], None]:
        def body(s: Scenario) -> None:
            source, to = ("hu-HU", "de-DE") if direction == "hu-de" else ("de-DE", "hu-HU")
            response = broker.translate(text, source=source, target=to)
            s.check(response.status_code == 200, response.text)
            payload = response.json()
            s.check(payload["text"] == target, "typed translation mismatch")
            s.check(payload["engine"] == "fixture", "engine must be labelled")
            s.check(response.headers["cache-control"] == "no-store", "no-store missing")
            s.evidence = {"direction": direction, "chars": len(text),
                          "latencyMs": payload["latencyMs"]}
        return body

    h.run("typed_translate_hu_de", "Typed text, no audio: HU→DE",
          typed("hu-de", "Szeretnék egy asztalt foglalni holnapra.",
                "Ich möchte einen Tisch für morgen reservieren."))
    h.run("typed_translate_de_hu", "Typed text, no audio: DE→HU",
          typed("de-hu", "Ich möchte einen Tisch für morgen reservieren.",
                "Szeretnék egy asztalt foglalni holnapra."))

    def synth_ok(s: Scenario) -> None:
        response = broker.synthesize("Guten Tag, wie geht es Ihnen?", locale="de-DE")
        s.check(response.status_code == 200, response.text)
        s.check(response.headers["content-type"].startswith("audio/L16"), "wrong content type")
        s.check("rate=16000" in response.headers["content-type"], "wrong sample rate")
        s.check(response.headers["x-speech-voice"] == "de-DE-KatjaNeural", "wrong voice")
        s.check(len(response.content) % 2 == 0 and len(response.content) > 0,
                "PCM payload must be non-empty and 16-bit aligned")
        s.evidence = {"bytes": len(response.content),
                      "voice": response.headers["x-speech-voice"],
                      "firstFrameMs": int(response.headers["x-speech-first-frame-ms"])}

    h.run("synthesize_fallback_de", "Fallback synthesis returns 16 kHz mono PCM", synth_ok)

    def asr_timeout(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_03_fault_asr_timeout"))
        started = time.perf_counter()
        sock.end(tid)
        wire = sock.drain()
        elapsed = time.perf_counter() - started
        s.check(wire.errors() == ["asr.timeout"], f"expected asr.timeout, got {wire.errors()}")
        s.check("asr.final" not in wire.types, "no final on ASR timeout")
        s.check(elapsed < 2.5, f"deadline not enforced ({elapsed:.2f}s)")
        s.evidence = {"code": wire.errors(), "deadlineMs": 1500,
                      "observedMs": int(elapsed * 1000)}

    h.run("asr_timeout_deadline", "ASR final deadline 1.5 s at End", asr_timeout)

    def asr_unavailable(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_04_fault_asr_unavailable"))
        wire = sock.drain()
        s.check(wire.errors() == ["asr.provider_unavailable"], wire.errors())
        s.evidence = {"code": wire.errors()}

    h.run("asr_provider_unavailable", "ASR provider failure maps to a stable code",
          asr_unavailable)

    def mt_timeout(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_05_fault_mt_timeout"))
        sock.end(tid)
        wire = sock.drain()
        s.check(wire.types.count("asr.final") == 1, "source final must survive MT failure")
        s.check(wire.errors() == ["mt.timeout"], wire.errors())
        s.check("mt.final" not in wire.types, "no translation on timeout")
        s.evidence = {"code": wire.errors(), "sourceFinalKept": True, "deadlineMs": 1000}

    h.run("mt_timeout_keeps_source_final", "MT deadline 1 s keeps the source final",
          mt_timeout)

    def mt_transient(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_06_fault_mt_transient"))
        sock.end(tid)
        wire = sock.drain()
        finals = wire.of_type("mt.final")
        s.check(len(finals) == 1, f"expected one mt.final, got {finals}")
        s.check(finals[0]["mtAttempts"] == 2, "transient failure must be retried once")
        s.evidence = {"attempts": finals[0]["mtAttempts"], "text": "redacted"}

    h.run("mt_transient_retry_once", "Transient MT failure retried once (200 ms backoff)",
          mt_transient)

    def mt_unauthorized(s: Scenario) -> None:
        response = broker.translate("Hiba: hitelesítés.")
        s.check(response.status_code == 502, response.text)
        s.check(response.json()["code"] == "mt.unauthorized", response.text)
        s.evidence = {"status": response.status_code, "code": response.json()["code"]}

    h.run("mt_unauthorized_mapping", "Provider auth failure maps to mt.unauthorized",
          mt_unauthorized)

    def tts_first_frame(s: Scenario) -> None:
        started = time.perf_counter()
        response = broker.synthesize("Fehler: erste Audiodaten zu spät.", locale="hu-HU")
        elapsed = time.perf_counter() - started
        s.check(response.status_code == 504, response.text)
        s.check(response.json()["code"] == "tts.first_frame_timeout", response.text)
        s.evidence = {"status": response.status_code, "deadlineMs": 900,
                      "observedMs": int(elapsed * 1000)}

    h.run("tts_first_frame_timeout", "TTS first-frame deadline 900 ms", tts_first_frame)

    def tts_unavailable(s: Scenario) -> None:
        response = broker.synthesize("Fehler: Synthese nicht verfügbar.", locale="de-DE")
        s.check(response.status_code == 503, response.text)
        s.check(response.json()["code"] == "tts.provider_unavailable", response.text)
        s.evidence = {"status": response.status_code, "code": response.json()["code"]}

    h.run("tts_provider_unavailable", "TTS provider failure maps to a stable code",
          tts_unavailable)

    def silence(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("silence_2s"))
        sock.end(tid)
        wire = sock.drain()
        s.check(wire.errors() == ["asr.no_speech"], wire.errors())
        s.check("mt.final" not in wire.types, "silence must never be translated")
        s.evidence = {"code": wire.errors(), "mtFinalCount": 0}

    h.run("silence_not_translated", "Silent turn yields asr.no_speech and no MT",
          silence)

    def cancel(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_01_greeting")[:40])
        sock.cancel(tid, reason="user")
        wire = sock.drain()
        s.check(wire.errors() == ["turn.cancelled"], wire.errors())
        s.check("asr.final" not in wire.types and "mt.final" not in wire.types,
                "cancelled turn must not finalise")
        s.evidence = {"code": wire.errors()}

    h.run("cancel_turn", "Explicit cancel produces no final", cancel)

    def stale(s: Scenario) -> None:
        sock = h.socket()
        cancelled = turn_id()
        sock.start(cancelled, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_09_fault_late_partial")[:30])
        sock.cancel(cancelled, reason="direction_change")
        sock.drain()
        fresh = turn_id()
        sock.wire.events.clear()
        sock.start(fresh, "hu-de", seq=3)
        sock.expect_ready()
        sock.frames(lib.frames("hu_07_short"))
        sock.end(fresh, seq=4)
        wire = sock.drain()
        stale_events = [e for e in wire.events if e.get("turnId") == cancelled]
        s.check(stale_events == [], f"stale callback leaked: {stale_events}")
        s.check(wire.types.count("mt.final") == 1, "next turn must still complete")
        s.evidence = {"staleEvents": 0, "nextTurnCompleted": True}

    h.run("stale_callback_fenced", "Late provider callback after cancel is dropped", stale)

    def duplicate_end(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_07_short"))
        sock.end(tid, seq=2)
        first = sock.drain()
        s.check(first.types.count("asr.final") == 1, "first end must finalise")
        sock.wire.events.clear()
        sock.end(tid, seq=3)
        event = sock.receive()
        s.check(event["type"] == "error" and event["code"] == "turn.already_finished",
                f"duplicate end: {event}")
        s.check(sock.wire.types.count("asr.final") == 0, "duplicate end must not re-finalise")
        s.evidence = {"code": event["code"], "secondFinalCount": 0}

    h.run("duplicate_end_refused", "Duplicate End is refused, no second final",
          duplicate_end)

    def duplicate_terminal(s: Scenario) -> None:
        sock = h.socket()
        duplicate = turn_id()
        sock.start(duplicate, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_08_fault_duplicate_final"))
        sock.end(duplicate)
        first = sock.drain()
        s.check(first.types.count("asr.final") == 1, "one final expected")
        fresh = turn_id()
        sock.wire.events.clear()
        sock.start(fresh, "hu-de", seq=3)
        sock.expect_ready()
        sock.frames(lib.frames("hu_07_short"))
        sock.end(fresh, seq=4)
        wire = sock.drain()
        leaked = [e for e in wire.events if e.get("turnId") == duplicate]
        s.check(leaked == [], f"duplicate terminal callback leaked: {leaked}")
        s.evidence = {"duplicateFinalEvents": 0}

    h.run("duplicate_terminal_fenced", "Late duplicate terminal callback is dropped",
          duplicate_terminal)

    def overflow(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        frames = lib.frames("long_25s")
        sock.frames(frames[:1000])
        sock.frames(frames[1000:1001])
        wire = sock.drain()
        s.check(wire.errors() == ["pcm.overflow"], wire.errors())
        s.check("asr.final" not in wire.types, "overflow must abort the turn")
        s.evidence = {"code": wire.errors(), "capBytes": 640000,
                      "acceptedBytes": 1000 * 640}

    h.run("pcm_overflow_cap", "640000 byte PCM cap enforced incl. pre-roll", overflow)

    def bad_frame(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.ws.send_bytes(b"\x00" * 639)
        wire = sock.drain()
        s.check(wire.errors() == ["pcm.bad_frame"], wire.errors())
        s.evidence = {"code": wire.errors(), "frameBytes": 640}

    h.run("pcm_bad_frame", "Non-640-byte frame is refused", bad_frame)

    def empty_audio(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.end(tid)
        wire = sock.drain()
        s.check(wire.errors() == ["pcm.empty"], wire.errors())
        s.evidence = {"code": wire.errors()}

    h.run("pcm_empty_turn", "End without audio is refused, nothing uploaded", empty_audio)

    def second_start(s: Scenario) -> None:
        sock = h.socket()
        first = turn_id()
        sock.start(first, "hu-de")
        sock.expect_ready()
        sock.start(turn_id(), "de-hu", seq=2)
        event = sock.receive()
        s.check(event["type"] == "error" and event["code"] == "turn.in_progress",
                f"second start: {event}")
        sock.frames(lib.frames("hu_07_short"))
        sock.end(first, seq=3)
        wire = sock.drain()
        s.check(wire.types.count("mt.final") == 1, "first turn must still complete")
        s.evidence = {"code": event["code"], "activeTurns": 1}

    h.run("second_start_refused", "Only one active turn per connection", second_start)

    def turn_id_reuse(s: Scenario) -> None:
        sock = h.socket()
        tid = turn_id()
        sock.start(tid, "hu-de")
        sock.expect_ready()
        sock.frames(lib.frames("hu_07_short"))
        sock.end(tid)
        sock.drain()
        sock.wire.events.clear()
        sock.start(tid, "hu-de", seq=3)
        event = sock.receive()
        s.check(event["type"] == "error" and event["code"] == "ws.protocol_violation",
                f"reuse: {event}")
        s.evidence = {"code": event["code"]}

    h.run("turn_id_reuse_refused", "turnId is never reused within a connection",
          turn_id_reuse)

    def denied_no_token(s: Scenario) -> None:
        try:
            with h.client.websocket_connect("/v1/conversation"):
                pass
        except WebSocketDenialResponse as denial:
            s.check(denial.status_code == 401, f"status {denial.status_code}")
            s.check(denial.json()["code"] == "auth.unauthorized", denial.text)
            s.evidence = {"httpStatus": denial.status_code, "code": denial.json()["code"]}
            return
        raise AssertionError("unauthenticated websocket was accepted")

    h.run("ws_denied_without_token", "Unauthenticated handshake denied before upgrade",
          denied_no_token)

    def denied_scope(s: Scenario) -> None:
        token, _ = h.app.state.broker.auth.mint_token(install_id="install-scope-denied",
                                                      key_id="kid", scopes=("translate",))
        try:
            with h.client.websocket_connect("/v1/conversation",
                                            headers={"authorization": f"Bearer {token}"}):
                pass
        except WebSocketDenialResponse as denial:
            s.check(denial.status_code == 403, f"status {denial.status_code}")
            s.check(denial.json()["code"] == "auth.scope_denied", denial.text)
            s.evidence = {"httpStatus": denial.status_code, "code": denial.json()["code"]}
            return
        raise AssertionError("conversation scope was not enforced")

    h.run("ws_denied_missing_scope", "Socket requires the conversation scope", denied_scope)

    def rate_limit(s: Scenario) -> None:
        settings = fixture_settings(h.settings.fixtures_dir,
                                    limits=Limits(translate_per_minute=1))
        client = TestClient(create_app(settings))
        limited = None
        with client:
            broker2 = Broker(client=client, install_id="install-rate-limit")
            broker2.attest()
            text = "Szeretnék egy asztalt foglalni holnapra."
            broker2.translate(text)
            limited = broker2.translate(text)
        s.check(limited is not None and limited.status_code == 429, limited.text)
        s.check(limited.json()["code"] == "limit.rate", limited.text)
        s.check(int(limited.headers["retry-after"]) >= 1, "Retry-After missing")
        s.evidence = {"status": limited.status_code, "code": limited.json()["code"]}

    h.run("rate_limit_translate", "Per-install rate limit with Retry-After", rate_limit)

    def log_hygiene(s: Scenario) -> None:
        text = h.logs.text
        for marker in PAYLOAD_MARKERS:
            s.check(marker not in text, f"payload leaked into logs: {marker!r}")
        s.check(broker.token not in text, "bearer token leaked into logs")
        s.check("--" not in text, "PEM blob leaked into logs")
        oversized = [r for r in h.logs.records if len(r.getMessage()) > 400]
        s.check(not oversized, f"{len(oversized)} oversized log lines")
        s.evidence = {"records": len(h.logs.records),
                      "markersChecked": len(PAYLOAD_MARKERS),
                      "maxLineLength": max((len(r.getMessage()) for r in h.logs.records),
                                           default=0)}

    h.run("no_payload_in_logs", "No transcript, token or PCM in any log record",
          log_hygiene)

    def contract_schema(s: Scenario) -> None:
        schema = json.loads((CONTRACTS / "speech-v1.events.json").read_text(encoding="utf-8"))
        validator = Draft202012Validator(schema)
        events = h.observed_events()
        s.check(len(events) > 40, f"too few events observed: {len(events)}")
        for event in events:
            validator.validate(event)
        codes = {event["code"] for event in events if event["type"] == "error"}
        s.check(codes <= set(REGISTRY), f"unregistered error codes: {codes - set(REGISTRY)}")
        s.evidence = {"eventsValidated": len(events), "distinctErrorCodes": len(codes),
                      "schemaVersion": schema["version"]}

    h.run("wire_schema_conformance", "Every observed WSS event validates against the schema",
          contract_schema)


# --------------------------------------------------------------------------- #
# Versions / environment
# --------------------------------------------------------------------------- #
def collect_versions() -> dict[str, str]:
    from importlib import metadata

    versions: dict[str, str] = {"python": platform.python_version()}
    for package in ("fastapi", "starlette", "pydantic", "httpx", "websockets", "uvicorn",
                    "cryptography", "cbor2", "jsonschema", "PyYAML"):
        try:
            versions[package] = metadata.version(package)
        except metadata.PackageNotFoundError:  # pragma: no cover - lean env
            versions[package] = "not-installed"
    for cloud in ("azure-cognitiveservices-speech", "azure-data-tables", "azure-identity",
                  "azure-keyvault-secrets"):
        try:
            versions[cloud] = metadata.version(cloud)
        except metadata.PackageNotFoundError:
            versions[cloud] = "not-installed (fixture mode does not need it)"
    return versions


def fixture_digest(fixtures: Path) -> dict[str, Any]:
    manifest = json.loads((fixtures / "manifest.json").read_text(encoding="utf-8"))
    digest = hashlib.sha256()
    for entry in manifest["audio"]:
        digest.update((fixtures / entry["file"]).read_bytes())
    return {"fixtures": len(manifest["audio"]),
            "audioSha256": digest.hexdigest(),
            "manifestSha256": hashlib.sha256(
                json.dumps(manifest, sort_keys=True).encode()).hexdigest()}


def cloud_status() -> dict[str, Any]:
    import os

    present = {name: bool(os.environ.get(name)) for name in
               ("AZURE_SPEECH_KEY", "AZURE_TRANSLATOR_KEY", "AZURE_KEY_VAULT_URI",
                "APP_ATTEST_ROOT_CA", "APP_ATTEST_TEAM_ID")}
    return {
        "exercised": False,
        "reason": "no Azure Speech/Translator resource, no App Attest provisioning and "
                  "no Apple-signed attestation material in this environment",
        "credentialsPresent": present,
        "missingProvisioning": [
            "Azure AI Speech resource in westeurope (standard realtime, no custom endpoint)",
            "Azure AI Translator resource in westeurope + api-eur endpoint access",
            "Azure Table Storage table (speechauth) in westeurope",
            "Key Vault with azure-speech-key, azure-translator-key, speech-broker-token-key",
            "Container App managed identity with Key Vault + Table Storage roles",
            "Apple Developer team ID, App Attest entitlement, production Root CA bundle",
            "a physical iPhone 13+ on iOS 17+ for client-side timing evidence",
        ],
        "note": "A green fixture run is contract evidence only. Never cite it as provider "
                "or device evidence.",
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--fixtures", default=str(BUNDLE / "tests" / "fixtures"))
    parser.add_argument("--out", default=str(BUNDLE / "docs" / "evidence"
                                             / "smoke-evidence.json"))
    args = parser.parse_args(argv)

    fixtures = Path(args.fixtures).resolve()
    started = datetime.now(timezone.utc)
    harness = Harness(fixtures)
    try:
        register_scenarios(harness)
    finally:
        harness.close()

    total = len(harness.scenarios)
    passed = sum(1 for scenario in harness.scenarios if scenario.passed)
    evidence = {
        "contract": "speech-v1",
        "evidenceKind": "deterministic-fixture-run",
        "generatedAt": started.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "durationMs": int((datetime.now(timezone.utc) - started).total_seconds() * 1000),
        "host": {"platform": platform.platform(), "machine": platform.machine()},
        "versions": collect_versions(),
        "brokerMode": "fixture",
        "region": "westeurope",
        "fixtureDigest": fixture_digest(fixtures),
        "totals": {"scenarios": total, "passed": passed, "failed": total - passed,
                   "assertions": sum(s.assertions for s in harness.scenarios)},
        "scenarios": [scenario.as_dict() for scenario in harness.scenarios],
        "cloud": cloud_status(),
        "disclaimers": [
            "All providers in this run are deterministic fixture simulators, not Azure.",
            "Latency numbers are broker-side fixture timing only; iPhone/network budgets "
            "from ADR-001 are not measured here.",
            "App Attest verification in fixture mode uses a documented fake verifier; "
            "production fails closed until Apple provisioning exists.",
        ],
        "replay": {
            "tests": "python3 -m pytest tests -q",
            "smoke": "python3 services/speech-broker/scripts/smoke.py "
                     "--fixtures tests/fixtures --out docs/evidence/smoke-evidence.json",
            "fixtures": "python3 tests/fixtures/generate_audio.py --check",
            "python": "3.12 (service targets 3.12.x; pinned in requirements*.txt)",
        },
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(evidence, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print(f"\n{passed}/{total} scenarios passed, "
          f"{evidence['totals']['assertions']} assertions, "
          f"{evidence['durationMs']} ms")
    print(f"evidence: {out}")
    if passed != total:
        print("FAILED scenarios: " + ", ".join(s.name for s in harness.scenarios
                                               if not s.passed))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
