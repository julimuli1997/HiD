"""Contract drift: the code, the JSON schemas and the OpenAPI document must agree.

These tests are the reason the bundle can be consumed safely by the app lane: if
someone adds an event field, an error code or an endpoint in the code without
updating `contracts/`, or vice versa, this module fails.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest
import yaml
from jsonschema import Draft202012Validator
from jsonschema.exceptions import ValidationError

from app import protocol
from app.errors import REGISTRY, spec

pytestmark = pytest.mark.contract

CONTRACTS = Path(__file__).resolve().parents[1] / "contracts"
EVENTS_SCHEMA = json.loads((CONTRACTS / "speech-v1.events.json").read_text(encoding="utf-8"))
ERRORS_JSON = json.loads((CONTRACTS / "speech-v1.errors.json").read_text(encoding="utf-8"))
OPENAPI = yaml.safe_load((CONTRACTS / "speech-v1.openapi.yaml").read_text(encoding="utf-8"))


def _validator(defname: str) -> Draft202012Validator:
    document = {
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "$defs": EVENTS_SCHEMA["$defs"],
        "$ref": f"#/$defs/{defname}",
    }
    return Draft202012Validator(document)


def _validate(defname: str, instance: dict) -> None:
    _validator(defname).validate(instance)


# --------------------------------------------------------------------------- #
# Error registry
# --------------------------------------------------------------------------- #
def test_error_registry_matches_contract_file():
    assert set(REGISTRY) == set(ERRORS_JSON["codes"]), "error code sets differ"
    for code, entry in ERRORS_JSON["codes"].items():
        local = REGISTRY[code]
        assert local.stage == entry["stage"], code
        assert local.http == entry["http"], code
        assert local.ws_close == entry["wsClose"], code
        assert local.retryable == entry["retryable"], code
        assert local.message == entry["message"], code


def test_error_stage_enum_is_closed():
    stages = {spec_.stage for spec_ in REGISTRY.values()}
    assert stages == set(ERRORS_JSON["stageEnum"])
    assert stages == set(EVENTS_SCHEMA["$defs"]["stage"]["enum"])


def test_error_codes_are_namespaced():
    for code in REGISTRY:
        assert "." in code and code == code.lower(), code


def test_event_error_enum_is_the_registry():
    enum = EVENTS_SCHEMA["$defs"]["serverError"]["properties"]["code"]["enum"]
    assert set(enum) == set(REGISTRY)
    assert len(enum) == len(set(enum))


def test_error_messages_are_static_and_short():
    for code, entry in REGISTRY.items():
        assert 0 < len(entry.message) <= 200, code
        assert "\n" not in entry.message, code


# --------------------------------------------------------------------------- #
# Event builders validate against the published schema
# --------------------------------------------------------------------------- #
def test_all_server_event_builders_validate():
    turn = __import__("uuid").uuid4()
    events = {
        "serverReady": protocol.event_ready(turn_id=turn, seq=1, direction="hu-de",
                                            provider_mode="fixture"),
        "serverAsrPartial": protocol.event_asr_partial(turn_id=turn, seq=2, text="Jó",
                                                      segment_index=0),
        "serverAsrFinal": protocol.event_asr_final(turn_id=turn, seq=3, text="Jó napot",
                                                  source_locale="hu-HU", segment_count=1,
                                                  asr_latency_ms=42),
        "serverMtFinal": protocol.event_mt_final(turn_id=turn, seq=4, text="Guten Tag",
                                                source_locale="hu-HU",
                                                target_locale="de-DE", engine="cloud",
                                                mt_latency_ms=88, attempts=1),
    }
    for defname, event in events.items():
        _validate(defname, event)
        # and through the top-level oneOf, which is what a client implements
        Draft202012Validator(EVENTS_SCHEMA).validate(event)
        assert event["v"] == 1


def test_local_ready_frame_is_schema_legal():
    """The local deployment advertises its own (enforced) deadline and engine mode.

    Both are *values* the shipped client already accepts (`providerMode` is a
    plain optional string and neither deadline is enforced client-side), but the
    contract must say so, or the next validator rejects a healthy frame.
    """
    turn = __import__("uuid").uuid4()
    event = protocol.event_ready(turn_id=turn, seq=1, direction="hu-de",
                                 provider_mode="local", asr_final_deadline_ms=3000,
                                 mt_deadline_ms=1000)
    _validate("serverReady", event)
    Draft202012Validator(EVENTS_SCHEMA).validate(event)
    assert event["asrFinalDeadlineMs"] == 3000


def test_error_event_validates_for_every_code():
    turn = __import__("uuid").uuid4()
    for code in REGISTRY:
        event = protocol.event_error(seq=1, spec=spec(code), turn_id=turn)
        _validate("serverError", event)
        Draft202012Validator(EVENTS_SCHEMA).validate(event)


def test_connection_level_error_allows_null_turn_id():
    event = protocol.event_error(seq=1, spec=spec("ws.turn_required"), turn_id=None)
    assert event["turnId"] is None
    _validate("serverError", event)


@pytest.mark.parametrize("mutation", [
    lambda event: {k: v for k, v in event.items() if k != "turnId"},
    lambda event: {**event, "text": ""},
    lambda event: {**event, "extra": 1},
    lambda event: {**event, "type": "asr.partial.extra"},
])
def test_partial_events_reject_drift(mutation):
    turn = __import__("uuid").uuid4()
    event = protocol.event_asr_partial(turn_id=turn, seq=2, text="Jó", segment_index=0)
    with pytest.raises(ValidationError):
        _validate("serverAsrPartial", mutation(event))


def test_client_control_messages_validate():
    turn = str(__import__("uuid").uuid4())
    _validate("clientStart", {"v": 1, "type": "start", "turnId": turn, "seq": 1,
                              "direction": "hu-de", "sampleRate": 16000,
                              "format": "pcm_s16le", "channels": 1})
    _validate("clientEnd", {"v": 1, "type": "end", "turnId": turn, "seq": 2,
                            "reason": "stop"})
    _validate("clientCancel", {"v": 1, "type": "cancel", "turnId": turn, "seq": 2,
                               "reason": "direction_change"})
    with pytest.raises(ValidationError):
        _validate("clientStart", {"v": 1, "type": "start", "turnId": turn, "seq": 1,
                                  "direction": "hu-en", "sampleRate": 16000,
                                  "format": "pcm_s16le", "channels": 1})


def test_transport_limits_match_the_adr_numbers():
    limits = EVENTS_SCHEMA["transport"]["limits"]
    assert limits == {
        "activeTurns": 1,
        "frameBytes": 640,
        "sampleRateHz": 16000,
        "channels": 1,
        "pcmCapBytes": 640000,
        "pcmCapSeconds": 20,
        "asrFinalDeadlineMs": 1500,
        # The local on-host recogniser needs the measured 3 s (ADR-003 §4); the
        # value is deployment-derived and advertised in `ready`, never guessed by
        # the client.
        "asrFinalDeadlineMsLocal": 3000,
        "startDeadlineMs": 2000,
        "mtDeadlineMs": 1000,
        "mtTransientRetryBackoffMs": 200,
        "ttsFirstFrameDeadlineMs": 900,
        "clientNoSpeechTimeoutMs": 5000,
        "clientTransportQueueMs": 400,
    }


# --------------------------------------------------------------------------- #
# OpenAPI document vs. the app
# --------------------------------------------------------------------------- #
def test_openapi_paths_match_the_application(app):
    http_routes = {route.path for route in app.routes
                   if getattr(route, "methods", None) and route.path.startswith("/v1/")}
    ws_routes = {route.path for route in app.routes
                 if route.__class__.__name__ == "APIWebSocketRoute"}
    documented = set(OPENAPI["paths"])
    assert documented == http_routes | ws_routes, (documented, http_routes, ws_routes)
    assert "/v1/conversation" in documented
    assert "x-websocket" in OPENAPI["paths"]["/v1/conversation"]["get"]


def test_openapi_methods_match_the_application(app):
    documented = {(path, method.upper())
                  for path, ops in OPENAPI["paths"].items()
                  for method in ops
                  if method.lower() in ("get", "post", "put", "delete", "patch")}
    actual = {(route.path, method)
              for route in app.routes if getattr(route, "methods", None)
              for method in route.methods if method not in ("HEAD", "OPTIONS")}
    # A WebSocket route is an HTTP GET upgrade, so it is documented as GET.
    actual |= {(route.path, "GET") for route in app.routes
               if route.__class__.__name__ == "APIWebSocketRoute"}
    assert documented == actual


def test_openapi_document_is_structurally_valid():
    Draft202012Validator.check_schema({
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "$defs": OPENAPI["components"]["schemas"],
    })
    assert OPENAPI["openapi"] == "3.1.0"
    assert OPENAPI["components"]["securitySchemes"]["bearerAuth"]["scheme"] == "bearer"
    # documented close codes must be the ones the registry uses
    close_codes = set(OPENAPI["paths"]["/v1/conversation"]["get"]["x-websocket"]["closeCodes"])
    registry_close = {spec_.ws_close for spec_ in REGISTRY.values() if spec_.ws_close}
    assert registry_close <= close_codes


def test_documented_voices_and_region_match_the_code():
    from app.config import REGION, VOICES, TRANSLATOR_ENDPOINT

    description = json.dumps(OPENAPI)
    assert REGION in description
    for voice in VOICES.values():
        assert voice in description
    assert TRANSLATOR_ENDPOINT in description


# --------------------------------------------------------------------------- #
# HTTP status codes on the wire match the registry
# --------------------------------------------------------------------------- #
@pytest.mark.parametrize(("call", "code"), [
    (lambda client: client.post("/v1/translate", json={"sourceLocale": "hu-HU",
                                                      "targetLocale": "de-DE", "text": "x"}),
     "auth.unauthorized"),
    (lambda client: client.post("/v1/synthesize", json={"locale": "de-DE", "text": "x"}),
     "auth.unauthorized"),
    (lambda client: client.post("/v1/session", json={"installId": "x"}), "request.invalid"),
])
def test_wire_status_matches_registry(client, call, code):
    response = call(client)
    assert response.status_code == spec(code).http
    assert response.json()["code"] == code
    assert response.json()["stage"] == spec(code).stage
    assert response.json()["retryable"] is spec(code).retryable
