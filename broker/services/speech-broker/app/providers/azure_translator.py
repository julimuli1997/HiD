"""Azure AI Translator Text v3 adapter (Europe endpoint, explicit hu/de pair).

Endpoint and resource region are fixed by ADR-001:
``https://api-eur.cognitive.microsofttranslator.com/translate?api-version=3.0``
with a West Europe resource. The pair is never inferred: ``from`` and ``to`` are
always sent explicitly, and only ``hu`` <-> ``de`` is accepted.

The request shape, headers, retry policy and error classification are verified
locally against an ``httpx.MockTransport`` (``tests/test_azure_translator.py``).
A live provider call is *not* part of that evidence.
"""

from __future__ import annotations

import asyncio
import time
import uuid
from typing import Final

import httpx

from ..config import TRANSLATOR_API_VERSION, TRANSLATOR_ENDPOINT
from .base import MTResult, ProviderError, TransientConnectionError, supported_pair

LOCALE_TO_LANGUAGE: Final[dict[str, str]] = {"hu-HU": "hu", "de-DE": "de"}

# Error details of the Translator REST API, mapped once onto stable codes.
_AUTH_STATUS: Final[frozenset[int]] = frozenset({401, 403})
_TRANSIENT_STATUS: Final[frozenset[int]] = frozenset({408, 500, 502, 503, 504})


class AzureTranslator:
    name = "azure"

    def __init__(self, *, subscription_key: str, region: str = "westeurope",
                 endpoint: str = TRANSLATOR_ENDPOINT,
                 api_version: str = TRANSLATOR_API_VERSION,
                 client: httpx.AsyncClient | None = None,
                 backoff_s: float = 0.2) -> None:
        if not subscription_key:
            raise ProviderError("cloud.not_configured", detail="translator_key")
        self._key = subscription_key
        self._region = region
        self._endpoint = endpoint.rstrip("/")
        self._api_version = api_version
        self._client = client
        self._backoff = backoff_s

    def _url(self, source_language: str, target_language: str) -> str:
        return (f"{self._endpoint}/translate?api-version={self._api_version}"
                f"&from={source_language}&to={target_language}")

    def _headers(self) -> dict[str, str]:
        return {
            "Ocp-Apim-Subscription-Key": self._key,
            "Ocp-Apim-Subscription-Region": self._region,
            "Content-Type": "application/json",
            "X-ClientTraceId": str(uuid.uuid4()),
            "Accept": "application/json",
        }

    async def translate(self, *, text: str, source_locale: str, target_locale: str,
                        deadline_s: float) -> MTResult:
        if not supported_pair(source_locale, target_locale):
            raise ProviderError("mt.unsupported_pair", detail="pair")
        if not text.strip():
            raise ProviderError("mt.empty_text", detail="empty")
        source_language = LOCALE_TO_LANGUAGE[source_locale]
        target_language = LOCALE_TO_LANGUAGE[target_locale]
        started = time.perf_counter()
        translated = await self._attempt(text, source_language, target_language,
                                         timeout_s=deadline_s)
        return MTResult(
            text=translated,
            engine="cloud",
            latency_ms=int((time.perf_counter() - started) * 1000),
            attempts=1,
        )

    async def _attempt(self, text: str, source_language: str, target_language: str,
                       timeout_s: float) -> str:
        payload = [{"Text": text}]
        try:
            if self._client is not None:
                response = await self._client.post(
                    self._url(source_language, target_language),
                    headers=self._headers(), json=payload, timeout=timeout_s)
            else:
                async with httpx.AsyncClient(timeout=timeout_s) as client:
                    response = await client.post(
                        self._url(source_language, target_language),
                        headers=self._headers(), json=payload)
        except (httpx.ConnectError, httpx.ConnectTimeout, httpx.ReadTimeout,
                httpx.PoolTimeout, httpx.RemoteProtocolError, httpx.WriteError) as exc:
            raise TransientConnectionError("mt.transient_retry_exhausted",
                                           detail=type(exc).__name__) from exc
        except httpx.HTTPError as exc:  # pragma: no cover - rare transport faults
            raise ProviderError("mt.provider_unavailable", detail=type(exc).__name__) from exc
        return self._parse(response, timeout_s)

    @staticmethod
    def _parse(response: httpx.Response, timeout_s: float) -> str:
        status = response.status_code
        if status in _AUTH_STATUS:
            raise ProviderError("mt.unauthorized", detail=f"status:{status}")
        if status == 429:
            raise ProviderError("mt.quota_exceeded", detail="status:429")
        if status == 400:
            raise ProviderError("mt.bad_request", detail="status:400")
        if status in _TRANSIENT_STATUS:
            raise TransientConnectionError("mt.transient_retry_exhausted",
                                           detail=f"status:{status}")
        if status >= 400:  # pragma: no cover - unexpected API status
            raise ProviderError("mt.provider_unavailable", detail=f"status:{status}")
        try:
            body = response.json()
            translated = body[0]["translations"][0]["text"]
        except (ValueError, KeyError, IndexError, TypeError) as exc:
            raise ProviderError("mt.bad_request", detail="response_shape") from exc
        if not isinstance(translated, str) or not translated.strip():
            raise ProviderError("mt.bad_request", detail="empty_translation")
        del timeout_s
        return translated
