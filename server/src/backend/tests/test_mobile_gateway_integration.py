"""Verify the Flutter contract through an isolated local Compose gateway."""

import os
from datetime import UTC, datetime, timedelta
from io import BytesIO
from urllib.parse import urlsplit
from uuid import uuid4

import httpx
import pytest
from PIL import Image

GATEWAY = os.getenv("MOBILE_GATEWAY_TEST_URL")
pytestmark = pytest.mark.skipif(not GATEWAY, reason="Requires an isolated Dvizh Compose gateway")
PASSWORD = "local-mobile-contract-test"


def create_account(http: httpx.Client) -> tuple[dict, dict, dict[str, str]]:
    username = f"mobile_{uuid4().hex}"
    registered = http.post("/api/auth/register", json={"username": username, "password": PASSWORD})
    assert registered.status_code == 201
    identity = registered.json()
    login = http.post("/api/auth/mobile/login", json={"login": username, "password": PASSWORD})
    assert login.status_code == 200 and not login.headers.get("set-cookie")
    tokens = login.json()
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    profile = http.post("/api/users", headers=headers, json={
        "id": identity["id"], "username": username, "display_name": "Mobile contract test",
    })
    assert profile.status_code == 201, profile.text
    assert profile.json()["id"] == identity["id"]
    return identity, tokens, headers


def test_flutter_contract_through_public_proxy() -> None:
    assert GATEWAY is not None
    assert urlsplit(GATEWAY).hostname == "127.0.0.1"
    with httpx.Client(base_url=GATEWAY, trust_env=False, timeout=15) as http:
        auth_schema = http.get("/api/auth/openapi.json").json()
        api_schema = http.get("/api/openapi.json").json()
        assert "/api/auth/mobile/login" in auth_schema["paths"]
        assert {"DvizhBearer": []} in auth_schema["paths"]["/api/auth/me"]["get"]["security"]
        event_discovery = api_schema["paths"]["/api/events/discovery"]["post"]
        assert {} in event_discovery["security"]
        event_create = api_schema["paths"]["/api/events/drafts"]["post"]
        assert {"DvizhBearer": []} in event_create["security"]
        assert {"DvizhBearer": []} in api_schema["paths"]["/api/settings"]["get"]["security"]
        assert http.get("/api/tags").status_code == 200
        mobile_headers = {"X-Dvizh-Client": "flutter"}
        web_types = http.get("/api/events/participation-types")
        mobile_types = http.get("/api/events/participation-types", headers=mobile_headers)
        assert web_types.status_code == mobile_types.status_code == 200
        assert [row["id"] for row in web_types.json()] == ["OPEN", "REQUEST", "FRIENDS", "PRIVATE"]
        assert [row["id"] for row in mobile_types.json()] == ["OPEN", "REQUEST", "FRIENDS"]
        assert all(row["name"] and row["description"] for row in web_types.json())
        discovery = http.post("/api/events/discovery", json={"include_map": False})
        assert discovery.status_code == 200 and "items" in discovery.json()["feed"]

        owner, owner_tokens, owner_headers = create_account(http)
        member, _, member_headers = create_account(http)
        event_body = {
            "organizer_id": owner["id"],
            "title": f"Mobile QA {uuid4().hex}",
            "starts_at": (datetime.now(UTC) + timedelta(days=7)).isoformat(),
            "timezone": "UTC",
            "format": "ONLINE",
            "online_url": "https://example.org/mobile-test",
        }
        assert http.post("/api/events/drafts", json=event_body).status_code == 401
        assert http.post(
            "/api/events/drafts", headers=member_headers, json=event_body,
        ).status_code == 403
        created = http.post("/api/events/drafts", headers=owner_headers, json=event_body)
        assert created.status_code == 201, created.text
        draft = created.json()
        event_path = f"/api/events/{draft['id']}"
        assert draft["status"] == "DRAFT" and draft["occurrence_id"]
        assert http.get(event_path, headers=member_headers).status_code in {403, 404}

        binary = BytesIO()
        Image.new("RGB", (4, 4), "red").save(binary, format="PNG")
        upload = http.post(
            "/api/media", params={"user_id": owner["id"], "filename": "cover.png"},
            headers={**owner_headers, "Content-Type": "application/octet-stream"},
            content=binary.getvalue(),
        )
        assert upload.status_code == 201, upload.text
        media = upload.json()
        cover = http.put(
            f"{event_path}/cover", params={"actor_id": owner["id"]},
            headers=owner_headers, json={"media_id": media["id"]},
        )
        assert cover.status_code == 200, cover.text
        assert http.get(media["content_url"], headers=owner_headers).status_code == 200
        assert http.get(media["content_url"], headers=member_headers).status_code in {403, 404}
        published = http.post(
            f"{event_path}/publish", headers=owner_headers, json={"actor_id": owner["id"]},
        )
        assert published.status_code == 200 and published.json()["status"] == "PUBLISHED"
        assert http.get(event_path).status_code == 200
        favorites = f"/api/users/{member['id']}/favorites"
        mark = f"{favorites}/{draft['id']}"
        assert http.put(mark, headers=member_headers).status_code == 200
        edit_body = {key: val for key, val in event_body.items() if key != "organizer_id"}
        edit_params = {"actor_id": owner["id"]}
        friends_event = http.put(
            event_path, params=edit_params, headers=owner_headers,
            json={**edit_body, "participation_type": "FRIENDS"},
        )
        assert friends_event.status_code == 200
        assert http.get(event_path, headers=member_headers).status_code in {403, 404}
        assert http.put(mark, headers=member_headers).status_code in {403, 404}
        assert http.get(favorites, headers=member_headers).json() == []
        assert http.get(media["content_url"]).status_code in {403, 404}
        member_notifications = f"/api/users/{member['id']}/notifications"
        assert http.get(member_notifications, headers=member_headers).json() == []
        assert http.post(f"{event_path}/invitations", headers=owner_headers, json={
            "actor_id": owner["id"], "invitee_id": member["id"],
        }).status_code == 403
        assert http.put(
            event_path, params=edit_params, headers=owner_headers, json=edit_body,
        ).status_code == 200
        join = http.post(
            f"{event_path}/participants", headers=member_headers, json={"user_id": member["id"]},
        )
        assert join.status_code in {200, 201}, join.text
        assert join.json()["status"] == "GOING"
        calendar = f"/api/users/{member['id']}/calendar"
        assert http.get(calendar, headers=owner_headers).status_code == 403
        own_calendar = http.get(calendar, headers=member_headers)
        assert own_calendar.status_code == 200
        assert "no-store" in own_calendar.headers["cache-control"]
        assert [event["id"] for event in own_calendar.json()] == [draft["id"]]
        private = http.put(
            event_path, params=edit_params, headers=owner_headers,
            json={**edit_body, "participation_type": "PRIVATE"},
        )
        assert private.status_code == 200, private.text
        assert http.get(event_path).status_code == 200
        mobile_member = {**member_headers, **mobile_headers}
        assert http.get(event_path, headers=mobile_member).status_code == 404
        assert http.get(calendar, headers=mobile_member).json() == []
        assert http.delete(event_path, params=edit_params, headers=owner_headers).status_code == 204
        notices = http.get(member_notifications, headers=member_headers).json()
        assert [item["kind"] for item in notices] == ["EVENT_CANCELLED"]

        new_tokens = http.post("/api/auth/mobile/refresh", json={
            "refresh_token": owner_tokens["refresh_token"],
        })
        assert new_tokens.status_code == 200
        ended = http.post("/api/auth/mobile/logout", json={
            "refresh_token": new_tokens.json()["refresh_token"],
        })
        assert ended.status_code == 204
        assert http.get("/api/auth/me", headers=owner_headers).status_code == 401

        web_login = http.post("/api/auth/login", json={
            "login": owner["username"], "password": PASSWORD,
        })
        assert web_login.status_code == 204
        profile_path = f"/api/users/{owner['id']}"
        change = {"display_name": "Web contract test"}
        assert http.patch(profile_path, json=change).status_code == 403
        assert http.patch(profile_path, headers={
            "X-Dvizh-Account": "1", "Origin": "https://other.invalid",
        }, json=change).status_code == 403
        assert http.patch(
            profile_path, headers={"X-Dvizh-Account": "1", "Origin": GATEWAY}, json=change,
        ).status_code == 200
