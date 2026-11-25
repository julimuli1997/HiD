"""SDK surface guard: the adapters must reference attributes the pinned SDK has.

The Azure adapters cannot be executed without a provisioned resource, so this
module pins the *names* they rely on against the installed SDK version. It is the
cheapest way to catch a silent rename between SDK releases (which already bit
once: the raw-PCM output format is ``Raw16Khz16BitMonoPcm``, not
``Audio16Khz16BitMonoPcm``). Skipped in the lean fixture environment.
"""

from __future__ import annotations

import pytest

pytestmark = pytest.mark.fixture

speechsdk = pytest.importorskip("azure.cognitiveservices.speech",
                                reason="cloud extras not installed (lean fixture environment)")


def test_raw_16khz_mono_pcm_output_format_exists():
    fmt = speechsdk.SpeechSynthesisOutputFormat
    assert hasattr(fmt, "Raw16Khz16BitMonoPcm"), [n for n in dir(fmt) if "16Khz" in n]


def test_asr_primitives_exist():
    assert hasattr(speechsdk.audio, "PushAudioInputStream")
    assert hasattr(speechsdk.audio, "AudioConfig")
    assert hasattr(speechsdk, "SpeechRecognizer")
    assert hasattr(speechsdk.PropertyId, "Speech_SegmentationSilenceTimeoutMs")
    assert hasattr(speechsdk.PropertyId, "SpeechServiceConnection_InitialSilenceTimeoutMs")
    assert hasattr(speechsdk.ResultReason, "RecognizedSpeech")
    assert hasattr(speechsdk.ResultReason, "Canceled")


def test_tts_primitives_exist():
    assert hasattr(speechsdk.audio, "AudioOutputConfig")
    assert hasattr(speechsdk, "SpeechSynthesizer")
    assert hasattr(speechsdk.SpeechSynthesizer, "synthesis_started")
    assert hasattr(speechsdk.SpeechSynthesizer, "speak_text_async")


def test_cancellation_error_codes_used_by_the_mapping_exist():
    from app.providers.azure_speech import _ASR_CANCEL_MAP, _TTS_CANCEL_MAP

    available = {name for name in dir(speechsdk.CancellationErrorCode) if not name.startswith("_")}
    for name in set(_ASR_CANCEL_MAP) | set(_TTS_CANCEL_MAP):
        assert name in available, f"{name} is not a CancellationErrorCode of the pinned SDK"


def test_voices_are_the_documented_west_europe_prebuilt_voices():
    from app.config import VOICES

    assert VOICES == {"hu-HU": "hu-HU-NoemiNeural", "de-DE": "de-DE-KatjaNeural"}
