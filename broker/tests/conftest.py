"""Shared pytest fixtures: fixture-mode app, attested broker, WSS driver."""

from __future__ import annotations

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
