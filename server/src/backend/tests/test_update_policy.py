import asyncio
import httpx
import pytest
from fastapi.testclient import TestClient
from unittest.mock import AsyncMock

from dvizh_backend.main import app, update_policy
from dvizh_backend.services.update_policy import UpdatePolicy

HEADERS = {
    "X-Dvizh-Client": "flutter",
    "X-Dvizh-Platform": "android",
    "X-Dvizh-Channel": "beta",
    "X-Dvizh-Build": "41",
}
RELEASE = {"platform": "android", "channel": "beta", "minimum_build": 42, "latest_build": 48}


def test_gate_rejects_outdated_client_before_post(monkeypatch) -> None:
    monkeypatch.setattr(update_policy, "minimum_build", 42)
    client = TestClient(app)
    response = client.post("/api/events", headers=HEADERS)
    assert response.status_code == 409
    assert response.json()["code"] == "APP_UPDATE_REQUIRED"
    assert response.json()["detail"]
    assert client.get("/api").status_code == 200
    db = AsyncMock()
    monkeypatch.setattr(app.state, "database_service", db, raising=False)
    assert client.get("/api/health", headers=HEADERS).status_code == 200
    db.ping.assert_awaited_once()


@pytest.mark.parametrize(
    "change",
    [{"X-Dvizh-Build": build} for build in ("0", "", "42", "49", "-1", "test", "1" * 5000)]
    + [
        {"X-Dvizh-Platform": "ios"},
        {"X-Dvizh-Channel": "stable"},
        {"X-Dvizh-Client": "web"},
    ],
)
def test_gate_only_checks_versioned_android_beta(monkeypatch, change) -> None:
    monkeypatch.setattr(update_policy, "minimum_build", 42)
    assert TestClient(app).get("/api", headers=HEADERS | change).status_code == 200


def test_cache_retains_valid_policy_until_withdrawn() -> None:
    policy = UpdatePolicy()
    replies = iter(
        [
            httpx.Response(200, json=RELEASE),
            httpx.Response(503),
            httpx.Response(200, content=b"bad data"),
            httpx.Response(200, json=RELEASE | {"minimum_build": 49}),
            httpx.Response(200, json=RELEASE | {"minimum_build": 0}),
            httpx.Response(200, json=RELEASE | {"minimum_build": "1"}),
            httpx.Response(200, json=RELEASE | {"channel": "stable", "minimum_build": 1}),
            httpx.Response(204),
        ]
    )

    def respond(request: httpx.Request) -> httpx.Response:
        assert request.method == "GET"
        assert request.url.path == "/updates/v1/check"
        assert "authorization" not in request.headers
        return next(replies)

    async def check() -> None:
        async with httpx.AsyncClient(
                base_url="http://updates", transport=httpx.MockTransport(respond)
        ) as client:
            for expected in [42, 42, 42, 42, 42, 42, 42, 0]:
                await policy.refresh(client)
                assert policy.minimum_build == expected

    asyncio.run(check())


def test_background_refresh_does_not_block_startup_or_shutdown(monkeypatch) -> None:
    policy = UpdatePolicy()
    started = asyncio.Event()
    stopped = asyncio.Event()

    async def hang(client: httpx.AsyncClient) -> None:
        started.set()
        try:
            await asyncio.Event().wait()
        finally:
            stopped.set()

    monkeypatch.setattr(policy, "refresh", hang)

    async def check() -> None:
        async with asyncio.timeout(3):
            async with policy.monitor(""):
                await asyncio.sleep(0)
                assert not started.is_set()
            async with policy.monitor("http://updates"):
                await started.wait()
                assert policy.minimum_build == 0
            assert stopped.is_set()

    asyncio.run(check())
