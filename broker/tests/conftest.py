"""Shared pytest fixtures: fixture-mode app, attested broker, WSS driver."""

from __future__ import annotations

import os
import sys
from collections.abc import Iterator
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "services" / "speech-broker"))
sys.path.insert(0, str(ROOT / "tests" / "fixtures"))

from app.config import Budgets, Limits, fixture_settings  # noqa: E402
from app.main import create_app  # noqa: E402
from client import Broker, Socket, load_manifest, turn_id  # noqa: E402
from app.providers.fakes import FixtureLibrary  # noqa: E402

# The secret resolver reads the process environment by default (that is how a
# home host supplies provider keys through its systemd EnvironmentFile). Tests
# must not inherit a developer's shell or a sourced env file: with ambient keys
# present, the cloud-mode "refused without credentials" tests would construct
# real adapters and attempt network calls. Per-test ``monkeypatch.setenv`` still
# works; this only clears the starting state.
_PROVIDER_ENV = ("AZURE_SPEECH_KEY", "AZURE_TRANSLATOR_KEY", "AZURE_KEY_VAULT_URI",
                 "BROKER_ALLOW_ENV_SECRETS", "BROKER_TOKEN_KEY_B64")


@pytest.fixture(scope="session", autouse=True)
def _hermetic_environment() -> None:
    for name in _PROVIDER_ENV:
        os.environ.pop(name, None)


@pytest.fixture(scope="session")
def repo_root() -> Path:
    return ROOT


@pytest.fixture(scope="session")
def fixtures_dir() -> Path:
    return ROOT / "tests" / "fixtures"


@pytest.fixture(scope="session")
def manifest(fixtures_dir: Path) -> dict:
    return load_manifest(fixtures_dir)


@pytest.fixture(scope="session")
def library(fixtures_dir: Path) -> FixtureLibrary:
    return FixtureLibrary(fixtures_dir)


@pytest.fixture()
def settings(fixtures_dir: Path):
    return fixture_settings(fixtures_dir)


@pytest.fixture()
def app(settings):
    return create_app(settings)


@pytest.fixture()
def client(app) -> Iterator[TestClient]:
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture()
def broker(client: TestClient) -> Broker:
    instance = Broker(client=client)
    instance.attest()
    return instance


@pytest.fixture()
def socket_factory(client: TestClient):
    sockets: list[Socket] = []

    def make(token: str) -> Socket:
        sock = Socket(client, token)
        sockets.append(sock)
        return sock

    yield make
    for sock in sockets:
        sock.close()


__all__ = ["Broker", "Socket", "turn_id", "Budgets", "Limits"]
