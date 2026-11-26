"""The local stack's log lines must survive the payload-free allowlist.

``obs._sanitize`` drops any field that is not on the allowlist and counts it as
``dropped``. A dropped field is not a security problem (that is the point of the
allowlist) but it *is* a silent loss of operational signal -- and a line that
reports ``dropped: 1`` on every start looks like a bug in the redactor.

These fields are content-free by construction: a model name, a thread count, a
sample counter, a duration and a reason code.
"""

from __future__ import annotations

from app.obs import ALLOWED_FIELDS, _sanitize


LOCAL_EVENTS = (
    {"event": "mt.local_loaded", "stage": "mt", "engine": "hu-de", "ms": 175.5,
     "threads": 2, "status": "ok"},
    {"event": "asr.local_loaded", "stage": "asr", "engine": "local:faster-whisper/base-int8",
     "ms": 800.1, "threads": 2, "status": "ok"},
    {"event": "asr.local_decoded", "stage": "asr", "ms": 1976.2, "samples": 65758,
     "status": "ok"},
    {"event": "asr.local_decode_discarded", "stage": "asr", "ms": 300.0, "status": "ok"},
    {"event": "asr.local_unavailable", "stage": "asr", "code": "asr.provider_unavailable",
     "reason": "missing_model_files", "status": "error"},
    {"event": "mt.local_decode_failed", "stage": "mt", "code": "mt.provider_unavailable",
     "status": "error"},
    {"event": "provider.local_stack", "stage": "provider", "count": 2, "status": "ok"},
    {"event": "request.body_rejected", "stage": "protocol", "code": "request.invalid",
     "status": "error"},
)


def test_local_log_fields_all_survive_the_allowlist():
    for fields in LOCAL_EVENTS:
        clean, dropped = _sanitize(dict(fields))
        assert dropped == 0, (fields["event"], sorted(set(fields) - ALLOWED_FIELDS))
        assert clean == fields


def test_content_shaped_names_are_still_refused():
    """The allowlist stays a guard, not a rubber stamp."""
    for name in ("text", "transcript", "pcm", "audio", "token", "secret"):
        _clean, dropped = _sanitize({"event": "probe", name: "value"})
        assert dropped == 1, name
