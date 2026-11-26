"""Stable error registry for speech-v1.

This module is the executable half of ``contracts/speech-v1.errors.json``.
``tests/test_contract_drift.py`` compares both directions (code -> spec and
spec -> code) and fails on any divergence, so the contract file and the code
can never silently disagree.

Rules enforced by review + tests:
  * codes are permanent API surface: never rename, never reuse, only add;
  * an error never carries conversation payload (no transcript, no audio);
  * ``message`` is static text from this table, never interpolated with input.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class ErrorSpec:
    code: str
    stage: str
    http: int | None
    ws_close: int | None
    retryable: bool
    message: str

    def as_event_fields(self) -> dict[str, object]:
        """Fields copied into a WSS ``error`` event (never includes payload)."""
        return {
            "code": self.code,
            "stage": self.stage,
            "message": self.message,
            "retryable": self.retryable,
        }


# code, stage, http status, ws close code, retryable, static message
_SPECS: tuple[tuple[str, str, int | None, int | None, bool, str], ...] = (
    ("auth.unauthorized", "auth", 401, 4401, False,
     "Missing, malformed or unverifiable credentials."),
    ("auth.token_invalid", "auth", 401, 4401, False,
     "Scoped token is not valid for this broker."),
    ("auth.token_expired", "auth", 401, 4401, True,
     "Scoped token expired (10 minute TTL); attest a fresh assertion."),
    ("auth.scope_denied", "auth", 403, 4403, False,
     "Token does not carry the scope required for this endpoint."),
    ("auth.challenge_invalid", "auth", 409, None, True,
     "Challenge unknown or already consumed by another attempt."),
    ("auth.challenge_expired", "auth", 410, None, True,
     "Challenge exceeded its 5 minute validity; request a new one."),
    ("auth.attest_invalid", "auth", 401, 4401, False,
     "App Attest assertion failed verification."),
    ("auth.attest_counter_replay", "auth", 401, 4401, False,
     "Assertion counter did not advance; possible replay."),
    ("auth.attest_unavailable", "auth", 503, 4402, True,
     "App Attest verification is not provisioned on this deployment (gate, not a bypass)."),
    ("auth.store_unavailable", "auth", 503, 4402, True,
     "Auth registry store is unreachable."),
    ("cloud.disabled", "provider", 503, 4402, False,
     "Cloud speech is not enabled for this deployment; uploads are refused."),
    ("cloud.not_configured", "provider", 503, 4402, False,
     "Cloud speech is enabled but provider credentials are missing (provisioning gate)."),
    ("pcm.bad_frame", "pcm", None, None, False,
     "Binary audio frame is not exactly 640 bytes of 16 kHz mono PCM16 LE."),
    ("pcm.overflow", "pcm", None, None, False,
     "Turn exceeded the 640000 byte (20 s) PCM cap; upload stopped."),
    ("pcm.empty", "pcm", None, None, False,
     "Turn ended without any accepted audio."),
    ("ws.bad_json", "protocol", None, 4400, False,
     "Text frame is not valid JSON for speech-v1."),
    ("ws.protocol_violation", "protocol", None, 4400, False,
     "Control message does not match speech-v1."),
    ("ws.bad_seq", "protocol", None, None, False,
     "Client seq is not strictly increasing for this turn."),
    ("ws.turn_required", "protocol", None, None, False,
     "Audio or end/cancel arrived without an open turn."),
    ("request.invalid", "protocol", 422, None, False,
     "Request body or query does not match speech-v1 (field names only are reported)."),
    ("turn.in_progress", "turn", None, None, True,
     "A turn is already active on this connection; cancel it first."),
    ("turn.already_finished", "turn", None, None, False,
     "Turn already produced its terminal result; duplicate end ignored."),
    ("turn.not_found", "turn", None, None, False,
     "No turn with this turnId is open."),
    ("turn.cancelled", "turn", None, None, True,
     "Turn cancelled; no final transcript or translation will be emitted for it."),
    ("asr.timeout", "asr", None, None, True,
     "No ASR final within the end-of-turn deadline (1.5 s cloud/fixture, 3 s local)."),
    ("asr.no_speech", "asr", None, None, False,
     "No recognisable speech in the turn; nothing is translated."),
    ("asr.provider_unavailable", "asr", 503, None, True,
     "Speech provider unreachable."),
    ("asr.unauthorized", "asr", 502, None, False,
     "Speech provider rejected the broker credentials."),
    ("asr.quota_exceeded", "asr", 429, None, True,
     "Speech provider throttled the broker."),
    ("asr.bad_audio", "asr", 422, None, False,
     "Speech provider rejected the audio stream."),
    ("mt.timeout", "mt", 504, None, True,
     "Translation did not complete within the 1 s deadline."),
    ("mt.provider_unavailable", "mt", 503, None, True,
     "Translator unreachable."),
    ("mt.transient_retry_exhausted", "mt", 503, None, True,
     "One transient retry (200 ms backoff) already spent inside the deadline."),
    ("mt.unauthorized", "mt", 502, None, False,
     "Translator rejected the broker credentials."),
    ("mt.quota_exceeded", "mt", 429, None, True,
     "Translator throttled the broker."),
    ("mt.unsupported_pair", "mt", 400, None, False,
     "Only hu-HU to de-DE and de-DE to hu-HU are supported."),
    ("mt.bad_request", "mt", 400, None, False,
     "Translation request is malformed."),
    ("mt.empty_text", "mt", 422, None, False,
     "Empty source text is never translated."),
    ("mt.text_too_long", "mt", 413, None, False,
     "Source text exceeds the 2000 character request cap."),
    ("tts.provider_unavailable", "tts", 503, None, True,
     "TTS provider unreachable."),
    ("tts.first_frame_timeout", "tts", 504, None, True,
     "No audio within the 900 ms first-frame deadline."),
    ("tts.unauthorized", "tts", 502, None, False,
     "TTS provider rejected the broker credentials."),
    ("tts.voice_unavailable", "tts", 422, None, False,
     "Requested voice is not available in this deployment."),
    ("tts.empty_text", "tts", 422, None, False,
     "Empty text is never synthesised."),
    ("tts.text_too_long", "tts", 413, None, False,
     "Text exceeds the 1000 character synthesis cap."),
    ("limit.rate", "limit", 429, 4429, True,
     "Rate limit exceeded; back off (Retry-After)."),
    ("limit.concurrency", "limit", 429, 4429, True,
     "Concurrency ceiling reached; one active turn per token."),
    ("internal.error", "internal", 500, 1011, True,
     "Unexpected broker failure; no payload is logged."),
)

REGISTRY: dict[str, ErrorSpec] = {
    code: ErrorSpec(code=code, stage=stage, http=http, ws_close=ws_close,
                    retryable=retryable, message=message)
    for code, stage, http, ws_close, retryable, message in _SPECS
}

assert len(REGISTRY) == len(_SPECS), "duplicate error code in registry"


class BrokerError(Exception):
    """Typed failure that maps 1:1 onto a registered stable code.

    ``detail`` is for coarse diagnostics only (a provider name, an HTTP status,
    a stage counter). Never put transcript text, audio or user identifiers here:
    it may reach logs.
    """

    __slots__ = ("spec", "detail", "retry_after")

    def __init__(self, code: str, detail: str | None = None) -> None:
        if code not in REGISTRY:
            raise ValueError(f"unregistered error code: {code}")
        self.spec = REGISTRY[code]
        self.detail = detail
        self.retry_after: float | None = None
        super().__init__(self.spec.message)

    @property
    def code(self) -> str:
        return self.spec.code

    @property
    def retryable(self) -> bool:
        return self.spec.retryable

    def __repr__(self) -> str:  # pragma: no cover - diagnostics only
        return f"BrokerError({self.spec.code!r}, detail={self.detail!r})"


def spec(code: str) -> ErrorSpec:
    return REGISTRY[code]
