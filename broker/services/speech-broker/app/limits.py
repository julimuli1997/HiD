"""Rate and concurrency limits (per install, in-process).

Azure Container Apps runs one warm replica by ADR-001, so in-process accounting
is sufficient and keeps the broker stateless for conversation content. Limits
exist to stop a single device or a retry loop from burning provider quota:

* turn starts / translations / syntheses per install per minute;
* at most ``max_concurrent_turns`` turns in flight across the instance;
* at most ``max_connections_per_token`` sockets per install.

The event loop is single-threaded, so these structures need no locking as long
as they are only touched from coroutines.
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field

from .config import Limits


class TokenBucket:
    __slots__ = ("capacity", "refill_per_s", "tokens", "updated")

    def __init__(self, capacity: int, refill_per_s: float, now: float) -> None:
        self.capacity = float(capacity)
        self.refill_per_s = refill_per_s
        self.tokens = float(capacity)
        self.updated = now

    def take(self, now: float, amount: float = 1.0) -> tuple[bool, float]:
        """Return ``(allowed, retry_after_s)``."""
        elapsed = max(0.0, now - self.updated)
        self.tokens = min(self.capacity, self.tokens + elapsed * self.refill_per_s)
        self.updated = now
        if self.tokens >= amount:
            self.tokens -= amount
            return True, 0.0
        deficit = amount - self.tokens
        return False, round(deficit / self.refill_per_s, 3)


@dataclass
class Limiters:
    limits: Limits
    clock: object = time.monotonic
    _buckets: dict[tuple[str, str], TokenBucket] = field(default_factory=dict)
    _connections: dict[str, int] = field(default_factory=dict)
    _active_turns: int = 0

    def _bucket(self, install_id: str, kind: str, capacity: int) -> TokenBucket:
        key = (install_id, kind)
        bucket = self._buckets.get(key)
        if bucket is None or bucket.capacity != float(capacity):
            bucket = TokenBucket(capacity, capacity / 60.0, self.clock())
            self._buckets[key] = bucket
        return bucket

    # -- buckets -----------------------------------------------------------
    def allow_turn_start(self, install_id: str) -> tuple[bool, float]:
        return self._bucket(install_id, "turn",
                            self.limits.turn_starts_per_minute).take(self.clock())

    def allow_translate(self, install_id: str) -> tuple[bool, float]:
        return self._bucket(install_id, "translate",
                            self.limits.translate_per_minute).take(self.clock())

    def allow_synthesize(self, install_id: str) -> tuple[bool, float]:
        return self._bucket(install_id, "synthesize",
                            self.limits.synthesize_per_minute).take(self.clock())

    def allow_challenge(self, install_id: str) -> tuple[bool, float]:
        return self._bucket(install_id, "challenge",
                            self.limits.challenge_per_minute).take(self.clock())

    def allow_session(self, install_id: str) -> tuple[bool, float]:
        return self._bucket(install_id, "session",
                            self.limits.session_per_minute).take(self.clock())

    # -- concurrency -------------------------------------------------------
    def open_connection(self, install_id: str) -> bool:
        current = self._connections.get(install_id, 0)
        if current >= self.limits.max_connections_per_token:
            return False
        self._connections[install_id] = current + 1
        return True

    def close_connection(self, install_id: str) -> None:
        current = self._connections.get(install_id, 0)
        if current <= 1:
            self._connections.pop(install_id, None)
        else:
            self._connections[install_id] = current - 1

    def acquire_turn(self) -> bool:
        if self._active_turns >= self.limits.max_concurrent_turns:
            return False
        self._active_turns += 1
        return True

    def release_turn(self) -> None:
        if self._active_turns > 0:
            self._active_turns -= 1

    @property
    def active_turns(self) -> int:
        return self._active_turns

    def snapshot(self, install_id: str) -> dict[str, int]:
        return {"connections": self._connections.get(install_id, 0),
                "active_turns": self._active_turns}


# Re-exported shape so callers do not need to know the bucket internals.
__all__ = ["Limiters", "TokenBucket"]
