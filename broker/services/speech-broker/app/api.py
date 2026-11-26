"""REST surface: session, typed translation, fallback synthesis, health.

Every credential-bearing request carries ``Authorization: Bearer <scoped token>``
and is checked against the scope it needs. Error bodies are the stable speech-v1
error shape; no response ever echoes request content back in an error.
"""

from __future__ import annotations

import asyncio
import logging
import time
import uuid
from datetime import datetime, timezone
from typing import Annotated, Any, Literal

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict, Field

from .auth import Proof, TokenClaims, bearer_token
from .config import VOICES
from .errors import BrokerError
from .mt import MTRunner
from .obs import log_event
from .providers.base import ProviderError, supported_pair

logger = logging.getLogger("speech_broker.api")

router = APIRouter()


# --------------------------------------------------------------------------- #
# Request models
# --------------------------------------------------------------------------- #
class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class ChallengeRequest(_Strict):
    installId: str = Field(min_length=8, max_length=128, pattern=r"^[A-Za-z0-9._:-]+$")
    appVersion: str = Field(min_length=1, max_length=32)
    bundleId: str = Field(min_length=3, max_length=128)
    platform: Literal["ios"] = "ios"


class ProofModel(_Strict):
    kind: Literal["attest", "assertion"]
    keyId: str = Field(min_length=16, max_length=128)
    payloadB64: str = Field(min_length=8, max_length=20000)
    publicKeyB64: str | None = Field(default=None, max_length=4000)


class SessionRequest(_Strict):
    installId: str = Field(min_length=8, max_length=128, pattern=r"^[A-Za-z0-9._:-]+$")
    challenge: str = Field(min_length=16, max_length=128)
    proof: ProofModel


class TranslateRequest(_Strict):
    sourceLocale: Literal["hu-HU", "de-DE"]
    targetLocale: Literal["hu-HU", "de-DE"]
    text: str = Field(min_length=1, max_length=4000)
    requestId: str | None = Field(default=None, max_length=64)


class SynthesizeRequest(_Strict):
    locale: Literal["hu-HU", "de-DE"]
    text: str = Field(min_length=1, max_length=4000)
    requestId: str | None = Field(default=None, max_length=64)


# --------------------------------------------------------------------------- #
# Dependencies
# --------------------------------------------------------------------------- #
def _state(request: Request) -> Any:
    return request.app.state.broker


def _refuse_session_minting(state: Any) -> None:
    """Personal mode has no App Attest exchange, so token minting is closed.

    Answering here (instead of letting the challenge flow start and fail later)
    keeps the failure honest and cheap: the app never calls these endpoints, and
    a caller that does gets a stable ``auth.attest_unavailable``.
    """
    if state.settings.is_personal:
        raise BrokerError("auth.attest_unavailable", detail="personal_bearer_only")


def require_scope(request: Request, scope: str) -> TokenClaims:
    state = _state(request)
    claims = state.auth.verify_token(bearer_token(request.headers.get("authorization")))
    claims.require(scope)
    return claims


def conversation_claims(request: Request) -> TokenClaims:
    return require_scope(request, "conversation")


def translate_claims(request: Request) -> TokenClaims:
    return require_scope(request, "translate")


def synthesize_claims(request: Request) -> TokenClaims:
    return require_scope(request, "synthesize")


Claims = Annotated[TokenClaims, Depends(translate_claims)]


# --------------------------------------------------------------------------- #
# Endpoints
# --------------------------------------------------------------------------- #
@router.get("/v1/healthz")
async def healthz(request: Request) -> dict[str, Any]:
    state = _state(request)
    settings = state.settings
    if settings.is_personal:
        # No App Attest in this deployment: say so instead of reporting a gate
        # that will never be opened.
        attest = "not_used"
    else:
        attest = "provisioned" if (settings.app_attest and settings.app_attest.provisioned) else "gate"
    body: dict[str, Any] = {
        "status": "ok",
        "mode": settings.mode,
        "region": settings.region,
        "build": settings.build,
        "auth": {"store": settings.auth_store_kind, "attest": attest},
        "providers": {
            "asr": state.providers.asr.name,
            "mt": state.providers.mt.name,
            "tts": state.providers.tts.name,
        },
        "deadlinesMs": {
            "asrFinal": int(settings.budgets.asr_final_deadline_s * 1000),
            "mt": int(settings.budgets.mt_deadline_s * 1000),
            "ttsFirstFrame": int(settings.budgets.tts_first_frame_deadline_s * 1000),
            "start": int(settings.budgets.start_deadline_s * 1000),
        },
        "caps": {"pcmBytes": 640000, "frameBytes": 640, "textChars": settings.limits.max_text_chars,
                 "ttsChars": settings.limits.max_tts_chars},
    }
    if settings.local_enabled:
        # Local readiness is part of the health contract: a cache that is present
        # but unusable must be visible here, not only when a turn fails.
        body["local"] = {
            "asr": _local_detail(state.providers.asr, extra={"threads": settings.local_asr_threads}),
            "mt": _local_detail(state.providers.mt,
                                extra={"threads": settings.local_mt_threads,
                                       "directions": ["hu-de", "de-hu"]}),
        }
        # Legacy cloud keys are inert in this deployment: reported as a count only,
        # never echoed and never used.
        body["legacy"] = {"providerKeysPresent": settings.legacy_provider_key_count,
                          "used": False}
    return body


def _local_detail(provider: Any, *, extra: dict[str, Any]) -> dict[str, Any]:
    return {"ready": bool(getattr(provider, "ready", False)),
            "detail": str(getattr(provider, "detail", "unknown")),
            **extra}


@router.post("/v1/session/challenge")
async def create_challenge(request: Request, body: ChallengeRequest) -> dict[str, Any]:
    state = _state(request)
    _refuse_session_minting(state)
    allowed, retry_after = state.limiters.allow_challenge(body.installId)
    if not allowed:
        raise _limited(retry_after)
    challenge = await state.auth.issue_challenge(body.installId)
    log_event(logger, "session.challenge_issued", stage="auth", ttl_s=state.auth.challenge_ttl_s,
              code="ok")
    return {
        "challenge": challenge.challenge,
        "expiresAt": _iso(challenge.expires_at),
        "ttlSeconds": state.auth.challenge_ttl_s,
    }


@router.post("/v1/session")
async def create_session(request: Request, body: SessionRequest) -> dict[str, Any]:
    state = _state(request)
    _refuse_session_minting(state)
    allowed, retry_after = state.limiters.allow_session(body.installId)
    if not allowed:
        raise _limited(retry_after)
    proof = Proof(kind=body.proof.kind, key_id=body.proof.keyId,
                  payload_b64=body.proof.payloadB64,
                  public_key_b64=body.proof.publicKeyB64)
    token, expires = await state.auth.exchange(install_id=body.installId,
                                               challenge=body.challenge, proof=proof)
    return {
        "token": token,
        "tokenType": "Bearer",
        "expiresAt": _iso(expires),
        "ttlSeconds": state.auth.token_ttl_s,
        "scopes": ["conversation", "translate", "synthesize"],
        "limits": {
            "turnStartsPerMinute": state.settings.limits.turn_starts_per_minute,
            "translatePerMinute": state.settings.limits.translate_per_minute,
            "synthesizePerMinute": state.settings.limits.synthesize_per_minute,
            "maxConcurrentTurns": state.settings.limits.max_concurrent_turns,
        },
    }


@router.post("/v1/translate")
async def translate(request: Request, body: TranslateRequest,
                    claims: Claims) -> dict[str, Any]:
    state = _state(request)
    allowed, retry_after = state.limiters.allow_translate(claims.install_id)
    if not allowed:
        raise _limited(retry_after)
    if not supported_pair(body.sourceLocale, body.targetLocale):
        raise BrokerError("mt.unsupported_pair")
    text = body.text.strip()
    if not text:
        raise BrokerError("mt.empty_text")
    if len(text) > state.settings.limits.max_text_chars:
        raise BrokerError("mt.text_too_long")
    request_id = body.requestId or str(uuid.uuid4())
    started = time.perf_counter()
    try:
        result = await MTRunner(state.providers.mt, state.settings.budgets).translate(
            text=text, source_locale=body.sourceLocale, target_locale=body.targetLocale)
    except ProviderError as exc:
        raise BrokerError(exc.code, detail=exc.detail) from exc
    latency_ms = int((time.perf_counter() - started) * 1000)
    log_event(logger, "translate.done", stage="mt", engine=result.engine, chars=len(text),
              ms=latency_ms, attempts=result.attempts, code="ok")
    return {
        "requestId": request_id,
        "sourceLocale": body.sourceLocale,
        "targetLocale": body.targetLocale,
        "text": result.text,
        "engine": result.engine,
        "latencyMs": latency_ms,
        "attempts": result.attempts,
    }


@router.post("/v1/synthesize")
async def synthesize(request: Request, body: SynthesizeRequest,
                     claims: Annotated[TokenClaims, Depends(synthesize_claims)]) -> Response:
    state = _state(request)
    allowed, retry_after = state.limiters.allow_synthesize(claims.install_id)
    if not allowed:
        raise _limited(retry_after)
    text = body.text.strip()
    if not text:
        raise BrokerError("tts.empty_text")
    if len(text) > state.settings.limits.max_tts_chars:
        raise BrokerError("tts.text_too_long")
    if not state.providers.tts_enabled:
        # No cloud voice in this deployment (ADR-003): the device speaks with its
        # own Apple voice. Closed with the existing code the client already decodes.
        raise BrokerError("tts.voice_unavailable", detail="local_no_tts")
    voice = VOICES.get(body.locale)
    if voice is None:
        raise BrokerError("tts.voice_unavailable")
    first_frame_budget = state.settings.budgets.tts_first_frame_deadline_s
    try:
        result = await asyncio.wait_for(
            state.providers.tts.synthesize(text=text, locale=body.locale,
                                          first_frame_deadline_s=first_frame_budget),
            timeout=max(first_frame_budget, state.settings.provider_timeout_s))
    except (asyncio.TimeoutError, TimeoutError) as exc:
        raise BrokerError("tts.first_frame_timeout") from exc
    except ProviderError as exc:
        raise BrokerError(exc.code, detail=exc.detail) from exc
    # Fail closed instead of delivering audio that missed the 900 ms budget.
    if result.first_frame_ms > int(first_frame_budget * 1000):
        raise BrokerError("tts.first_frame_timeout", detail="budget_exceeded")
    log_event(logger, "synthesize.done", stage="tts", engine=result.engine, voice=voice,
              bytes=len(result.pcm), first_frame_ms=result.first_frame_ms, code="ok")
    return Response(
        content=result.pcm,
        media_type="audio/L16; rate=16000; channels=1",
        headers={
            "X-Speech-Locale": body.locale,
            "X-Speech-Voice": voice,
            "X-Speech-Engine": result.engine,
            "X-Speech-Sample-Rate": "16000",
            "X-Speech-Channels": "1",
            "X-Speech-First-Frame-Ms": str(result.first_frame_ms),
            "Cache-Control": "no-store",
            "Content-Length": str(len(result.pcm)),
        },
    )


# --------------------------------------------------------------------------- #
def _limited(retry_after: float) -> BrokerError:
    error = BrokerError("limit.rate", detail="bucket")
    error.retry_after = round(float(retry_after), 3)
    return error


def _iso(epoch: int) -> str:
    return datetime.fromtimestamp(epoch, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


__all__ = ["router", "conversation_claims"]
