"""Server-side provider credentials.

``cloud`` mode reads the two provider keys from Azure Key Vault using
``DefaultAzureCredential`` (container app managed identity). ``personal`` mode
has no managed identity and refuses a Key Vault URI, so the **process
environment** -- the systemd ``EnvironmentFile`` at ``~/.config/hid-broker/env``
-- is its only source. Both modes keep the environment behind the explicit
``BROKER_ALLOW_ENV_SECRETS=1`` opt-in. Without either source the providers are
left unconfigured and every upload is refused with ``cloud.not_configured`` --
the app still starts so ``/v1/healthz`` can report the gate. A fixture provider
is never a fallback here.

Nothing in the Key Vault path is exercised by the fixture smoke: no Key Vault,
no managed identity and no provider resource exist in this environment.
"""

from __future__ import annotations

import logging
import os
from collections.abc import Mapping
from dataclasses import dataclass

from .config import Settings
from .obs import log_event

logger = logging.getLogger("speech_broker.secrets")

SPEECH_SECRET_NAME = "azure-speech-key"
TRANSLATOR_SECRET_NAME = "azure-translator-key"
TOKEN_KEY_SECRET_NAME = "speech-broker-token-key"


@dataclass(frozen=True, slots=True)
class ProviderKeys:
    speech: str | None
    translator: str | None

    @property
    def complete(self) -> bool:
        return bool(self.speech and self.translator)


class SecretResolver:
    def __init__(self, settings: Settings, env: Mapping[str, str] | None = None) -> None:
        self._settings = settings
        # No explicit mapping means the process environment. A home host has no
        # managed identity, so for ``personal`` mode the systemd EnvironmentFile
        # is the only place the owner can put provider keys; defaulting to an
        # empty dict made those variables invisible to ``_get``. Still gated by
        # BROKER_ALLOW_ENV_SECRETS below, and never consulted in fixture mode.
        self._env: Mapping[str, str] = os.environ if env is None else env
        self._cache: dict[str, str] = {}

    def _from_key_vault(self, name: str) -> str | None:
        if not self._settings.key_vault_uri:
            return None
        try:
            from azure.identity import DefaultAzureCredential  # noqa: PLC0415
            from azure.keyvault.secrets import SecretClient  # noqa: PLC0415
        except ImportError:  # pragma: no cover - cloud image installs these
            log_event(logger, "secrets.sdk_missing", stage="provider",
                      code="cloud.not_configured", status="error")
            return None
        try:
            client = SecretClient(vault_url=self._settings.key_vault_uri,
                                  credential=DefaultAzureCredential())
            return client.get_secret(name).value
        except Exception:  # pragma: no cover - no vault in this environment
            log_event(logger, "secrets.fetch_failed", stage="provider",
                      code="cloud.not_configured", status="error")
            return None

    def _get(self, name: str, env_name: str) -> str | None:
        if name in self._cache:
            return self._cache[name]
        value = self._from_key_vault(name)
        if value is None and self._env.get("BROKER_ALLOW_ENV_SECRETS") == "1":
            value = self._env.get(env_name) or None
        if value:
            self._cache[name] = value
        return value

    def provider_keys(self) -> ProviderKeys:
        if self._settings.is_fixture:
            return ProviderKeys(speech=None, translator=None)
        return ProviderKeys(
            speech=self._get(SPEECH_SECRET_NAME, "AZURE_SPEECH_KEY"),
            translator=self._get(TRANSLATOR_SECRET_NAME, "AZURE_TRANSLATOR_KEY"),
        )

    def token_key(self) -> str | None:
        """Broker token signing key (base64), from Key Vault in cloud mode."""
        if self._settings.is_fixture:
            return None
        return self._get(TOKEN_KEY_SECRET_NAME, "BROKER_TOKEN_KEY_B64")
