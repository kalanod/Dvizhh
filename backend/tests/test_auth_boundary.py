"""HTTP routes use the session actor even when requests carry another user's UUID."""

from unittest.mock import AsyncMock, MagicMock
from uuid import UUID

import pytest
from api_identities import acting_as
from api_identities import test_actor as fake_actor
from fastapi.testclient import TestClient

from dvizh_backend.api.dependencies import get_discovery_viewer, get_event_service
from dvizh_backend.main import app

ACTOR_ID = UUID("00000000-0000-0000-0000-0000000000a1")
OTHER_USER_ID = UUID("00000000-0000-0000-0000-0000000000b2")
EVENT_BODY = {
    "title": "Meeting",
    "starts_at": "2026-12-01T18:00:00+00:00",
    "format": "ONLINE",
    "online_url": "https://example.com",
    "organizer_id": str(OTHER_USER_ID),
}


@pytest.mark.parametrize("path", ["/api/events", "/api/events/drafts"])
@pytest.mark.parametrize("actor,status", [(None, 401), (ACTOR_ID, 403)])
def test_event_creation_requires_matching_identity(monkeypatch, path, actor, status) -> None:
    service = MagicMock(create_event=AsyncMock())
    monkeypatch.setitem(app.dependency_overrides, get_event_service, lambda: service)
    monkeypatch.setitem(app.dependency_overrides, get_discovery_viewer, fake_actor)
    client = TestClient(app)
    response = client.post(path, json=EVENT_BODY, headers=acting_as(actor) if actor else {})

    assert response.status_code == status
    service.create_event.assert_not_awaited()


@pytest.mark.parametrize("actor,status", [(None, 401), (ACTOR_ID, 403)])
def test_event_viewer_query_cannot_set_session_identity(monkeypatch, actor, status) -> None:
    service = MagicMock(get_event=AsyncMock())
    monkeypatch.setitem(app.dependency_overrides, get_event_service, lambda: service)
    monkeypatch.setitem(app.dependency_overrides, get_discovery_viewer, fake_actor)
    client = TestClient(app)
    response = client.get(
        f"/api/events/{ACTOR_ID}",
        params={"viewer_id": str(OTHER_USER_ID)},
        headers=acting_as(actor) if actor else {},
    )

    assert response.status_code == status
    service.get_event.assert_not_awaited()
