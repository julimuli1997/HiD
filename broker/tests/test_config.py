"""Configuration is fail-closed: refuse to boot rather than degrade or fake."""

from __future__ import annotations

import pytest

from app.config import (ConfigError, Budgets, Limits, fixture_settings, settings_from_env)
from app.providers.registry import UnconfiguredASR, UnconfiguredMT, UnconfiguredTTS, build_providers

BASE_CLOUD = {
    "BROKER_MODE": "cloud",
    "BROKER_AUTH_STORE": "table",
    "AZURE_TABLES_ENDPOINT": "https://speechauthtest.table.core.windows.net",
    "BROKER_TOKEN_KEY_B64": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
}


def test_mode_is_required_and_explicit():
    with pytest.raises(ConfigError):
        settings_from_env({})
    with pytest.raises(ConfigError):
        settings_from_env({"BROKER_MODE": "dev"})


def test_fixture_mode_refuses_a_production_auth_store():
    with pytest.raises(ConfigError):
        settings_from_env({"BROKER_MODE": "fixture", "BROKER_AUTH_STORE": "table"})


def test_cloud_mode_requires_the_table_store():
    env = dict(BASE_CLOUD)
    env["BROKER_AUTH_STORE"] = "memory"
    with pytest.raises(ConfigError):
        settings_from_env(env)


def test_cloud_mode_refuses_fake_providers():
    env = dict(BASE_CLOUD)
    env["BROKER_ALLOW_FAKE_PROVIDERS"] = "1"
    with pytest.raises(ConfigError):
        settings_from_env(env)


def test_cloud_mode_requires_a_token_key_source():
    env = dict(BASE_CLOUD)
    env.pop("BROKER_TOKEN_KEY_B64")
    with pytest.raises(ConfigError):
        settings_from_env(env)


def test_table_endpoint_must_be_a_table_endpoint():
    env = dict(BASE_CLOUD)
    env["AZURE_TABLES_ENDPOINT"] = "http://localhost:10002"
    with pytest.raises(ConfigError):
        settings_from_env(env)


def test_token_key_must_be_long_enough():
    env = dict(BASE_CLOUD)
    env["BROKER_TOKEN_KEY_B64"] = "AAAA"
    with pytest.raises(ConfigError):
        settings_from_env(env)


def test_fixture_mode_needs_the_fixtures_directory(tmp_path):
    with pytest.raises(ConfigError):
        settings_from_env({"BROKER_MODE": "fixture",
                           "BROKER_FIXTURES_DIR": str(tmp_path / "missing")})


def test_cloud_mode_without_credentials_yields_unconfigured_providers():
    settings = settings_from_env(BASE_CLOUD)
    providers = build_providers(settings)
    assert isinstance(providers.asr, UnconfiguredASR)
    assert isinstance(providers.mt, UnconfiguredMT)
    assert isinstance(providers.tts, UnconfiguredTTS)
    assert providers.mode == "cloud"


def test_fixture_mode_never_yields_azure_providers(fixtures_dir):
    settings = fixture_settings(fixtures_dir)
    providers = build_providers(settings)
    assert (providers.asr.name, providers.mt.name, providers.tts.name) == \
        ("fixture", "fixture", "fixture")
    assert providers.mode == "fixture"


def test_budgets_and_caps_match_adr_001():
    budgets = Budgets()
    assert budgets.asr_final_deadline_s == 1.5
    assert budgets.mt_deadline_s == 1.0
    assert budgets.mt_transient_retry_backoff_s == 0.2
    assert budgets.tts_first_frame_deadline_s == 0.9
    assert budgets.start_deadline_s == 2.0
    limits = Limits()
    assert limits.max_text_chars == 2000
    assert limits.max_tts_chars == 1000
    assert limits.max_concurrent_turns == 4

    from app.config import FRAME_BYTES, PCM_CAP_BYTES, REGION, SAMPLE_RATE_HZ, SOURCE_LOCALES, VOICES
    assert (FRAME_BYTES, SAMPLE_RATE_HZ, PCM_CAP_BYTES) == (640, 16000, 640_000)
    assert PCM_CAP_BYTES // FRAME_BYTES == 1000          # 20 s of 20 ms frames
    assert REGION == "westeurope"
    assert SOURCE_LOCALES == {"hu-de": ("hu-HU", "de-DE"), "de-hu": ("de-DE", "hu-HU")}
    assert VOICES == {"hu-HU": "hu-HU-NoemiNeural", "de-DE": "de-DE-KatjaNeural"}
