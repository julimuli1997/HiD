"""Log hygiene: the broker must never write conversation content anywhere.

A full conversation (speech turn + typed translation + synthesis + failures) is
driven while every log record is captured. The assertions are:

* no fixture transcript, translation, marker text or PCM appears in any record;
* no bearer token, challenge or App Attest material appears;
* every JSON log line is metadata-only (allowlisted keys, short scalars);
* ``log_event`` drops payload-shaped fields at the door.
"""

from __future__ import annotations

import json
import logging

import pytest

from app.errors import BrokerError
from app.obs import ALLOWED_FIELDS, log_event
from client import turn_id

pytestmark = pytest.mark.fixture

PAYLOAD_MARKERS = (
    "Jó napot kívánok",
    "Guten Tag, wie geht es Ihnen",
    "Guten Morgen, ich brauche einen Termin",
    "Szeretnék egy asztalt foglalni holnapra",
    "Ich möchte einen Tisch für morgen reservieren",
    "Hiba: időtúllépés",
    "Bitte wiederholen Sie das",
    "késői részeredmény",
)


def test_conversation_payload_never_appears_in_logs(caplog, client, broker, socket_factory,
                                                    library):
    caplog.set_level(logging.DEBUG)
    token = broker.token

    # 1. speech turn, both directions
    for fixture_id, direction in (("hu_01_greeting", "hu-de"), ("de_01_greeting", "de-hu")):
        sock = socket_factory(token)
        tid = turn_id()
        sock.start(tid, direction)
        sock.expect_ready()
        sock.frames(library.frames(fixture_id))
        sock.end(tid)
        sock.drain()
        sock.close()

    # 2. typed translation and fallback synthesis
    assert broker.translate("Szeretnék egy asztalt foglalni holnapra.").status_code == 200
    assert broker.synthesize("Guten Tag, wie geht es Ihnen?", locale="de-DE").status_code == 200

    # 3. failure paths
    broker.translate("Hiba: időtúllépés.")
    fail_sock = socket_factory(token)
    tid = turn_id()
    fail_sock.start(tid, "hu-de")
    fail_sock.expect_ready()
    fail_sock.frames(library.frames("hu_05_fault_mt_timeout"))
    fail_sock.end(tid)
    fail_sock.drain()

    text = caplog.text
    for marker in PAYLOAD_MARKERS:
        assert marker not in text, f"payload leaked into logs: {marker!r}"
    for secret in (token, token.split(".")[1]):
        assert secret not in text, "token material leaked into logs"
    assert "--" not in text      # no PEM/attestation blobs
    for record in caplog.records:
        message = record.getMessage()
        assert len(message) <= 400, f"log line too large, possible payload dump: {message[:80]}"
        if message.startswith("{"):
            payload = json.loads(message)
            unknown = set(payload) - ALLOWED_FIELDS
            assert not unknown, f"non-allowlisted log fields: {unknown}"


def test_log_event_drops_payload_fields(caplog):
    caplog.set_level(logging.INFO)
    logger = logging.getLogger("speech_broker.test")
    log_event(logger, "unit.test", stage="asr", text="titkos beszéd", pcm=b"\x00" * 64,
              token="abc", turn="t-1", ms=12)
    record = caplog.records[-1]
    payload = json.loads(record.getMessage())
    assert payload["event"] == "unit.test"
    assert payload["turn"] == "t-1"
    assert payload["ms"] == 12
    assert payload["dropped"] == 3
    assert "titkos" not in record.getMessage()


def test_log_event_rejects_non_scalar_values(caplog):
    caplog.set_level(logging.INFO)
    logger = logging.getLogger("speech_broker.test")
    log_event(logger, "unit.test", stage="asr", ms={"nested": "dict"}, count=[1, 2])
    payload = json.loads(caplog.records[-1].getMessage())
    assert "ms" not in payload and "count" not in payload
    assert payload["dropped"] == 2


def test_redaction_filter_rejects_unknown_fields(capsys):
    from app.obs import configure_logging

    logger = configure_logging(logging.INFO)
    logger.info(json.dumps({"event": "x", "text": "leak"}))
    logger.info(json.dumps({"event": "y", "stage": "asr"}))
    out = capsys.readouterr().out
    assert "leak" not in out
    assert "field_not_allowlisted" in out


def test_errors_never_carry_payload_in_messages():
    for code in ("mt.timeout", "asr.no_speech", "pcm.overflow"):
        error = BrokerError(code)
        assert "Jó" not in str(error)
        assert len(str(error)) < 200
