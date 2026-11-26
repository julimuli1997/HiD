"""One turn of the conversation: audio in, exactly one final out.

Invariants enforced here (each has a test):

* **one active turn** -- a second ``start`` while a turn is live is refused;
* **ordered PCM only** -- binary frames must be exactly 640 bytes and the turn
  is capped at 640000 bytes (20 s) *including* the client's pre-roll;
* **partials are display-only** -- ``asr.partial`` events are emitted from a
  mutable stream and are never used as MT input;
* **one logical final** -- at ``end`` the confirmed segments are joined in audio
  order into exactly one ``asr.final``, then exactly one ``mt.final``;
* **fencing** -- every provider callback carries the turn epoch; callbacks that
  arrive after cancel/finish are dropped and counted, never emitted;
* **deadlines** -- 1.5 s for the ASR final at ``end``, 1.0 s for MT with at most
  one 200 ms transient retry *inside* that deadline;
* **no payload logging** -- only counts, codes and durations are logged.
"""

from __future__ import annotations

import asyncio
import logging
import threading
import time
import uuid
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from typing import Any, Final

from .config import FRAME_BYTES, PCM_CAP_BYTES, Budgets
from .errors import BrokerError, spec
from .mt import MTRunner
from .obs import log_event
from .protocol import (event_asr_final, event_asr_partial, event_error, event_mt_final,
                       event_ready, locales_for)
from .providers.base import ASRSession, ProviderError
from .providers.registry import Providers

logger = logging.getLogger("speech_broker.turns")

EmitFn = Callable[[Callable[[int], dict[str, Any]]], Awaitable[None]]

ARMED: Final[str] = "armed"
STREAMING: Final[str] = "streaming"
FINALIZING: Final[str] = "finalizing"
FINISHED: Final[str] = "finished"
CANCELLED: Final[str] = "cancelled"
FAILED: Final[str] = "failed"

_TERMINAL: Final[frozenset[str]] = frozenset({FINISHED, CANCELLED, FAILED})
TERMINAL_STATES: Final[frozenset[str]] = _TERMINAL


def normalize_transcript(segments: list[str]) -> str:
    """Join confirmed segments in audio order into one logical final."""
    return " ".join(" ".join(segments).split())


@dataclass
class TurnStats:
    frames: int = 0
    pcm_bytes: int = 0
    partials: int = 0
    segments: int = 0
    stale_callbacks: int = 0
    asr_ms: int = 0
    mt_ms: int = 0
    mt_attempts: int = 0
    outcome: str = ""
    code: str = ""

    def as_log_fields(self) -> dict[str, Any]:
        return {
            "frames": self.frames,
            "pcm_bytes": self.pcm_bytes,
            "partials": self.partials,
            "segments": self.segments,
            "dropped": self.stale_callbacks,
            "asr_ms": self.asr_ms,
            "mt_ms": self.mt_ms,
            "attempts": self.mt_attempts,
            "outcome": self.outcome,
            "code": self.code or "ok",
        }


@dataclass
class Turn:
    """A single manual-direction turn on one authenticated connection."""

    turn_id: uuid.UUID
    direction: str
    providers: Providers
    budgets: Budgets
    emit: EmitFn
    stats: TurnStats = field(default_factory=TurnStats)
    epoch: int = 0
    state: str = ARMED
    segments: list[str] = field(default_factory=list)
    _session: ASRSession | None = None
    _lock: threading.Lock = field(default_factory=threading.Lock, repr=False)
    _partials: asyncio.Queue | None = field(default=None, repr=False)
    _drain_task: asyncio.Task | None = field(default=None, repr=False)
    _loop: asyncio.AbstractEventLoop | None = field(default=None, repr=False)

    def __post_init__(self) -> None:
        self._mt = MTRunner(self.providers.mt, self.budgets)

    # ------------------------------------------------------------------ #
    # lifecycle
    # ------------------------------------------------------------------ #
    @property
    def source_locale(self) -> str:
        return locales_for(self.direction)[0]

    @property
    def target_locale(self) -> str:
        return locales_for(self.direction)[1]

    async def start(self) -> None:
        self._loop = asyncio.get_running_loop()
        self._partials = asyncio.Queue()
        self.epoch += 1
        self.state = ARMED
        await self._emit(lambda seq: event_ready(
            turn_id=self.turn_id, seq=seq, direction=self.direction,
            provider_mode=self.providers.mode,
            asr_final_deadline_ms=int(self.budgets.asr_final_deadline_s * 1000),
            mt_deadline_ms=int(self.budgets.mt_deadline_s * 1000)))
        epoch = self.epoch
        try:
            self._session = await asyncio.wait_for(
                self.providers.asr.open(
                    source_locale=self.source_locale,
                    on_partial=lambda text, index: self._on_partial(epoch, text, index),
                    on_segment=lambda text: self._on_segment(epoch, text)),
                timeout=self.budgets.start_deadline_s)
        except (asyncio.TimeoutError, TimeoutError):
            await self._fail("asr.timeout")
            return
        except ProviderError as exc:
            await self._fail(exc.code)
            return
        except BrokerError as exc:
            await self._fail(exc.code)
            return
        self.state = STREAMING
        self._drain_task = asyncio.create_task(self._drain_partials())

    async def push(self, audio: bytes) -> None:
        if self.state != STREAMING:
            await self._emit(lambda seq: event_error(
                seq=seq, spec=spec("ws.turn_required"), turn_id=self.turn_id))
            return
        if len(audio) != FRAME_BYTES:
            await self._fail("pcm.bad_frame")
            return
        if self.stats.pcm_bytes + len(audio) > PCM_CAP_BYTES:
            await self._fail("pcm.overflow")
            return
        self.stats.frames += 1
        self.stats.pcm_bytes += len(audio)
        assert self._session is not None
        try:
            await self._session.push(audio)
        except ProviderError as exc:
            await self._fail(exc.code)
        except BrokerError as exc:
            await self._fail(exc.code)

    async def end(self, reason: str) -> None:
        if self.state in _TERMINAL:
            await self._emit(lambda seq: event_error(
                seq=seq, spec=spec("turn.already_finished"), turn_id=self.turn_id))
            return
        if self.state != STREAMING:
            await self._emit(lambda seq: event_error(
                seq=seq, spec=spec("turn.not_found"), turn_id=self.turn_id))
            return
        if self.stats.pcm_bytes == 0:
            await self._fail("pcm.empty")
            return
        assert self._session is not None
        self.state = FINALIZING
        deadline = self.budgets.asr_final_deadline_s
        started = time.perf_counter()
        try:
            await asyncio.wait_for(self._session.end(deadline), timeout=deadline)
        except (asyncio.TimeoutError, TimeoutError):
            await self._fail("asr.timeout")
            return
        except ProviderError as exc:
            await self._fail(exc.code)
            return
        self.stats.asr_ms = int((time.perf_counter() - started) * 1000)
        log_event(logger, "turn.endpoint_reason", reason=reason, turn=str(self.turn_id),
                  stage="asr", outcome="ok")

        with self._lock:
            segments = list(self.segments)
        text = normalize_transcript(segments)
        if not text:
            await self._fail("asr.no_speech")
            return
        self.stats.segments = len(segments)
        await self._emit(lambda seq: event_asr_final(
            turn_id=self.turn_id, seq=seq, text=text, source_locale=self.source_locale,
            segment_count=max(1, len(segments)), asr_latency_ms=self.stats.asr_ms))

        mt_started = time.perf_counter()
        try:
            result = await self._mt.translate(
                text=text, source_locale=self.source_locale,
                target_locale=self.target_locale)
        except ProviderError as exc:
            await self._fail(exc.code)
            return
        except BrokerError as exc:
            await self._fail(exc.code)
            return
        self.stats.mt_ms = int((time.perf_counter() - mt_started) * 1000)
        self.stats.mt_attempts = result.attempts
        await self._emit(lambda seq: event_mt_final(
            turn_id=self.turn_id, seq=seq, text=result.text, source_locale=self.source_locale,
            target_locale=self.target_locale, engine=result.engine,
            mt_latency_ms=result.latency_ms, attempts=result.attempts))
        self.stats.outcome = FINISHED
        await self._finish(FINISHED)

    async def cancel(self, reason: str) -> None:
        if self.state == FINISHED:
            await self._emit(lambda seq: event_error(
                seq=seq, spec=spec("turn.already_finished"), turn_id=self.turn_id))
            return
        if self.state == CANCELLED:
            return
        self.state = CANCELLED
        self.stats.outcome = CANCELLED
        self.stats.code = "turn.cancelled"
        self.epoch += 1  # fence every in-flight callback
        await self._emit(lambda seq: event_error(
            seq=seq, spec=spec("turn.cancelled"), turn_id=self.turn_id))
        log_event(logger, "turn.cancelled", turn=str(self.turn_id), stage="turn",
                  reason=reason, dropped=self.stats.stale_callbacks, outcome=CANCELLED)
        await self._stop_session()

    async def aclose(self) -> None:
        """Connection teardown: stop providers without emitting (socket is gone)."""
        self.epoch += 1
        self.state = CANCELLED
        await self._stop_session()

    # ------------------------------------------------------------------ #
    # provider callbacks (may run on SDK threads) -> fenced
    # ------------------------------------------------------------------ #
    def _on_partial(self, epoch: int, text: str, index: int) -> None:
        with self._lock:
            if epoch != self.epoch or self.state not in (ARMED, STREAMING):
                self.stats.stale_callbacks += 1
                return
            self.stats.partials += 1
        queue = self._partials
        loop = self._loop
        if queue is None or loop is None:
            return
        try:
            loop.call_soon_threadsafe(queue.put_nowait, (epoch, text, index))
        except RuntimeError:  # pragma: no cover - loop already closed
            pass

    def _on_segment(self, epoch: int, text: str) -> None:
        with self._lock:
            if epoch != self.epoch or self.state not in (ARMED, STREAMING, FINALIZING):
                self.stats.stale_callbacks += 1
                return
            if text.strip():
                self.segments.append(text.strip())

    async def _drain_partials(self) -> None:
        queue = self._partials
        assert queue is not None
        try:
            while True:
                epoch, text, index = await queue.get()
                if epoch != self.epoch or self.state not in (ARMED, STREAMING):
                    self.stats.stale_callbacks += 1
                    continue
                await self._emit(lambda seq, t=text, i=index: event_asr_partial(
                    turn_id=self.turn_id, seq=seq, text=t, segment_index=i))
        except asyncio.CancelledError:  # pragma: no cover - normal shutdown path
            raise

    # ------------------------------------------------------------------ #
    # internals
    # ------------------------------------------------------------------ #
    async def _emit(self, build: Callable[[int], dict[str, Any]]) -> None:
        await self.emit(build)

    async def _fail(self, code: str) -> None:
        if self.state in _TERMINAL:
            return
        self.state = FAILED
        self.stats.outcome = FAILED
        self.stats.code = code
        self.epoch += 1
        await self._emit(lambda seq: event_error(seq=seq, spec=spec(code),
                                                turn_id=self.turn_id))
        log_event(logger, "turn.failed", turn=str(self.turn_id), stage=spec(code).stage,
                  **self.stats.as_log_fields())
        await self._stop_session()

    async def _finish(self, state: str) -> None:
        self.state = state
        self.epoch += 1
        await self._stop_session()
        log_event(logger, "turn.finished", turn=str(self.turn_id), stage="turn",
                  **self.stats.as_log_fields())

    async def _stop_session(self) -> None:
        if self._drain_task is not None:
            self._drain_task.cancel()
            try:
                await self._drain_task
            except asyncio.CancelledError:
                pass
            except Exception:  # drain is best effort; never mask the turn outcome
                log_event(logger, "turn.drain_failed", stage="turn", status="error")
            self._drain_task = None
        session, self._session = self._session, None
        if session is not None:
            try:
                await session.cancel()
            except Exception:  # pragma: no cover - provider teardown must not raise
                log_event(logger, "asr.teardown_failed", stage="asr",
                          code="asr.provider_unavailable", status="error")


__all__ = ["Turn", "TurnStats", "normalize_transcript", "ARMED", "STREAMING", "FINALIZING",
           "FINISHED", "CANCELLED", "FAILED", "TERMINAL_STATES"]
