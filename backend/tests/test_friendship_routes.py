from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import UUID

from api_identities import acting_as, fake_account
from api_identities import test_actor as fake_actor
from fastapi import FastAPI
from fastapi.testclient import TestClient

from dvizh_backend.api.dependencies import (
    get_discovery_viewer,
    get_event_service,
    get_optional_account,
    get_user_service,
)
from dvizh_backend.api.routers import friends, personal
from dvizh_backend.api.routers import users as profile_routes


def test_pair_route_does_not_shadow_the_friend_request_list() -> None:
    app = FastAPI()
    app.include_router(friends.router)
    app.include_router(personal.router)
    users = SimpleNamespace(
        get_friendship=AsyncMock(return_value=None),
        list_friendship_requests=AsyncMock(return_value=[]),
    )
    app.dependency_overrides[get_user_service] = lambda: users
    app.dependency_overrides[get_discovery_viewer] = fake_actor
    first = UUID("00000000-0000-0000-0000-000000000001")
    second = UUID("00000000-0000-0000-0000-000000000002")
    with TestClient(app) as client:
        response = client.get(f"/api/users/{first}/friends/{second}", headers=acting_as(first))
        assert response.status_code == 200
        assert response.json() is None
        users.get_friendship.assert_awaited_once_with(first, second)
        path = f"/api/users/{first}/friends/requests?direction=outgoing"
        response = client.get(path, headers=acting_as(first))
        assert response.status_code == 200
        assert response.json() == []
        users.list_friendship_requests.assert_awaited_once_with(
            first, incoming=False, offset=0, limit=20,
        )


def test_private_profile_routes_use_verified_account_before_accessing_data() -> None:
    app = FastAPI()
    app.include_router(profile_routes.router)
    app.include_router(personal.router)
    create_profile = AsyncMock()
    update_profile = AsyncMock()
    list_calendar = AsyncMock(return_value=[])
    app.dependency_overrides[get_user_service] = lambda: SimpleNamespace(
        create_profile=create_profile,
        update_profile=update_profile,
    )
    app.dependency_overrides[get_event_service] = lambda: SimpleNamespace(
        list_calendar=list_calendar,
    )
    app.dependency_overrides[get_discovery_viewer] = fake_actor
    app.dependency_overrides[get_optional_account] = fake_account
    owner = UUID("00000000-0000-0000-0000-000000000001")
    other = UUID("00000000-0000-0000-0000-000000000002")
    create = {"id": str(other), "username": "other", "display_name": "User"}
    calendar = f"/api/users/{owner}/calendar"
    owner_auth = acting_as(owner, "owner")
    with TestClient(app) as client:
        assert client.post("/api/users", json=create).status_code == 401
        assert client.post("/api/users", json=create, headers=owner_auth).status_code == 403
        assert client.post(
            "/api/users", json={**create, "id": str(owner)}, headers=owner_auth,
        ).status_code == 403
        assert client.patch(
            f"/api/users/{owner}", json={"username": "other"}, headers=owner_auth,
        ).status_code == 403
        assert client.get(calendar).status_code == 401
        assert client.get(calendar, headers=acting_as(other)).status_code == 403
        create_profile.assert_not_awaited()
        update_profile.assert_not_awaited()
        list_calendar.assert_not_awaited()
        assert client.get(calendar, headers=acting_as(owner)).json() == []
        list_calendar.assert_awaited_once_with(owner)
