"""MT stage policy: one retry, transient only, 200 ms backoff, inside the 1 s deadline."""

from __future__ import annotations

import asyncio
import time

import pytest

from app.config import Budgets
from app.mt import MTRunner
from app.providers.base import MTResult, ProviderError, TransientConnectionError

pytestmark = pytest.mark.fixture


class StubMT:
    name = "stub"

    def __init__(self, failures=(), delay_s: float = 0.0, result: str = "Ziel") -> None:
        self._failures = list(failures)
        self._delay = delay_s
        self._result = result
        self.calls: list[float] = []

    async def translate(self, *, text: str, source_locale: str, target_locale: str,
                        deadline_s: float) -> MTResult:
        self.calls.append(deadline_s)
        if self._delay:
            await asyncio.sleep(self._delay)
        if self._failures:
            raise self._failures.pop(0)
        return MTResult(text=self._result, engine="stub", latency_ms=1, attempts=1)


def _translate(provider: StubMT, budgets: Budgets | None = None) -> MTResult:
    runner = MTRunner(provider, budgets or Budgets())
    return asyncio.run(runner.translate(text="forrás", source_locale="hu-HU",
                                       target_locale="de-DE"))


def test_happy_path_uses_one_attempt():
    provider = StubMT()
    result = _translate(provider)
    assert result.text == "Ziel"
    assert result.attempts == 1
    assert len(provider.calls) == 1


def test_transient_failure_retries_once_with_200ms_backoff():
    provider = StubMT(failures=[TransientConnectionError("mt.transient_retry_exhausted")])
    started = time.perf_counter()
    result = _translate(provider)
    elapsed = time.perf_counter() - started
    assert result.attempts == 2
    assert len(provider.calls) == 2
    assert elapsed >= 0.2, elapsed        # the backoff really happened
    assert elapsed < 1.0, elapsed         # and stayed inside the deadline
    # the retry received the *remaining* budget, not a fresh 1 s
    assert provider.calls[1] < provider.calls[0]


def test_second_transient_failure_is_reported():
    provider = StubMT(failures=[TransientConnectionError("mt.transient_retry_exhausted"),
                                TransientConnectionError("mt.transient_retry_exhausted")])
    with pytest.raises(ProviderError) as exc:
        _translate(provider)
    assert exc.value.code == "mt.transient_retry_exhausted"
    assert len(provider.calls) == 2      # exactly one retry, never three attempts


def test_non_transient_error_is_not_retried():
    provider = StubMT(failures=[ProviderError("mt.unauthorized")])
    with pytest.raises(ProviderError) as exc:
        _translate(provider)
    assert exc.value.code == "mt.unauthorized"
    assert len(provider.calls) == 1


def test_slow_provider_hits_the_one_second_deadline():
    provider = StubMT(delay_s=1.3)
    started = time.perf_counter()
    with pytest.raises(ProviderError) as exc:
        _translate(provider)
    elapsed = time.perf_counter() - started
    assert exc.value.code == "mt.timeout"
    assert 0.95 <= elapsed < 1.3, elapsed


def test_retry_is_skipped_when_the_budget_cannot_absorb_the_backoff():
    # 0.85 s of work leaves < 200 ms, so a transient failure must not be retried.
    provider = StubMT(failures=[TransientConnectionError("mt.transient_retry_exhausted")],
                      delay_s=0.85)
    with pytest.raises(ProviderError) as exc:
        _translate(provider)
    assert exc.value.code == "mt.transient_retry_exhausted"
    assert len(provider.calls) == 1
