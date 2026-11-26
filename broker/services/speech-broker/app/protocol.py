"""speech-v1 wire models and event builders.

The pydantic models are the executable half of ``contracts/speech-v1.events.json``
(client control messages); the ``event_*`` builders are the executable half of
the server event schema. ``tests/test_contract_schemas.py`` validates every
event produced anywhere in the test suite against the JSON Schema, so the
builders cannot drift from the contract without a red test.
"""

from __future__ import annotations

import json
from typing import Any, Final, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, ValidationError

from . import config
from .errors import BrokerError, ErrorSpec

EVENT_VERSION: Final[int] = 1


class _Control(BaseModel):
    model_config = ConfigDict(extra="forbid")


class ClientStart(_Control):
    v: Literal[1]
    type: Literal["start"]
    turnId: UUID
    seq: int = Field(ge=1)
    direction: Literal["hu-de", "de-hu"]
    sampleRate: Literal[16000]
    format: Literal["pcm_s16le"]
    channels: Literal[1]


class ClientEnd(_Control):
    v: Literal[1]
    type: Literal["end"]
    turnId: UUID
    seq: int = Field(ge=2)
    reason: Literal["stop", "vad"]


class ClientCancel(_Control):
    v: Literal[1]
    type: Literal["cancel"]
    turnId: UUID
    seq: int = Field(ge=2)
    reason: Literal["user", "direction_change", "background", "route_change", "overflow"]


ClientMessage = ClientStart | ClientEnd | ClientCancel

_MSG_TYPES: Final[dict[str, type[_Control]]] = {
    "start": ClientStart,
    "end": ClientEnd,
    "cancel": ClientCancel,
}


def parse_client_message(raw: str) -> ClientMessage:
    """Parse one text frame into a validated control message.

    ``ws.bad_json`` for malformed JSON, ``ws.protocol_violation`` for anything
    that is valid JSON but not a speech-v1 control message.
    """
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise BrokerError("ws.bad_json") from exc
    if not isinstance(payload, dict):
        raise BrokerError("ws.protocol_violation", detail="frame_not_object")
    kind = payload.get("type")
    model = _MSG_TYPES.get(kind) if isinstance(kind, str) else None
    if model is None:
        raise BrokerError("ws.protocol_violation", detail="unknown_type")
    try:
        return model.model_validate(payload)  # type: ignore[return-value]
    except ValidationError as exc:
        # Field names only: never echo the offending values (they may be payload).
        raise BrokerError("ws.protocol_violation",
                          detail="invalid:" + ",".join(sorted(
                              str(err["loc"][0]) for err in exc.errors() if err["loc"]))) from exc


def locales_for(direction: str) -> tuple[str, str]:
    try:
        return config.SOURCE_LOCALES[direction]
    except KeyError as exc:  # pragma: no cover - guarded by the model
        raise BrokerError("ws.protocol_violation", detail="direction") from exc


# --------------------------------------------------------------------------- #
# Server events
# --------------------------------------------------------------------------- #
def event_ready(*, turn_id: UUID, seq: int, direction: str, provider_mode: str,
                asr_final_deadline_ms: int | None = None,
                mt_deadline_ms: int | None = None) -> dict[str, Any]:
    """``ready`` frame.

    The two deadlines are the *enforced* ones: the turn machine passes its own
    ``Budgets`` so the advertised number cannot drift from the enforced one (and
    ``/v1/healthz.deadlinesMs`` reads the same object). The defaults exist only so
    a builder call without a turn (contract tests, documentation) still produces a
    schema-valid frame.
    """
    source, target = locales_for(direction)
    defaults = config.Budgets()
    return {
        "v": EVENT_VERSION,
        "type": "ready",
        "turnId": str(turn_id),
        "seq": seq,
        "direction": direction,
        "sourceLocale": source,
        "targetLocale": target,
        "frameBytes": config.FRAME_BYTES,
        "pcmCapBytes": config.PCM_CAP_BYTES,
        "asrFinalDeadlineMs": (asr_final_deadline_ms if asr_final_deadline_ms is not None
                               else int(defaults.asr_final_deadline_s * 1000)),
        "mtDeadlineMs": (mt_deadline_ms if mt_deadline_ms is not None
                         else int(defaults.mt_deadline_s * 1000)),
        "providerMode": provider_mode,
    }


def event_asr_partial(*, turn_id: UUID, seq: int, text: str, segment_index: int) -> dict[str, Any]:
    return {
        "v": EVENT_VERSION,
        "type": "asr.partial",
        "turnId": str(turn_id),
        "seq": seq,
        "text": text,
        "segmentIndex": segment_index,
        "mutable": True,
    }


def event_asr_final(*, turn_id: UUID, seq: int, text: str, source_locale: str,
                    segment_count: int, asr_latency_ms: int) -> dict[str, Any]:
    return {
        "v": EVENT_VERSION,
        "type": "asr.final",
        "turnId": str(turn_id),
        "seq": seq,
        "text": text,
        "sourceLocale": source_locale,
        "segmentCount": segment_count,
        "asrLatencyMs": asr_latency_ms,
    }


def event_mt_final(*, turn_id: UUID, seq: int, text: str, source_locale: str,
                   target_locale: str, engine: str, mt_latency_ms: int,
                   attempts: int) -> dict[str, Any]:
    return {
        "v": EVENT_VERSION,
        "type": "mt.final",
        "turnId": str(turn_id),
        "seq": seq,
        "text": text,
        "sourceLocale": source_locale,
        "targetLocale": target_locale,
        "engine": engine,
        "mtLatencyMs": mt_latency_ms,
        "mtAttempts": attempts,
    }


def event_error(*, seq: int, spec: ErrorSpec, turn_id: UUID | None) -> dict[str, Any]:
    return {
        "v": EVENT_VERSION,
        "type": "error",
        "turnId": str(turn_id) if turn_id is not None else None,
        "seq": seq,
        **spec.as_event_fields(),
    }


class SeqCounter:
    """Monotonic per-connection server sequence, starting at 1."""

    __slots__ = ("_next",)

    def __init__(self) -> None:
        self._next = 1

    def take(self) -> int:
        value = self._next
        self._next += 1
        return value
