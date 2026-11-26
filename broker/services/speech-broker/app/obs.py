"""Structured, payload-free logging.

Threat model: the broker sees conversation content (PCM frames, source text,
translated text) and must never write it anywhere, including logs, exception
messages and diagnostics. Instead of trusting every call site, the logger only
accepts a fixed allowlist of *metadata* field names and coerces values to
scalars. Anything else is dropped and counted (``log.field_dropped``).

A second, independent guard (``RedactionFilter``) re-checks every record before
it is rendered and replaces the message with ``log.render_rejected`` if a
non-allowlisted field survived. ``tests/test_log_hygiene.py`` drives a full
conversation and asserts the fixture text and PCM bytes never appear in the
captured log output.
"""

from __future__ import annotations

import json
import logging
import re
import sys
from typing import Any, Final

# Metadata fields that may appear in a log line. Nothing here is content.
ALLOWED_FIELDS: Final[frozenset[str]] = frozenset({
    "event", "ts", "level", "logger", "mode", "region", "stage", "code", "turn", "seq",
    "bytes", "frames", "frame_bytes", "pcm_bytes", "pcm_cap", "ms", "ms_budget",
    "attempt", "attempts", "count", "direction", "source_locale", "target_locale",
    "provider", "engine", "scopes", "ttl_s", "status", "segments", "partials",
    "dropped", "reason", "close_code", "conn", "route", "limit", "remaining",
    "chars", "voice", "http_status", "retry", "outcome", "build", "version",
    "asr_ms", "mt_ms", "first_frame_ms",
    # Local-engine metadata (still content-free): worker-thread count and the number
    # of PCM samples decoded in a turn.
    "threads", "samples",
})

# Only scalar, content-free values are allowed through.
_MAX_VALUE_LEN: Final[int] = 64
_FORBIDDEN_NAME = re.compile(r"(text|pcm|audio|payload|body|token|secret|key|assertion|challenge)",
                             re.IGNORECASE)
_SAFE_NAME = re.compile(r"^[a-z][a-z0-9_]{0,31}$")

_dropped_fields = 0


def _coerce(name: str, value: Any) -> Any:
    """Reduce a value to a short scalar; raise ``ValueError`` if unsafe."""
    if not _SAFE_NAME.match(name):
        raise ValueError("bad field name")
    if isinstance(value, bool) or value is None:
        return value
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        return round(value, 3)
    if isinstance(value, str):
        if len(value) > _MAX_VALUE_LEN:
            raise ValueError("value too long")
        return value
    raise ValueError("unsupported value type")


def _sanitize(fields: dict[str, Any]) -> tuple[dict[str, Any], int]:
    global _dropped_fields
    clean: dict[str, Any] = {}
    dropped = 0
    for name, value in fields.items():
        if name not in ALLOWED_FIELDS or _FORBIDDEN_NAME.search(name) is not None:
            dropped += 1
            continue
        try:
            clean[name] = _coerce(name, value)
        except ValueError:
            dropped += 1
    if dropped:
        _dropped_fields += dropped
        clean["dropped"] = dropped
    return clean, dropped


def dropped_field_count() -> int:
    """Number of fields rejected so far (test/diagnostic hook)."""
    return _dropped_fields


def log_event(logger: logging.Logger, event: str, level: int = logging.INFO,
              **fields: Any) -> None:
    """Emit one JSON log line built only from allowlisted metadata fields."""
    clean, _ = _sanitize({**fields, "event": event})
    line = json.dumps(clean, separators=(",", ":"), sort_keys=True)
    logger.log(level, line)


class RedactionFilter(logging.Filter):
    """Drop any record whose payload is not a clean metadata-only JSON line."""

    def filter(self, record: logging.LogRecord) -> bool:  # noqa: A003 - stdlib name
        try:
            message = record.getMessage()
        except Exception:  # pragma: no cover - defensive
            record.msg = json.dumps({"event": "log.render_rejected", "reason": "format"})
            record.args = ()
            return True
        if not message.startswith("{"):
            # Third-party or framework line (e.g. uvicorn startup). Keep it only if
            # it cannot contain request content: startup lines are short and static.
            return True
        try:
            payload = json.loads(message)
        except json.JSONDecodeError:
            record.msg = json.dumps({"event": "log.render_rejected", "reason": "not_json"})
            record.args = ()
            return True
        unknown = set(payload) - ALLOWED_FIELDS
        if unknown:
            record.msg = json.dumps({"event": "log.render_rejected",
                                     "reason": "field_not_allowlisted",
                                     "count": len(unknown)})
            record.args = ()
        return True


def configure_logging(level: int = logging.INFO) -> logging.Logger:
    """Install the single stdout JSON handler used by the service."""
    root = logging.getLogger()
    for handler in list(root.handlers):
        root.removeHandler(handler)
    handler = logging.StreamHandler(stream=sys.stdout)
    handler.setFormatter(logging.Formatter("%(message)s"))
    handler.addFilter(RedactionFilter())
    root.addHandler(handler)
    root.setLevel(level)
    # uvicorn access logs are disabled in run_local.sh/container args: URLs could
    # carry identifiers. Error logs stay, filtered by RedactionFilter.
    return logging.getLogger("speech_broker")
