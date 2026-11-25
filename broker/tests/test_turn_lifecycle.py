"""Turn lifecycle contract: both directions, silence, cancel, fence, overflow, errors.

Every test here runs against the deterministic fixture providers. Nothing in this
file is provider evidence; it proves the *broker contract* (state machine,
deadlines, fencing, error codes) holds.
"""

from __future__ import annotations

import json

import pytest

from client import turn_id

pytestmark = pytest.mark.fixture


def _text_of(events: list[dict], kind: str) -> str:
    matches = [event for event in events if event["type"] == kind]
    assert len(matches) == 1, [e["type"] for e in events]
    return matches[0]["text"]


# --------------------------------------------------------------------------- #
# Happy paths
# --------------------------------------------------------------------------- #
def test_hu_de_partial_then_one_final_then_one_translation(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    ready = sock.expect_ready()
    assert ready["turnId"] == tid
    assert (ready["sourceLocale"], ready["targetLocale"]) == ("hu-HU", "de-DE")
    assert ready["providerMode"] == "fixture"
    assert ready["frameBytes"] == 640 and ready["pcmCapBytes"] == 640_000

    sock.frames(library.frames("hu_01_greeting"))
    sock.end(tid)
    wire = sock.drain()
    events = wire.events

    # mutable source partials arrive while speaking...
    partials = wire.of_type("asr.partial")
    assert partials, wire.types
    assert all(p["mutable"] is True for p in partials)
    # ...then exactly one committed source final and exactly one translation.
    assert wire.types.count("asr.final") == 1
    assert wire.types.count("mt.final") == 1
    assert _text_of(events, "asr.final") == "Jó napot kívánok, hogy van?"
    assert _text_of(events, "mt.final") == "Guten Tag, wie geht es Ihnen?"
    mt = wire.of_type("mt.final")[0]
    assert mt["engine"] == "fixture"
    assert (mt["sourceLocale"], mt["targetLocale"]) == ("hu-HU", "de-DE")

    # every event is fenced to the turn and the server seq is monotonic from 1
    assert all(event["turnId"] == tid for event in events)
    assert wire.seqs() == list(range(1, len(events) + 1))
    # the final precedes any translation (partials never enter MT)
    assert wire.types.index("asr.final") < wire.types.index("mt.final")


def test_de_hu_direction(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "de-hu")
    ready = sock.expect_ready()
    assert (ready["sourceLocale"], ready["targetLocale"]) == ("de-DE", "hu-HU")
    sock.frames(library.frames("de_01_greeting"))
    sock.end(tid)
    wire = sock.drain()
    assert _text_of(wire.events, "asr.final") == "Guten Morgen, ich brauche einen Termin."
    assert _text_of(wire.events, "mt.final") == "Jó reggelt, időpontra van szükségem."


def test_socket_serves_successive_turns(broker, socket_factory, library):
    sock = socket_factory(broker.token)
    first = turn_id()
    sock.start(first, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_07_short"))
    sock.end(first)
    sock.drain()

    second = turn_id()
    sock.wire.events.clear()
    sock.start(second, "de-hu", seq=3)
    sock.expect_ready()
    sock.frames(library.frames("de_02_train"))
    sock.end(second, seq=4)
    wire = sock.drain()
    assert _text_of(wire.events, "mt.final") == "A vonat tíz órakor indul."
    assert all(event["turnId"] == second for event in wire.events)


# --------------------------------------------------------------------------- #
# Silence / empty / cancel / stale / duplicate
# --------------------------------------------------------------------------- #
def test_silent_turn_is_never_translated(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("silence_2s"))
    sock.end(tid)
    wire = sock.drain()
    assert wire.types.count("asr.final") == 0
    assert wire.types.count("mt.final") == 0
    assert wire.errors() == ["asr.no_speech"]


def test_end_without_audio_is_pcm_empty(broker, socket_factory):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.end(tid)
    wire = sock.drain()
    assert wire.errors() == ["pcm.empty"]
    assert "mt.final" not in wire.types


def test_cancel_emits_turn_cancelled_and_no_final(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_01_greeting")[:40])
    sock.cancel(tid, reason="user")
    wire = sock.drain()
    assert wire.errors() == ["turn.cancelled"]
    assert "asr.final" not in wire.types and "mt.final" not in wire.types


def test_late_partial_after_cancel_is_fenced(broker, socket_factory, library):
    """A provider callback that lands after cancel must never reach the client."""
    cancelled = turn_id()
    sock = socket_factory(broker.token)
    sock.start(cancelled, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_09_fault_late_partial")[:30])
    sock.cancel(cancelled, reason="user")
    sock.drain()
    assert sock.wire.errors() == ["turn.cancelled"]

    # A fresh turn on the same socket: any stale callback for `cancelled` would
    # show up here, because the fake schedules it 50 ms after cancel.
    fresh = turn_id()
    sock.wire.events.clear()
    sock.start(fresh, "hu-de", seq=3)
    sock.expect_ready()
    sock.frames(library.frames("hu_07_short"))
    sock.end(fresh, seq=4)
    wire = sock.drain()
    assert [e for e in wire.events if e.get("turnId") == cancelled] == []
    assert wire.types.count("mt.final") == 1


def test_duplicate_end_is_refused(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_07_short"))
    sock.end(tid, seq=2)
    first = sock.drain()
    assert first.types.count("asr.final") == 1
    assert first.types.count("mt.final") == 1

    sock.wire.events.clear()
    sock.end(tid, seq=3)
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "turn.already_finished"
    assert sock.wire.types.count("asr.final") == 0
    assert sock.wire.types.count("mt.final") == 0


def test_duplicate_terminal_callback_does_not_produce_a_second_final(broker, socket_factory,
                                                                    library):
    """The fake emits a second confirmed segment 50 ms after the turn finished."""
    duplicate = turn_id()
    sock = socket_factory(broker.token)
    sock.start(duplicate, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_08_fault_duplicate_final"))
    sock.end(duplicate)
    first = sock.drain()
    assert first.types.count("asr.final") == 1

    fresh = turn_id()
    sock.wire.events.clear()
    sock.start(fresh, "hu-de", seq=3)
    sock.expect_ready()
    sock.frames(library.frames("hu_07_short"))
    sock.end(fresh, seq=4)
    wire = sock.drain()
    assert [e for e in wire.events if e.get("turnId") == duplicate] == []


def test_second_start_while_turn_active_is_refused(broker, socket_factory, library):
    first = turn_id()
    sock = socket_factory(broker.token)
    sock.start(first, "hu-de")
    sock.expect_ready()
    sock.start(turn_id(), "de-hu", seq=2)
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "turn.in_progress"

    sock.frames(library.frames("hu_07_short"))
    sock.end(first, seq=3)
    wire = sock.drain()
    assert wire.types.count("mt.final") == 1


def test_turn_id_reuse_within_a_connection_is_rejected(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_07_short"))
    sock.end(tid)
    sock.drain()

    sock.wire.events.clear()
    sock.start(tid, "hu-de", seq=3)
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "ws.protocol_violation"


def test_rapid_direction_change_is_cancel_then_new_turn(broker, socket_factory, library):
    first = turn_id()
    sock = socket_factory(broker.token)
    sock.start(first, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_01_greeting")[:20])
    sock.cancel(first, reason="direction_change")
    sock.drain()
    assert sock.wire.errors() == ["turn.cancelled"]

    second = turn_id()
    sock.wire.events.clear()
    sock.start(second, "de-hu", seq=3)
    ready = sock.expect_ready()
    assert ready["direction"] == "de-hu"
    sock.frames(library.frames("de_01_greeting"))
    sock.end(second, seq=4)
    wire = sock.drain()
    assert _text_of(wire.events, "mt.final") == "Jó reggelt, időpontra van szükségem."


# --------------------------------------------------------------------------- #
# Frame discipline / limits
# --------------------------------------------------------------------------- #
def test_overflow_at_the_640000_byte_cap(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    frames = library.frames("long_25s")           # 1250 frames = 25 s
    sock.frames(frames[:1000])                    # exactly 640000 bytes: still allowed
    sock.frames(frames[1000:1001])                # one frame over the cap
    wire = sock.drain()
    assert wire.errors() == ["pcm.overflow"]
    assert "asr.final" not in wire.types


def test_frame_size_is_exactly_640_bytes(broker, socket_factory):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.ws.send_bytes(b"\x00" * 639)
    wire = sock.drain()
    assert wire.errors() == ["pcm.bad_frame"]


def test_audio_without_start_is_rejected(broker, socket_factory):
    sock = socket_factory(broker.token)
    sock.ws.send_bytes(b"\x00" * 640)
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "ws.turn_required"


def test_client_seq_must_increase(broker, socket_factory):
    sock = socket_factory(broker.token)
    sock.start(turn_id(), "hu-de")
    sock.expect_ready()
    sock.start(turn_id(), "hu-de", seq=1)  # same seq again
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "ws.bad_seq"


def test_malformed_json_closes_the_socket(broker, socket_factory):
    sock = socket_factory(broker.token)
    sock.send_raw_text("{not json")
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "ws.bad_json"


def test_unknown_control_type_closes_the_socket(broker, socket_factory):
    sock = socket_factory(broker.token)
    sock.send_raw_text(json.dumps({"v": 1, "type": "pause", "turnId": turn_id(), "seq": 1}))
    event = sock.receive()
    assert event["type"] == "error" and event["code"] == "ws.protocol_violation"


# --------------------------------------------------------------------------- #
# Provider failure mapping
# --------------------------------------------------------------------------- #
def test_asr_final_deadline_is_1_5_seconds(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_03_fault_asr_timeout"))
    sock.end(tid)
    wire = sock.drain()
    assert wire.errors() == ["asr.timeout"]
    assert "asr.final" not in wire.types and "mt.final" not in wire.types


def test_asr_provider_unavailable(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_04_fault_asr_unavailable"))
    wire = sock.drain()
    assert wire.errors() == ["asr.provider_unavailable"]


def test_mt_timeout_keeps_the_source_final(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_05_fault_mt_timeout"))
    sock.end(tid)
    wire = sock.drain()
    assert wire.types.count("asr.final") == 1      # source text is not lost
    assert wire.errors() == ["mt.timeout"]
    assert "mt.final" not in wire.types


def test_mt_transient_failure_is_retried_once(broker, socket_factory, library):
    tid = turn_id()
    sock = socket_factory(broker.token)
    sock.start(tid, "hu-de")
    sock.expect_ready()
    sock.frames(library.frames("hu_06_fault_mt_transient"))
    sock.end(tid)
    wire = sock.drain()
    mt = wire.of_type("mt.final")
    assert len(mt) == 1
    assert mt[0]["mtAttempts"] == 2
    assert mt[0]["text"] == "Vielen Dank."
