"""Provider interfaces shared by the cloud adapters and the fixture fakes.

Every provider failure is raised as a ``ProviderError`` carrying a *registered*
stable code from ``app.errors``. The pipeline never inspects provider-specific
exception types, so mapping from Azure SDK errors to stable codes happens once,
inside each adapter (see ``providers/azure_*.py`` and their unit tests).
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True, slots=True)
class MTResult:
    text: str
    engine: str
    latency_ms: int
    attempts: int


@dataclass(frozen=True, slots=True)
class TTSResult:
    pcm: bytes
    sample_rate_hz: int
    channels: int
    engine: str
    first_frame_ms: int


class ProviderError(Exception):
    """Provider failure already mapped onto a stable speech-v1 error code."""

    __slots__ = ("code", "detail")

    def __init__(self, code: str, detail: str | None = None) -> None:
        self.code = code
        self.detail = detail
        super().__init__(code)


class TransientConnectionError(ProviderError):
    """Retryable transport failure: the *only* case the MT stage retries (once, 200 ms)."""


class ASRSession(Protocol):
    async def push(self, audio: bytes) -> None: ...
    async def end(self, timeout_s: float) -> None:
        """Close the push stream and await recognition completion.

        Raises :class:`ProviderError` on failure; must return once the provider
        has delivered its terminal callbacks.
        """
    async def cancel(self) -> None: ...


class _Named(Protocol):
    # Read-only on purpose: a provider may compute its name from its model.
    @property
    def name(self) -> str: ...


class ASRProvider(_Named, Protocol):
    async def open(self, *, source_locale: str,
                   on_partial: Callable[[str, int], None],
                   on_segment: Callable[[str], None]) -> ASRSession: ...


class MTProvider(_Named, Protocol):
    async def translate(self, *, text: str, source_locale: str, target_locale: str,
                        deadline_s: float) -> MTResult: ...


class TTSProvider(_Named, Protocol):
    async def synthesize(self, *, text: str, locale: str,
                         first_frame_deadline_s: float) -> TTSResult: ...


def supported_pair(source_locale: str, target_locale: str) -> bool:
    return (source_locale, target_locale) in (("hu-HU", "de-DE"), ("de-DE", "hu-HU"))
