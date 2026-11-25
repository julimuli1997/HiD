"""Azure Translator v3 adapter: request shape, endpoint, and error classification.

Everything here runs against ``httpx.MockTransport``: it verifies *our client*
(URL, query, headers, body, classification), not the Azure service. A live call
is provisioning-gated and recorded as "not exercised" in the evidence.
"""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest

from app.providers.azure_translator import AzureTranslator
from app.providers.base import ProviderError, TransientConnectionError

pytestmark = pytest.mark.fixture

TEXT = "Szeretnék egy asztalt foglalni holnapra."
TRANSLATED = "Ich möchte einen Tisch für morgen reservieren."


def _translator(handler, *, key: str = "test-key") -> AzureTranslator:
    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    return AzureTranslator(subscription_key=key, client=client)


def _call(translator: AzureTranslator, *, source="hu-HU", target="de-DE", text=TEXT):
    return asyncio.run(translator.translate(text=text, source_locale=source,
                                            target_locale=target, deadline_s=1.0))


def test_request_targets_the_europe_endpoint_with_api_version_3():
    captured: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured.append(request)
        return httpx.Response(200, json=[{"translations": [{"text": TRANSLATED, "to": "de"}]}])

    result = _call(_translator(handler))
    assert result.text == TRANSLATED
    assert result.engine == "cloud"
    assert result.attempts == 1
    request = captured[0]
    assert request.url.host == "api-eur.cognitive.microsofttranslator.com"
    assert request.url.path == "/translate"
    assert request.url.params["api-version"] == "3.0"
    assert request.url.params["from"] == "hu"
    assert request.url.params["to"] == "de"
    assert request.method == "POST"


def test_request_headers_carry_key_and_west_europe_region():
    captured: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured.append(request)
        return httpx.Response(200, json=[{"translations": [{"text": TRANSLATED}]}])

    _call(_translator(handler))
    headers = captured[0].headers
    assert headers["ocp-apim-subscription-key"] == "test-key"
    assert headers["ocp-apim-subscription-region"] == "westeurope"
    assert headers["content-type"].startswith("application/json")
    assert headers["x-clienttraceid"]


def test_request_body_is_the_v3_array_shape():
    captured: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured.append(request)
        return httpx.Response(200, json=[{"translations": [{"text": TRANSLATED}]}])

    _call(_translator(handler))
    assert json.loads(captured[0].content) == [{"Text": TEXT}]


def test_direction_de_to_hu_is_explicit():
    captured: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured.append(request)
        return httpx.Response(200, json=[{"translations": [{"text": "Szeretnék asztalt."}]}])

    _call(_translator(handler), source="de-DE", target="hu-HU", text="Ich möchte einen Tisch.")
    assert captured[0].url.params["from"] == "de"
    assert captured[0].url.params["to"] == "hu"


@pytest.mark.parametrize(("status", "code", "error_type"), [
    (401, "mt.unauthorized", ProviderError),
    (403, "mt.unauthorized", ProviderError),
    (429, "mt.quota_exceeded", ProviderError),
    (400, "mt.bad_request", ProviderError),
    (408, "mt.transient_retry_exhausted", TransientConnectionError),
    (500, "mt.transient_retry_exhausted", TransientConnectionError),
    (503, "mt.transient_retry_exhausted", TransientConnectionError),
])
def test_status_classification(status, code, error_type):
    translator = _translator(lambda request: httpx.Response(status, json={"error": {}}))
    with pytest.raises(error_type) as exc:
        _call(translator)
    assert exc.value.code == code


def test_connect_failure_is_transient():
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("boom", request=request)

    with pytest.raises(TransientConnectionError) as exc:
        _call(_translator(handler))
    assert exc.value.code == "mt.transient_retry_exhausted"


def test_read_timeout_is_transient():
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("slow", request=request)

    with pytest.raises(TransientConnectionError):
        _call(_translator(handler))


@pytest.mark.parametrize("payload", [
    {"not": "a list"},
    [{"translations": []}],
    [{"translations": [{"text": ""}]}],
    [{"translations": [{"text": 42}]}],
])
def test_malformed_response_is_a_bad_request(payload):
    translator = _translator(lambda request: httpx.Response(200, json=payload))
    with pytest.raises(ProviderError) as exc:
        _call(translator)
    assert exc.value.code == "mt.bad_request"


def test_unsupported_pair_is_refused_before_any_request():
    calls: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        return httpx.Response(200, json=[{"translations": [{"text": "x"}]}])

    with pytest.raises(ProviderError) as exc:
        _call(_translator(handler), source="hu-HU", target="hu-HU")
    assert exc.value.code == "mt.unsupported_pair"
    assert calls == []


def test_empty_text_is_refused_before_any_request():
    calls: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        return httpx.Response(200, json=[{"translations": [{"text": "x"}]}])

    with pytest.raises(ProviderError) as exc:
        _call(_translator(handler), text="   ")
    assert exc.value.code == "mt.empty_text"
    assert calls == []


def test_missing_key_is_not_configured():
    with pytest.raises(ProviderError) as exc:
        AzureTranslator(subscription_key="")
    assert exc.value.code == "cloud.not_configured"
