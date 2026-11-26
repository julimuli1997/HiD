"""Runtime configuration with explicit fail-closed defaults.

Two modes only:

``fixture``
    Deterministic fake providers, fake App Attest verifier, in-memory auth
    store, fixed fixture token key. Used by the smoke harness and the test
    suite. It must never run with production provider keys or a production auth
    store: both combinations are refused at startup.

``cloud``
    Azure Speech (``westeurope``), Azure Translator v3 (Europe endpoint),
    Azure Table Storage auth registry, Key Vault via managed identity. Fakes and
    the fake attestation verifier are impossible to select in this mode, and
    anything unprovisioned fails closed (``cloud.not_configured`` /
    ``auth.attest_unavailable``) instead of degrading to a fake.

``personal``
    Owner-hosted single-install deployment (home network / tailnet, one iPhone).
    The only credential is one static bearer token whose SHA-256 digest is in
    ``BROKER_STATIC_TOKEN_SHA256`` -- the token itself never lives on the host.
    There is no App Attest, no Table Storage, no Key Vault and no token minting,
    so ``/v1/session{,/challenge}`` are closed with ``auth.attest_unavailable``.
    Providers are read from the environment behind a double opt-in
    (``BROKER_ALLOW_ENV_SECRETS`` set to ``1``), because a home host has no managed identity; a
    missing key still yields ``cloud.not_configured``, never a fake.
"""

from __future__ import annotations

import base64
import os
import re
import secrets
from collections.abc import Mapping
from dataclasses import dataclass, field
from pathlib import Path
from typing import Final, Literal

Mode = Literal["fixture", "cloud", "personal"]
AuthStoreKind = Literal["memory", "table"]

REGION: Final[str] = "westeurope"
TRANSLATOR_ENDPOINT: Final[str] = "https://api-eur.cognitive.microsofttranslator.com"
TRANSLATOR_API_VERSION: Final[str] = "3.0"

SOURCE_LOCALES: Final[dict[str, tuple[str, str]]] = {
    "hu-de": ("hu-HU", "de-DE"),
    "de-hu": ("de-DE", "hu-HU"),
}

# Broker fallback voices (Azure real-time prebuilt, West Europe). Local Apple
# voices are the client's first choice; these exist only for the fallback path.
VOICES: Final[dict[str, str]] = {
    "hu-HU": "hu-HU-NoemiNeural",
    "de-DE": "de-DE-KatjaNeural",
}

FRAME_BYTES: Final[int] = 640          # 20 ms of 16 kHz mono PCM16 LE
SAMPLE_RATE_HZ: Final[int] = 16000
PCM_CAP_BYTES: Final[int] = 640_000     # 20 s including pre-roll
FIXTURE_TOKEN_KEY: Final[bytes] = b"fixture-only-token-key-not-a-secret-32b"


class ConfigError(RuntimeError):
    """Startup-time configuration problem: refuse to boot, never degrade."""


@dataclass(frozen=True, slots=True)
class Limits:
    turn_starts_per_minute: int = 30
    translate_per_minute: int = 60
    synthesize_per_minute: int = 30
    challenge_per_minute: int = 20
    session_per_minute: int = 20
    max_concurrent_turns: int = 4
    max_connections_per_token: int = 2
    max_text_chars: int = 2000
    max_tts_chars: int = 1000


@dataclass(frozen=True, slots=True)
class Budgets:
    """Stage deadlines from ADR-001. Seconds; enforced server-side."""

    asr_final_deadline_s: float = 1.5
    mt_deadline_s: float = 1.0
    mt_transient_retry_backoff_s: float = 0.2
    tts_first_frame_deadline_s: float = 0.9
    start_deadline_s: float = 2.0


@dataclass(frozen=True, slots=True)
class AppAttestSettings:
    """Apple App Attest binding material.

    ``root_ca_path`` is the Apple App Attest Root CA PEM. When it is absent the
    deployment is treated as **unprovisioned** and every attestation attempt
    fails closed with ``auth.attest_unavailable`` -- an explicit gate, never a
    bypass.
    """

    team_id: str
    bundle_id: str
    root_ca_path: Path | None
    environment: Literal["production", "development"] = "production"

    @property
    def provisioned(self) -> bool:
        return bool(self.team_id and self.bundle_id and self.root_ca_path
                    and self.root_ca_path.exists())


def local_engine_env(env: Mapping[str, str]) -> tuple[Path | None, Path | None]:
    """Read the local engine locations; a half-configured cache is a boot error."""
    asr = (env.get("HID_ASR_MODEL") or "").strip() or None
    mt = (env.get("HID_MT_DIR") or "").strip() or None
    if (asr is None) != (mt is None):
        raise ConfigError("the local stack needs both HID_ASR_MODEL and HID_MT_DIR "
                          "(one path without the other is a half-local stack)")
    return (Path(asr) if asr else None), (Path(mt) if mt else None)


def local_threads(env: Mapping[str, str], name: str) -> int:
    """Bounded worker threads.

    Measured on this host: two physical cores, and 4 threads is *slower* than 2
    under load (ADR-003 §4). Accepting 8 because "more is better" would make the
    deployment a lie, so the ceiling is 4.
    """
    raw = (env.get(name) or "").strip()
    if not raw:
        return 2
    try:
        value = int(raw)
    except ValueError as exc:
        raise ConfigError(f"{name} must be an integer") from exc
    if not 1 <= value <= 4:
        raise ConfigError(f"{name} must be between 1 and 4 (this host has 2 physical cores)")
    return value


def local_asr_deadline_s(env: Mapping[str, str]) -> float:
    """End-of-turn ASR deadline: the one number advertised *and* enforced."""
    raw = (env.get("HID_ASR_DEADLINE_MS") or "").strip()
    if not raw:
        return 3.0                      # base int8 + prompt: p95 2 248 ms, near-cap turn 3 389 ms
    try:
        value = int(raw)
    except ValueError as exc:
        raise ConfigError("HID_ASR_DEADLINE_MS must be an integer") from exc
    if not 500 <= value <= 60_000:
        raise ConfigError("HID_ASR_DEADLINE_MS must be between 500 and 60000")
    return value / 1000.0


@dataclass(frozen=True, slots=True)
class Settings:
    mode: Mode
    auth_store_kind: AuthStoreKind
    token_key: bytes
    # SHA-256 of the one static bearer token (personal mode only). The token
    # itself is never a setting: an operator hands it to the iPhone once.
    static_bearer_sha256: bytes | None = None
    tables_endpoint: str | None = None
    tables_name: str = "speechauth"
    key_vault_uri: str | None = None
    fixtures_dir: Path | None = None
    app_attest: AppAttestSettings | None = None
    limits: Limits = field(default_factory=Limits)
    budgets: Budgets = field(default_factory=Budgets)
    region: str = REGION
    provider_timeout_s: float = 3.0
    build: str = "dev"
    # Local (free, self-hosted) engines: the provider layer of personal mode.
    local_asr_dir: Path | None = None
    local_mt_dir: Path | None = None
    local_asr_threads: int = 2
    local_mt_threads: int = 2
    # How many legacy cloud provider keys are present in the environment. Only the
    # count is kept: with a local stack they are ignored, not read and not required.
    legacy_provider_key_count: int = 0

    # ---- derived helpers -------------------------------------------------
    @property
    def is_fixture(self) -> bool:
        return self.mode == "fixture"

    @property
    def local_enabled(self) -> bool:
        """True when this personal deployment runs the local engines."""
        return self.local_asr_dir is not None and self.local_mt_dir is not None


    @property
    def is_personal(self) -> bool:
        """Owner-hosted single-install mode: static bearer token, no App Attest."""
        return self.mode == "personal"

    @property
    def cloud_ready(self) -> bool:
        """True when cloud mode has everything it needs to accept uploads."""
        return self.mode == "cloud" and self.key_vault_uri is not None

    def voice_for(self, target_locale: str) -> str:
        try:
            return VOICES[target_locale]
        except KeyError as exc:  # pragma: no cover - guarded by locale enum
            raise ConfigError(f"no fallback voice for locale {target_locale}") from exc


def _base64_key(raw: str) -> bytes:
    try:
        key = base64.b64decode(raw, validate=True)
    except Exception as exc:
        raise ConfigError("BROKER_TOKEN_KEY_B64 is not valid base64") from exc
    if len(key) < 32:
        raise ConfigError("BROKER_TOKEN_KEY_B64 must decode to >= 32 bytes")
    return key


def fixture_settings(fixtures_dir: Path | str | None = None,
                     *, budgets: Budgets | None = None,
                     limits: Limits | None = None) -> Settings:
    """Fixture mode settings (fake providers, fake verifier, memory store)."""
    path = Path(fixtures_dir) if fixtures_dir is not None else \
        Path(__file__).resolve().parents[3] / "tests" / "fixtures"
    return Settings(
        mode="fixture",
        auth_store_kind="memory",
        token_key=FIXTURE_TOKEN_KEY,
        fixtures_dir=path,
        limits=limits or Limits(),
        budgets=budgets or Budgets(),
        build="fixture",
    )


def settings_from_env(env: Mapping[str, str] | None = None) -> Settings:
    """Build settings from the environment; raise ``ConfigError`` to refuse boot."""
    env = os.environ if env is None else env
    raw_mode = (env.get("BROKER_MODE") or "").strip().lower()
    if raw_mode not in ("fixture", "cloud", "personal"):
        raise ConfigError("BROKER_MODE must be explicitly 'fixture', 'cloud' or 'personal'")
    mode: Mode = raw_mode  # type: ignore[assignment]

    allow_fakes = (env.get("BROKER_ALLOW_FAKE_PROVIDERS") or "").strip() == "1"
    if mode == "cloud" and allow_fakes:
        raise ConfigError("BROKER_ALLOW_FAKE_PROVIDERS is forbidden in cloud mode")
    if mode == "personal" and allow_fakes:
        raise ConfigError("BROKER_ALLOW_FAKE_PROVIDERS is forbidden in personal mode")

    default_store = "memory" if mode in ("fixture", "personal") else "table"
    store = (env.get("BROKER_AUTH_STORE") or default_store).strip()
    if store not in ("memory", "table"):
        raise ConfigError("BROKER_AUTH_STORE must be 'memory' or 'table'")
    if mode == "cloud" and store != "table":
        raise ConfigError("cloud mode requires BROKER_AUTH_STORE=table "
                          "(conversation content is stateless; auth state is not)")
    if mode in ("fixture", "personal") and store != "memory":
        raise ConfigError(f"{mode} mode must not touch a production auth store")

    key_vault_uri = (env.get("AZURE_KEY_VAULT_URI") or "").strip() or None
    if mode == "personal" and key_vault_uri:
        raise ConfigError("personal mode has no managed identity: unset AZURE_KEY_VAULT_URI "
                          "and provide keys through the environment")
    raw_key = (env.get("BROKER_TOKEN_KEY_B64") or "").strip()
    if mode == "fixture":
        token_key = _base64_key(raw_key) if raw_key else FIXTURE_TOKEN_KEY
    elif mode == "personal":
        # Nothing mints tokens here; the minter still needs >= 32 bytes, so an
        # unset key becomes a per-boot random one that no client can forge for.
        token_key = _base64_key(raw_key) if raw_key else secrets.token_bytes(32)
    else:
        if raw_key:
            token_key = _base64_key(raw_key)
        elif key_vault_uri:
            # Resolved at startup through managed identity; see app/secrets.py
            token_key = b""
        else:
            raise ConfigError("cloud mode needs AZURE_KEY_VAULT_URI (managed identity) "
                              "or BROKER_TOKEN_KEY_B64")

    static_bearer_sha256: bytes | None = None
    if mode == "personal":
        raw_digest = (env.get("BROKER_STATIC_TOKEN_SHA256") or "").strip().lower()
        if not raw_digest:
            raise ConfigError("personal mode needs BROKER_STATIC_TOKEN_SHA256 "
                              "(hex sha256 of the bearer token, never the token itself)")
        if not re.fullmatch(r"[0-9a-f]{64}", raw_digest):
            raise ConfigError("BROKER_STATIC_TOKEN_SHA256 must be 64 hex characters")
        static_bearer_sha256 = bytes.fromhex(raw_digest)

    tables_endpoint = (env.get("AZURE_TABLES_ENDPOINT") or "").strip() or None
    if mode != "cloud":
        tables_endpoint = None
    if mode == "cloud" and store == "table" and not tables_endpoint:
        raise ConfigError("BROKER_AUTH_STORE=table requires AZURE_TABLES_ENDPOINT")
    if tables_endpoint and not re.match(r"^https://[a-z0-9]+\.table\.core\.windows\.net/?$",
                                        tables_endpoint):
        raise ConfigError("AZURE_TABLES_ENDPOINT must be an https://<account>.table.core.windows.net URL")

    attest: AppAttestSettings | None = None
    if mode == "cloud":
        root = (env.get("APP_ATTEST_ROOT_CA") or "").strip()
        attest = AppAttestSettings(
            team_id=(env.get("APP_ATTEST_TEAM_ID") or "").strip(),
            bundle_id=(env.get("APP_ATTEST_BUNDLE_ID") or "").strip(),
            root_ca_path=Path(root) if root else None,
            environment=(env.get("APP_ATTEST_ENVIRONMENT") or "production").strip(),  # type: ignore[arg-type]
        )

    fixtures_dir = None
    if mode == "fixture":
        fixtures_dir = Path(env.get("BROKER_FIXTURES_DIR")
                            or Path(__file__).resolve().parents[3] / "tests" / "fixtures")
        if not fixtures_dir.is_dir():
            raise ConfigError(f"fixture mode requires the fixtures directory: {fixtures_dir}")

    # ---- local engines (personal mode only) ------------------------------
    local_asr_dir, local_mt_dir = local_engine_env(env)
    if local_asr_dir is not None and mode != "personal":
        raise ConfigError("HID_ASR_MODEL/HID_MT_DIR are a personal-mode feature: "
                          "cloud keeps its providers and fixture keeps the fakes")
    local = local_asr_dir is not None
    budgets = Budgets(asr_final_deadline_s=local_asr_deadline_s(env)) if local else Budgets()
    limits = Limits(max_concurrent_turns=1) if local else Limits()

    # Legacy cloud keys: never required, never read when the local stack is on.
    # Only the count is remembered, so health/diagnostics can say they are ignored.
    legacy_keys = sum(1 for name in ("AZURE_SPEECH_KEY", "AZURE_TRANSLATOR_KEY")
                      if (env.get(name) or "").strip())

    return Settings(
        mode=mode,
        auth_store_kind=store,  # type: ignore[arg-type]
        token_key=token_key,
        static_bearer_sha256=static_bearer_sha256,
        tables_endpoint=tables_endpoint,
        tables_name=(env.get("AZURE_TABLES_NAME") or "speechauth").strip(),
        key_vault_uri=key_vault_uri,
        fixtures_dir=fixtures_dir,
        app_attest=attest,
        limits=limits,
        budgets=budgets,
        build=(env.get("BROKER_BUILD") or "dev").strip()[:32],
        local_asr_dir=local_asr_dir,
        local_mt_dir=local_mt_dir,
        local_asr_threads=local_threads(env, "HID_ASR_THREADS"),
        local_mt_threads=local_threads(env, "HID_MT_THREADS"),
        legacy_provider_key_count=legacy_keys,
    )
