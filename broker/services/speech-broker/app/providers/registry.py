"""Provider selection — the one place where "cloud vs fake" is decided.

Fail-closed rules (ADR-001):

* ``fixture`` mode returns the deterministic fakes and nothing else;
* ``cloud`` mode returns Azure adapters or an ``Unconfigured`` stand-in that
  refuses every request with ``cloud.not_configured``. It never falls back to a
  fake, and a missing credential can therefore never be mistaken for success;
* the fixture fakes cannot be constructed in cloud mode (guarded here, plus
  ``BROKER_ALLOW_FAKE_PROVIDERS`` is rejected at config time).
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

from ..config import REGION, Settings
from ..errors import BrokerError
from .base import ASRProvider, MTProvider, TTSProvider, TTSResult
from .fakes import build_fakes


class UnconfiguredASR:
    name = "unconfigured"

    async def open(self, **_kwargs: object) -> object:
        raise BrokerError("cloud.not_configured", detail="asr")


class UnconfiguredMT:
    name = "unconfigured"

    async def translate(self, **_kwargs: object) -> object:
        raise BrokerError("cloud.not_configured", detail="mt")


class UnconfiguredTTS:
    name = "unconfigured"

    async def synthesize(self, **_kwargs: object) -> object:
        raise BrokerError("cloud.not_configured", detail="tts")


class NoTTS:
    """No synthesis in this deployment: the owner's device speaks with its own voice.

    The local stack has no cloud TTS by decision (ADR-003), so ``/v1/synthesize`` is
    closed with the existing ``tts.voice_unavailable`` -- a code the shipped client
    already decodes -- and the turn is *not* failed: the translated text is a
    complete result (SPEECH-V1-LOCAL-DELTA §4).
    """

    name = "none"

    async def synthesize(self, *, text: str, locale: str,
                         first_frame_deadline_s: float) -> TTSResult:
        raise BrokerError("tts.voice_unavailable", detail="local_no_tts")


@dataclass(frozen=True, slots=True)
class Providers:
    asr: ASRProvider
    mt: MTProvider
    tts: TTSProvider
    mode: str
    fixtures_dir: Path | None = None

    @property
    def tts_enabled(self) -> bool:
        """False when synthesis is deliberately absent (``NoTTS``)."""
        return self.tts.name != NoTTS.name


def build_providers(settings: Settings, *, speech_key: str | None = None,
                    translator_key: str | None = None) -> Providers:
    if settings.is_fixture:
        if settings.fixtures_dir is None:
            raise BrokerError("internal.error", detail="fixtures_dir_missing")
        asr, mt, tts, _library = build_fakes(settings.fixtures_dir)
        return Providers(asr=asr, mt=mt, tts=tts, mode="fixture",
                         fixtures_dir=settings.fixtures_dir)

    if settings.local_enabled:
        # The free, self-hosted stack: both engines local, no synthesis, no keys.
        # Provider keys are irrelevant here and are never read (only counted).
        from .local_asr import LocalASR  # noqa: PLC0415 - lazy
        from .local_mt import LocalMT  # noqa: PLC0415 - lazy

        assert settings.local_asr_dir is not None and settings.local_mt_dir is not None
        return Providers(
            asr=LocalASR(settings.local_asr_dir, threads=settings.local_asr_threads),
            mt=LocalMT(settings.local_mt_dir, threads=settings.local_mt_threads),
            tts=NoTTS(),
            mode="local",
            fixtures_dir=None,
        )


    from .azure_speech import AzureSpeechASR, AzureTTS  # noqa: PLC0415 - lazy
    from .azure_translator import AzureTranslator  # noqa: PLC0415 - lazy

    asr: ASRProvider = AzureSpeechASR(subscription_key=speech_key or "", region=REGION) \
        if speech_key else UnconfiguredASR()  # type: ignore[assignment]
    tts: TTSProvider = AzureTTS(subscription_key=speech_key or "", region=REGION) \
        if speech_key else UnconfiguredTTS()  # type: ignore[assignment]
    mt: MTProvider = AzureTranslator(subscription_key=translator_key or "", region=REGION) \
        if translator_key else UnconfiguredMT()  # type: ignore[assignment]
    return Providers(asr=asr, mt=mt, tts=tts, mode="cloud", fixtures_dir=None)
