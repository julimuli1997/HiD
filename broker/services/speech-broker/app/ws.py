"""``WSS /v1/conversation`` handler.

Authentication happens *before* the socket is accepted: a missing, malformed or
expired token is answered with an HTTP 403 + JSON error body (no upgrade), so an
unauthenticated peer never reaches the turn machinery. Scopes, per-install
connection ceilings and per-install rate limits are checked in the same place.

The handler is deliberately thin: it validates envelopes, enforces sequence
monotonicity and turn id reuse, and delegates everything about a turn to
``app.turns.Turn``.
"""

from __future__ import annotations

import asyncio
import json
import logging
import uuid
from typing import Any, Callable

from fastapi import WebSocket
from starlette.responses import JSONResponse

from .auth import AuthService, TokenClaims, bearer_token
from .config import Settings
from .errors import BrokerError, ErrorSpec, spec
from .limits import Limiters
from .obs import log_event
from .protocol import (ClientCancel, ClientEnd, ClientStart, SeqCounter, event_error,
                       parse_client_message)
from .providers.registry import Providers
from .turns import TERMINAL_STATES, Turn

logger = logging.getLogger("speech_broker.ws")


class ConversationSocket:
    def __init__(self, websocket: WebSocket, *, settings: Settings, providers: Providers,
                 auth: AuthService, limiters: Limiters) -> None:
        self._ws = websocket
        self._settings = settings
        self._providers = providers
        self._auth = auth
        self._limiters = limiters
        self._seq = SeqCounter()
        self._send_lock: asyncio.Lock | None = None
        self._turn: Turn | None = None
        self._used_turns: set[uuid.UUID] = set()
        self._client_seq = 0
        self._slot_held = False
        self._claims: TokenClaims | None = None

    # ------------------------------------------------------------------ #
    async def run(self) -> None:
        try:
            claims = self._auth.verify_token(
                bearer_token(self._ws.headers.get("authorization")))
            claims.require("conversation")
        except BrokerError as exc:
            await self._deny(exc.spec)
            return
        self._claims = claims
        if not self._limiters.open_connection(claims.install_id):
            await self._deny(spec("limit.concurrency"))
            return
        await self._ws.accept()
        self._send_lock = asyncio.Lock()
        log_event(logger, "ws.connected", stage="protocol", mode=self._settings.mode,
                  scopes=",".join(sorted(claims.scopes)))
        try:
            await self._receive_loop()
        except Exception:
            # Never leak a stack trace or payload: log a code, then let the
            # server close the socket.
            log_event(logger, "ws.internal_error", stage="internal", code="internal.error",
                      status="error")
            try:
                await self._ws.close(code=1011)
            except Exception:  # pragma: no cover - socket already gone
                pass
        finally:
            await self._teardown()

    # ------------------------------------------------------------------ #
    async def _deny(self, error_spec: ErrorSpec) -> None:
        body = {"type": "error", **error_spec.as_event_fields()}
        response = JSONResponse(body, status_code=error_spec.http or 403)
        try:
            await self._ws.send_denial_response(response)
        except Exception:  # pragma: no cover - server without denial support
            await self._ws.close(code=error_spec.ws_close or 4401)

    # ------------------------------------------------------------------ #
    async def _receive_loop(self) -> None:
        assert self._claims is not None
        while True:
            message = await self._ws.receive()
            if message["type"] == "websocket.disconnect":
                return
            if message.get("text") is not None:
                if not await self._handle_text(message["text"]):
                    return
                continue
            data = message.get("bytes")
            if data is not None:
                await self._handle_audio(data)
                self._release_if_terminal()

    async def _handle_text(self, raw: str) -> bool:
        """Return ``False`` to close the connection."""
        try:
            msg = parse_client_message(raw)
        except BrokerError as exc:
            await self._emit_error(exc.spec, None)
            if exc.spec.ws_close is not None:
                await self._close(exc.spec.ws_close)
                return False
            return True
        if msg.seq <= self._client_seq:
            await self._emit_error(spec("ws.bad_seq"), msg.turnId)
            return True
        self._client_seq = msg.seq
        if isinstance(msg, ClientStart):
            await self._on_start(msg)
        elif isinstance(msg, ClientEnd):
            await self._on_end(msg)
        elif isinstance(msg, ClientCancel):
            await self._on_cancel(msg)
        self._release_if_terminal()
        return True

    # ------------------------------------------------------------------ #
    async def _on_start(self, msg: ClientStart) -> None:
        assert self._claims is not None
        if msg.turnId in self._used_turns:
            await self._emit_error(spec("ws.protocol_violation"), msg.turnId)
            return
        if self._turn is not None and self._turn.state not in TERMINAL_STATES:
            await self._emit_error(spec("turn.in_progress"), msg.turnId)
            return
        allowed, retry_after = self._limiters.allow_turn_start(self._claims.install_id)
        if not allowed:
            await self._emit_error(spec("limit.rate"), msg.turnId)
            log_event(logger, "ws.turn_rate_limited", stage="limit", code="limit.rate",
                      retry=round(retry_after, 3))
            return
        if not self._limiters.acquire_turn():
            await self._emit_error(spec("limit.concurrency"), msg.turnId)
            return
        self._slot_held = True
        self._used_turns.add(msg.turnId)
        self._turn = Turn(turn_id=msg.turnId, direction=msg.direction,
                          providers=self._providers, budgets=self._settings.budgets,
                          emit=self._emit)
        log_event(logger, "ws.turn_started", stage="turn", turn=str(msg.turnId),
                  direction=msg.direction, mode=self._settings.mode)
        await self._turn.start()

    async def _on_end(self, msg: ClientEnd) -> None:
        if self._turn is None or self._turn.turn_id != msg.turnId:
            await self._emit_error(spec("turn.not_found"), msg.turnId)
            return
        await self._turn.end(msg.reason)

    async def _on_cancel(self, msg: ClientCancel) -> None:
        if self._turn is None or self._turn.turn_id != msg.turnId:
            await self._emit_error(spec("turn.not_found"), msg.turnId)
            return
        await self._turn.cancel(msg.reason)

    async def _handle_audio(self, data: bytes) -> None:
        if self._turn is None:
            await self._emit_error(spec("ws.turn_required"), None)
            return
        await self._turn.push(data)

    # ------------------------------------------------------------------ #
    async def _emit(self, build: Callable[[int], dict[str, Any]]) -> None:
        assert self._send_lock is not None
        async with self._send_lock:
            payload = build(self._seq.take())
            await self._ws.send_text(json.dumps(payload, separators=(",", ":"),
                                                ensure_ascii=False))

    async def _emit_error(self, error_spec: ErrorSpec, turn_id: uuid.UUID | None) -> None:
        await self._emit(lambda seq: event_error(seq=seq, spec=error_spec, turn_id=turn_id))

    async def _close(self, code: int) -> None:
        try:
            await self._ws.close(code=code)
        except Exception:  # pragma: no cover - socket already gone
            pass

    def _release_if_terminal(self) -> None:
        if self._turn is not None and self._turn.state in TERMINAL_STATES and self._slot_held:
            self._limiters.release_turn()
            self._slot_held = False

    async def _teardown(self) -> None:
        if self._turn is not None:
            if self._turn.state not in TERMINAL_STATES:
                await self._turn.aclose()
            self._turn = None
        if self._slot_held:
            self._limiters.release_turn()
            self._slot_held = False
        if self._claims is not None:
            self._limiters.close_connection(self._claims.install_id)
        log_event(logger, "ws.closed", stage="protocol", status="ok")
