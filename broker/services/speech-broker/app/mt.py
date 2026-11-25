"""MT stage: the single place that owns the 1 s translation deadline and its retry.

ADR-001 allows **one** retry, **only** for a transient connection failure, with a
200 ms backoff, and the retry must fit inside the *same* 1 s deadline. Keeping
that policy here (instead of inside the provider adapter) means:

* the cloud adapter stays a pure request/classify function,
* the fixture fakes get the same retry semantics as production,
* the policy is unit-tested once, with a stub provider, without any network.
"""

from __future__ import annotations

import asyncio
import time

from .config import Budgets
from .providers.base import MTProvider, MTResult, ProviderError, TransientConnectionError


class MTRunner:
    def __init__(self, provider: MTProvider, budgets: Budgets) -> None:
        self._provider = provider
        self._budgets = budgets

    async def translate(self, *, text: str, source_locale: str,
                        target_locale: str) -> MTResult:
        deadline = self._budgets.mt_deadline_s
        backoff = self._budgets.mt_transient_retry_backoff_s
        started = time.perf_counter()
        attempts = 0
        while True:
            attempts += 1
            remaining = deadline - (time.perf_counter() - started)
            if remaining <= 0:
                raise ProviderError("mt.timeout", detail="deadline_before_attempt")
            try:
                result = await asyncio.wait_for(
                    self._provider.translate(text=text, source_locale=source_locale,
                                             target_locale=target_locale,
                                             deadline_s=remaining),
                    timeout=remaining)
            except (asyncio.TimeoutError, TimeoutError) as exc:
                raise ProviderError("mt.timeout", detail="attempt_deadline") from exc
            except TransientConnectionError as exc:
                remaining = deadline - (time.perf_counter() - started)
                if attempts >= 2 or remaining <= backoff:
                    raise ProviderError("mt.transient_retry_exhausted",
                                        detail=exc.detail) from exc
                await asyncio.sleep(backoff)
                continue
            return MTResult(
                text=result.text,
                engine=result.engine,
                latency_ms=max(0, int((time.perf_counter() - started) * 1000)),
                attempts=attempts,
            )
