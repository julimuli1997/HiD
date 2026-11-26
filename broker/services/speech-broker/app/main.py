"""Speech broker application factory.

Wiring only: settings -> secrets -> providers -> auth -> routes. The factory
refuses to build an app it cannot run safely (missing ``BROKER_MODE``, cloud mode
without a token key or with fakes enabled), so a misconfigured container crashes
at startup instead of serving unauthenticated or silently-degraded traffic.
"""

from __future__ import annotations

import base64
import logging
from dataclasses import dataclass
from typing import Any

from fastapi import FastAPI, Request, WebSocket
from fastapi.exceptions import RequestValidationError
from starlette.responses import JSONResponse

from . import api
from .auth import AuthService, TokenMinter, build_auth_store, build_verifier
from .config import ConfigError, Settings, settings_from_env
from .errors import BrokerError
from .limits import Limiters
from .obs import configure_logging, log_event
from .providers.registry import Providers, build_providers
from .secrets import SecretResolver
from .ws import ConversationSocket

logger = logging.getLogger("speech_broker.main")

VERSION = "1.0.0"

#: Largest request body accepted on any REST route (the typed-translation path
#: carries <= 4000 characters of text, so this is ~8x headroom).
#:
#: The body is parsed *before* the bearer is checked, so an unbounded body is an
#: unauthenticated memory amplifier on a 7 GiB host. A ``Transfer-Encoding:
#: chunked`` body has no length to check, so it is refused before buffering rather
#: than read to completion. The answer reuses the stable ``request.invalid`` code:
#: the error registry is closed and adding "request.too_large" would be invisible to
#: the shipped client.
MAX_REQUEST_BODY_BYTES: int = 32 * 1024
_BODY_METHODS: frozenset[str] = frozenset({"POST", "PUT", "PATCH"})


def _rejects_body(method: str, content_length: str | None) -> bool:
    """True when this request body must be refused before it is read."""
    if method.upper() not in _BODY_METHODS:
        return False
    if content_length is None:
        return True                     # chunked/unknown: no bound we can enforce
    try:
        length = int(content_length)
    except ValueError:
        return True
    return length < 0 or length > MAX_REQUEST_BODY_BYTES


@dataclass(frozen=True, slots=True)
class AppState:
    settings: Settings
    providers: Providers
    auth: AuthService
    limiters: Limiters


def _token_key(settings: Settings, resolver: SecretResolver) -> bytes:
    if settings.token_key:
        return settings.token_key
    raw = resolver.token_key()
    if not raw:
        raise ConfigError("cloud mode needs a broker token key in Key Vault "
                          "(secret 'speech-broker-token-key') or BROKER_TOKEN_KEY_B64")
    try:
        key = base64.b64decode(raw, validate=False)
    except Exception as exc:  # pragma: no cover - defensive
        raise ConfigError("broker token key is not valid base64") from exc
    if len(key) < 32:
        raise ConfigError("broker token key must be >= 32 bytes")
    return key


def create_app(settings: Settings | None = None, *,
               providers: Providers | None = None) -> FastAPI:
    settings = settings or settings_from_env()
    configure_logging()

    resolver = SecretResolver(settings)
    if settings.is_fixture:
        providers = providers or build_providers(settings)
    else:
        keys = resolver.provider_keys()
        providers = providers or build_providers(settings, speech_key=keys.speech,
                                                 translator_key=keys.translator)

    auth = AuthService(settings, build_auth_store(settings), build_verifier(settings),
                       TokenMinter(_token_key(settings, resolver), mode=settings.mode,
                                   ttl_s=600))
    state = AppState(settings=settings, providers=providers, auth=auth,
                     limiters=Limiters(settings.limits))

    app = FastAPI(title="speech-broker", version=VERSION, docs_url=None,
                  redoc_url=None, openapi_url=None, redirect_slashes=False)
    app.state.broker = state

    app.include_router(api.router)

    @app.websocket("/v1/conversation")
    async def conversation(websocket: WebSocket) -> None:  # pragma: no cover - exercised via tests
        socket_state: AppState = websocket.app.state.broker
        await ConversationSocket(
            websocket,
            settings=socket_state.settings,
            providers=socket_state.providers,
            auth=socket_state.auth,
            limiters=socket_state.limiters,
        ).run()

    @app.middleware("http")
    async def no_store(request: Request, call_next: Any):  # type: ignore[no-untyped-def]
        if _rejects_body(request.method, request.headers.get("content-length")):
            log_event(logger, "request.body_rejected", stage="protocol",
                      code="request.invalid", status="error")
            return JSONResponse(
                {"type": "error", **BrokerError("request.invalid").spec.as_event_fields()},
                status_code=422, headers={"Cache-Control": "no-store"})
        response = await call_next(request)
        response.headers.setdefault("Cache-Control", "no-store")
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("Referrer-Policy", "no-referrer")
        return response

    @app.exception_handler(BrokerError)
    async def broker_error_handler(request: Request, exc: BrokerError) -> JSONResponse:
        headers = {"Cache-Control": "no-store"}
        if exc.retry_after is not None:
            headers["Retry-After"] = str(max(1, int(round(exc.retry_after))))
        return JSONResponse({"type": "error", **exc.spec.as_event_fields()},
                            status_code=exc.spec.http or 500, headers=headers)

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request,
                                       exc: RequestValidationError) -> JSONResponse:
        # Field names and error types only: pydantic's ``input`` may hold payload.
        fields = sorted({str(err["loc"][-1]) for err in exc.errors() if err.get("loc")})
        log_event(logger, "request.invalid", stage="protocol", code="request.invalid",
                  status="error", count=len(fields))
        body = {"type": "error", **BrokerError("request.invalid").spec.as_event_fields(),
                "fields": fields}
        return JSONResponse(body, status_code=422, headers={"Cache-Control": "no-store"})

    @app.exception_handler(Exception)
    async def unhandled_error_handler(request: Request, exc: Exception) -> JSONResponse:
        log_event(logger, "internal.error", stage="internal", code="internal.error",
                  status="error", route=request.url.path[:64])
        return JSONResponse({"type": "error", **BrokerError("internal.error").spec.as_event_fields()},
                            status_code=500, headers={"Cache-Control": "no-store"})

    log_event(logger, "app.started", mode=settings.mode, region=settings.region,
              build=settings.build, version=VERSION)
    if settings.local_enabled:
        # Named honestly at startup: this deployment runs on-device engines and the
        # legacy cloud keys, if any, are inert. Only a count is logged -- never a
        # value -- so the old credentials can be removed deliberately, not blindly.
        log_event(logger, "provider.local_stack", stage="provider", status="ok",
                  count=settings.legacy_provider_key_count)
    return app


app = None  # populated by `uvicorn app.main:create_app --factory`
