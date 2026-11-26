"""Local (free, self-hosted) engine configuration: personal mode only, fail closed.

The local stack is *not* a fourth deployment mode. It is the provider layer of the
existing ``personal`` mode, selected by pointing the broker at an on-disk model
cache. These tests pin the selection rules, because every one of them is a way a
half-configured host could silently serve the wrong thing:

* one path without the other is a boot error, not a half-local stack;
* the local cache is refused outside ``personal`` mode (cloud keeps Azure, fixture
  keeps the deterministic fakes -- no deployment's meaning may drift);
* the ASR deadline, the advertised deadline and the turn concurrency come from one
  place and move together;
* thread counts are bounded, because >2 threads is measurably slower on this host.
"""

from __future__ import annotations

import hashlib
from pathlib import Path

import pytest

from app.config import ConfigError, settings_from_env

DIGEST = hashlib.sha256(b"local-config-test-token-0001").hexdigest()

ASR_DIR = "/home/user/.local/share/hid-models/whisper/base"
MT_DIR = "/home/user/.local/share/hid-models/mt"


def env(**overrides: str) -> dict[str, str]:
    base = {
        "BROKER_MODE": "personal",
        "BROKER_STATIC_TOKEN_SHA256": DIGEST,
        "BROKER_ALLOW_ENV_SECRETS": "1",
    }
    base.update(overrides)
    return base


def local_env(**overrides: str) -> dict[str, str]:
    return env(HID_ASR_MODEL=ASR_DIR, HID_MT_DIR=MT_DIR, **overrides)


# --------------------------------------------------------------------------- #
# Selection
# --------------------------------------------------------------------------- #
def test_local_stack_is_off_until_both_paths_are_given():
    settings = settings_from_env(env())
    assert settings.local_enabled is False
    assert settings.local_asr_dir is None and settings.local_mt_dir is None
    # Nothing about the old deployment changes when the local cache is absent.
    assert settings.budgets.asr_final_deadline_s == 1.5
    assert settings.limits.max_concurrent_turns == 4


def test_local_stack_parses_into_paths_and_engines():
    settings = settings_from_env(local_env())
    assert settings.local_enabled is True
    assert settings.local_asr_dir == Path(ASR_DIR)
    assert settings.local_mt_dir == Path(MT_DIR)
    assert settings.local_asr_threads == 2 and settings.local_mt_threads == 2
    assert settings.mode == "personal"


@pytest.mark.parametrize("missing", ["HID_ASR_MODEL", "HID_MT_DIR"])
def test_half_configured_local_stack_refuses_to_boot(missing: str):
    full = local_env()
    full.pop(missing)
    with pytest.raises(ConfigError, match="local"):
        settings_from_env(full)


def test_local_stack_is_refused_in_fixture_and_cloud_mode():
    with pytest.raises(ConfigError, match="personal"):
        settings_from_env({**local_env(), "BROKER_MODE": "fixture"})
    # A *valid* cloud configuration must still reject the local paths, so the
    # refusal cannot be an accident of some earlier cloud check.
    cloud = {**local_env(), "BROKER_MODE": "cloud", "BROKER_AUTH_STORE": "table",
             "AZURE_KEY_VAULT_URI": "https://vault.example.net",
             "AZURE_TABLES_ENDPOINT": "https://speechauth.table.core.windows.net"}
    with pytest.raises(ConfigError, match="personal"):
        settings_from_env(cloud)


# --------------------------------------------------------------------------- #
# Budgets and concurrency move with the engine, and only with it
# --------------------------------------------------------------------------- #
def test_local_stack_widens_the_asr_deadline_to_the_measured_p95():
    local = settings_from_env(local_env())
    # base int8 + prompt measured p95 2 248 ms, near-cap turn 3 389 ms (ADR-003 §4)
    assert local.budgets.asr_final_deadline_s == 3.0
    assert local.budgets.mt_deadline_s == 1.0          # direct MT: 99 ms p50, unchanged
    assert local.limits.max_concurrent_turns == 1      # two decodes at 2 threads starve the host


def test_local_deadline_is_overridable_but_bounded():
    assert settings_from_env(local_env(HID_ASR_DEADLINE_MS="2500")).budgets.asr_final_deadline_s == 2.5
    for bad in ("0", "-1", "abc", "60001"):
        with pytest.raises(ConfigError):
            settings_from_env(local_env(HID_ASR_DEADLINE_MS=bad))


@pytest.mark.parametrize("bad", ["0", "-2", "5", "abc", "1.5"])
def test_thread_counts_are_bounded(bad: str):
    with pytest.raises(ConfigError):
        settings_from_env(local_env(HID_ASR_THREADS=bad))
    with pytest.raises(ConfigError):
        settings_from_env(local_env(HID_MT_THREADS=bad))


def test_thread_counts_are_explicit_values_not_the_host_core_count():
    settings = settings_from_env(local_env(HID_ASR_THREADS="1", HID_MT_THREADS="1"))
    assert settings.local_asr_threads == 1 and settings.local_mt_threads == 1


# --------------------------------------------------------------------------- #
# The legacy cloud keys are ignored, never required
# --------------------------------------------------------------------------- #
def test_local_stack_boots_with_legacy_azure_keys_present_and_records_them():
    settings = settings_from_env(local_env(AZURE_SPEECH_KEY="legacy-value-1",
                                           AZURE_TRANSLATOR_KEY="legacy-value-2"))
    # They are not required, not read and not remembered: only a count survives.
    assert settings.local_enabled is True
    assert settings.legacy_provider_key_count == 2
    assert "legacy-value" not in repr(settings)


def test_legacy_key_count_is_zero_when_absent():
    assert settings_from_env(local_env()).legacy_provider_key_count == 0
