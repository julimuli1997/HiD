"""Azure AI Speech realtime ASR + TTS adapters (``westeurope``, standard realtime).

Both adapters are thin: they own the SDK objects, forward interim/confirmed
callbacks, and translate SDK failures into registered stable codes. The
classification helpers (``map_asr_cancellation`` / ``map_tts_cancellation``) are
pure functions and are unit-tested with SDK-shaped inputs. The adapters
themselves cannot be exercised here: no Speech resource is provisioned, so
"provider not exercised" is recorded in the evidence instead of being claimed.

Region, locale handling and stream format are fixed by ADR-001:

* ``region="westeurope"`` (never a global endpoint);
* ``speech_recognition_language`` set explicitly to ``hu-HU`` or ``de-DE``
  (no automatic language identification);
* push stream of 16 kHz mono PCM16 LE frames, 20 ms each;
* TTS output ``Audio16Khz16BitMonoPcm`` from ``hu-HU-NoemiNeural`` /
  ``de-DE-KatjaNeural``.
"""

from __future__ import annotations

import asyncio
import logging
import time
from collections.abc import Callable
from typing import Final

from ..config import VOICES
from ..obs import log_event
from .base import ProviderError, TTSResult

logger = logging.getLogger("speech_broker.providers.speech")

ASR_DEADLINE_S: Final[float] = 1.5
SEGMENTATION_SILENCE_MS: Final[int] = 360  # matches the client VAD tail

# SDK CancellationErrorCode names -> stable speech-v1 codes.
# Note: "NoMatch" is a ResultReason, not a CancellationErrorCode; an empty result is
# handled by the empty-transcript path (asr.no_speech), not by cancellation mapping.
_ASR_CANCEL_MAP: Final[dict[str, str]] = {
    "AuthenticationFailure": "asr.unauthorized",
    "Forbidden": "asr.unauthorized",
    "BadRequest": "asr.bad_audio",
    "TooManyRequests": "asr.quota_exceeded",
    "ServiceTimeout": "asr.provider_unavailable",
    "ServiceUnavailable": "asr.provider_unavailable",
    "ConnectionFailure": "asr.provider_unavailable",
    "RuntimeError": "asr.provider_unavailable",
}

_TTS_CANCEL_MAP: Final[dict[str, str]] = {
    "AuthenticationFailure": "tts.unauthorized",
    "Forbidden": "tts.unauthorized",
    "BadRequest": "tts.voice_unavailable",
    "TooManyRequests": "tts.provider_unavailable",
    "ServiceTimeout": "tts.first_frame_timeout",
    "ServiceUnavailable": "tts.provider_unavailable",
    "ConnectionFailure": "tts.provider_unavailable",
    "RuntimeError": "tts.provider_unavailable",
}


def map_asr_cancellation(error_code_name: str) -> str:
    return _ASR_CANCEL_MAP.get(error_code_name, "asr.provider_unavailable")


def map_tts_cancellation(error_code_name: str) -> str:
    return _TTS_CANCEL_MAP.get(error_code_name, "tts.provider_unavailable")


class AzureASRSession:
    def __init__(self, speechsdk: object, recognizer: object, stream: object,
                 loop: asyncio.AbstractEventLoop,
                 on_partial: Callable[[str, int], None],
                 on_segment: Callable[[str], None]) -> None:
        self._sdk = speechsdk
        self._recognizer = recognizer
        self._stream = stream
        self._loop = loop
        self._on_partial = on_partial
        self._on_segment = on_segment
        self._partial_index = 0
        self._failure: str | None = None
        self._stopped = loop.create_future()

    # -- callbacks (SDK threads) -------------------------------------------
    def _handle_recognizing(self, evt: object) -> None:
        text = getattr(getattr(evt, "result", None), "text", "") or ""
        if text:
            index = self._partial_index
            self._partial_index += 1
            self._loop.call_soon_threadsafe(self._on_partial, text, index)

    def _handle_recognized(self, evt: object) -> None:
        result = getattr(evt, "result", None)
        reason = getattr(result, "reason", None)
        sdk = self._sdk
        if reason == sdk.ResultReason.RecognizedSpeech:
            text = getattr(result, "text", "") or ""
            if text:
                self._loop.call_soon_threadsafe(self._on_segment, text)
        elif reason == sdk.ResultReason.Canceled:
            details = sdk.CancellationDetails(result)
            error_name = str(getattr(details, "error_code", "")).split(".")[-1]
            if error_name and error_name not in ("NoError",):
                self._failure = map_asr_cancellation(error_name)

    def _handle_stopped(self, evt: object) -> None:
        if not self._stopped.done():
            self._loop.call_soon_threadsafe(
                lambda: self._stopped.done() or self._stopped.set_result(True))

    def _set_failure(self, code: str) -> None:
        if self._failure is None:
            self._failure = code
        self._handle_stopped(None)

    # -- stream ------------------------------------------------------------
    async def push(self, audio: bytes) -> None:
        if self._failure is not None:
            raise ProviderError(self._failure, detail="stream_failed")
        try:
            await asyncio.to_thread(self._stream.write, audio)
        except Exception as exc:  # pragma: no cover - SDK internal failure
            raise ProviderError("asr.provider_unavailable", detail=type(exc).__name__) from exc

    async def end(self, timeout_s: float) -> None:
        try:
            await asyncio.to_thread(self._stream.close)
            await asyncio.wait_for(asyncio.shield(self._stopped), timeout=timeout_s)
            await asyncio.to_thread(self._recognizer.stop_continuous_recognition_async().get)
        except asyncio.TimeoutError as exc:
            raise ProviderError("asr.timeout", detail="stream_flush") from exc
        except ProviderError:
            raise
        except Exception as exc:  # pragma: no cover - SDK internal failure
            raise ProviderError("asr.provider_unavailable", detail=type(exc).__name__) from exc
        if self._failure is not None and self._failure != "asr.no_speech":
            raise ProviderError(self._failure, detail="cancellation")

    async def cancel(self) -> None:
        try:
            await asyncio.to_thread(self._stream.close)
            await asyncio.to_thread(self._recognizer.stop_continuous_recognition_async().get)
        except Exception:  # pragma: no cover - cancellation must not raise
            log_event(logger, "asr.cancel_failed", stage="asr",
                      code="asr.provider_unavailable", status="error")


class AzureSpeechASR:
    name = "azure"

    def __init__(self, *, subscription_key: str, region: str = "westeurope") -> None:
        if not subscription_key:
            raise ProviderError("cloud.not_configured", detail="speech_key")
        self._key = subscription_key
        self._region = region

    async def open(self, *, source_locale: str,
                   on_partial: Callable[[str, int], None],
                   on_segment: Callable[[str], None]) -> AzureASRSession:
        try:
            import azure.cognitiveservices.speech as speechsdk  # noqa: PLC0415 - cloud extra
        except ImportError as exc:  # pragma: no cover - cloud image installs it
            raise ProviderError("asr.provider_unavailable", detail="sdk_missing") from exc
        if source_locale not in ("hu-HU", "de-DE"):
            raise ProviderError("asr.bad_audio", detail="unsupported_locale")
        loop = asyncio.get_running_loop()
        stream = speechsdk.audio.PushAudioInputStream()
        audio_config = speechsdk.audio.AudioConfig(stream=stream)
        speech_config = speechsdk.SpeechConfig(subscription=self._key, region=self._region)
        speech_config.speech_recognition_language = source_locale
        # Provider-side endpointing aligned with the client VAD tail so the final
        # arrives promptly after End rather than waiting for a longer SDK default.
        speech_config.set_property(
            speechsdk.PropertyId.Speech_SegmentationSilenceTimeoutMs,
            str(SEGMENTATION_SILENCE_MS))
        speech_config.set_property(speechsdk.PropertyId.SpeechServiceConnection_InitialSilenceTimeoutMs,
                                   "5000")
        recognizer = speechsdk.SpeechRecognizer(speech_config=speech_config,
                                                audio_config=audio_config)
        session = AzureASRSession(speechsdk, recognizer, stream, loop, on_partial, on_segment)
        recognizer.recognizing.connect(session._handle_recognizing)
        recognizer.recognized.connect(session._handle_recognized)
        recognizer.canceled.connect(
            lambda evt: session._set_failure(_asr_cancellation_code(speechsdk, evt)))
        recognizer.session_stopped.connect(session._handle_stopped)
        try:
            await asyncio.to_thread(recognizer.start_continuous_recognition_async().get)
        except Exception as exc:
            raise ProviderError("asr.provider_unavailable", detail=type(exc).__name__) from exc
        return session


def _asr_cancellation_code(speechsdk: object, evt: object) -> str:
    details = speechsdk.CancellationDetails(getattr(evt, "result", None))
    error_name = str(getattr(details, "error_code", "")).split(".")[-1]
    return map_asr_cancellation(error_name)


class AzureTTS:
    """Fallback-only synthesis; the client prefers an installed local voice."""

    name = "azure"

    def __init__(self, *, subscription_key: str, region: str = "westeurope") -> None:
        if not subscription_key:
            raise ProviderError("cloud.not_configured", detail="speech_key")
        self._key = subscription_key
        self._region = region

    async def synthesize(self, *, text: str, locale: str,
                         first_frame_deadline_s: float) -> TTSResult:
        try:
            import azure.cognitiveservices.speech as speechsdk  # noqa: PLC0415 - cloud extra
        except ImportError as exc:  # pragma: no cover - cloud image installs it
            raise ProviderError("tts.provider_unavailable", detail="sdk_missing") from exc
        voice = VOICES.get(locale)
        if voice is None:
            raise ProviderError("tts.voice_unavailable", detail="locale")
        started = time.perf_counter()
        speech_config = speechsdk.SpeechConfig(subscription=self._key, region=self._region)
        speech_config.speech_synthesis_voice_name = voice
        # Raw 16 kHz 16-bit mono PCM: no RIFF container, no resampling on the client.
        speech_config.set_speech_synthesis_output_format(
            speechsdk.SpeechSynthesisOutputFormat.Raw16Khz16BitMonoPcm)
        audio_config = speechsdk.audio.AudioOutputConfig(use_default_speaker=False)
        synthesizer = speechsdk.SpeechSynthesizer(speech_config=speech_config,
                                                  audio_config=audio_config)
        loop = asyncio.get_running_loop()
        started_future: asyncio.Future[float] = loop.create_future()

        def _on_started(_evt: object) -> None:
            if not started_future.done():
                loop.call_soon_threadsafe(
                    started_future.set_result, (time.perf_counter() - started) * 1000.0)

        synthesizer.synthesis_started.connect(_on_started)
        try:
            result = await asyncio.to_thread(synthesizer.speak_text_async(text).get)
        except Exception as exc:
            raise ProviderError("tts.provider_unavailable", detail=type(exc).__name__) from exc
        try:
            await asyncio.wait_for(asyncio.shield(started_future), timeout=first_frame_deadline_s)
        except asyncio.TimeoutError as exc:
            raise ProviderError("tts.first_frame_timeout", detail="first_frame") from exc
        if result.reason == speechsdk.ResultReason.Canceled:
            details = speechsdk.CancellationDetails(result)
            error_name = str(getattr(details, "error_code", "")).split(".")[-1]
            raise ProviderError(map_tts_cancellation(error_name), detail="synthesis")
        audio = getattr(result, "audio_data", b"") or b""
        if not audio:
            raise ProviderError("tts.provider_unavailable", detail="empty_audio")
        return TTSResult(pcm=bytes(audio), sample_rate_hz=16000, channels=1, engine="cloud",
                         first_frame_ms=int(started_future.result()))
