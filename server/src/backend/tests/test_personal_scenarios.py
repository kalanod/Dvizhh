"""HTTP scenarios against a migrated, disposable PostgreSQL test database."""

import asyncio
import httpx
import os
import pytest
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from datetime import UTC, datetime, timedelta
from decimal import Decimal
from sqlalchemy import func, select, update
from sqlalchemy.engine import make_url
from uuid import uuid4

from api_identities import acting_as, fake_account
from api_identities import test_actor as fake_actor
from dvizh_backend.api.dependencies import (
    get_database_service,
    get_discovery_viewer,
    get_optional_account,
)
from dvizh_backend.database.database_service import DatabaseService
from dvizh_backend.database.models import (
    EventInteraction,
    EventInvitation,
    EventManager,
    EventParticipation,
    ParticipationStatusHistory,
)
from dvizh_backend.database.models.enums import EventManagerRole, InteractionType
from dvizh_backend.main import app

TEST_DATABASE_URL = os.getenv("TEST_DATABASE_URL")
pytestmark = pytest.mark.skipif(not TEST_DATABASE_URL, reason="Requires isolated PostgreSQL")


@asynccontextmanager
async def client() -> AsyncIterator[tuple[httpx.AsyncClient, DatabaseService]]:
    assert TEST_DATABASE_URL is not None
    assert make_url(TEST_DATABASE_URL).database in {"dvizh_scenarios_test", "dvizh_media_test"}, (
        "Integration tests require a disposable dvizh_scenarios_test or dvizh_media_test database"
    )
    database = DatabaseService(TEST_DATABASE_URL)
    app.dependency_overrides[get_database_service] = lambda: database
    app.dependency_overrides[get_discovery_viewer] = fake_actor
    app.dependency_overrides[get_optional_account] = fake_account
    try:
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=app), base_url="http://test"
        ) as http:
            yield http, database
    finally:
        app.dependency_overrides.pop(get_database_service, None)
        app.dependency_overrides.pop(get_discovery_viewer, None)
        app.dependency_overrides.pop(get_optional_account, None)
        await database.dispose()


async def user(http: httpx.AsyncClient) -> str:
    user_id = str(uuid4())
    username = "u_" + uuid4().hex
    response = await http.post(
        "/api/users",
        headers=acting_as(user_id, username=username),
        json={
            "username": username,
            "display_name": "Test user",
        },
    )
    assert response.status_code == 201, response.text
    assert response.json()["id"] == user_id
    return user_id


async def event(
    http: httpx.AsyncClient, owner: str, *, draft: bool = False, **fields: object,
) -> dict:
    response = await http.post(
        "/api/events/drafts" if draft else "/api/events",
        headers=acting_as(owner),
        json={
            "organizer_id": owner,
            "title": "Test " + uuid4().hex,
            "starts_at": (datetime.now(UTC) + timedelta(days=7)).isoformat(),
            "format": "ONLINE",
            "online_url": "https://example.com/live",
            **fields,
        },
    )
    assert response.status_code == 201, response.text
    return response.json()


def test_personal_lists_sort_by_latest_start_before_pagination() -> None:
    async def scenario() -> None:
        async with client() as (http, _database):
            owner = await user(http)
            auth = acting_as(owner)
            now = datetime.now(UTC)
            dates = [(now + timedelta(days=days)).isoformat() for days in (9, 2, 5)]
            published = []
            for starts_at in dates:
                card = await event(http, owner, starts_at=starts_at)
                published.append(card["id"])
                response = await http.put(
                    f"/api/users/{owner}/favorites/{card['id']}", headers=auth,
                )
                assert response.status_code == 200, response.text

            async def check_pages(resource: str, ids: list[str]) -> None:
                path = f"/api/users/{owner}/{resource}"
                for offset, expected in ((0, [ids[0], ids[2]]), (2, [ids[1]])):
                    response = await http.get(
                        path, headers=auth,
                        params={"sort": "start_desc", "offset": offset, "limit": 2},
                    )
                    assert response.status_code == 200, response.text
                    assert [item["id"] for item in response.json()] == expected, (resource, offset)

            await check_pages("events", published)
            await check_pages("favorites", published)
            drafts = [
                (await event(http, owner, draft=True, starts_at=starts_at))["id"]
                for starts_at in dates
            ]
            await check_pages("drafts", drafts)

    asyncio.run(scenario())


def test_event_price_round_trips_as_one_rub_amount() -> None:
    async def scenario() -> None:
        async with client() as (http, _database):
            owner = await user(http)
            card = await event(http, owner, price="125.50")
            assert card["price"] == "125.50"
            assert card["price_type"] == "PAID"
            assert card["currency"] == "RUB"
            assert {"price_min", "price_max"}.isdisjoint(card)

            updated = await http.put(
                f"/api/events/{card['id']}",
                params={"actor_id": owner},
                headers=acting_as(owner),
                json={
                    "title": card["title"], "starts_at": card["starts_at"],
                    "format": "ONLINE", "online_url": card["online_url"], "price": 0,
                },
            )
            assert updated.status_code == 200, updated.text
            result = updated.json()
            assert Decimal(result["price"]) == 0
            assert result["price_type"] == "FREE"
            assert result["currency"] == "RUB"

    asyncio.run(scenario())


def test_feed_searches_whole_title_hashtags_case_insensitively() -> None:
    async def scenario() -> None:
        async with client() as (http, _database):
            owner = await user(http)
            hashtag = "#испанские_слизни_" + uuid4().hex
            matching = [
                await event(http, owner, title=f"Встреча {hashtag}"),
                await event(http, owner, title=f"({hashtag.upper()}), встреча"),
            ]
            for title in (
                    f"{hashtag}_летом", f"слово{hashtag}", f"#{hashtag}", "Другой движ",
            ):
                await event(http, owner, title=title, description=hashtag)
            await event(http, owner, title=hashtag, participation_type="PRIVATE")
            await event(http, owner, title=hashtag, draft=True)
            response = await http.get("/api/events", params={"q": hashtag})
            assert response.status_code == 200, response.text
            assert {item["id"] for item in response.json()} == {item["id"] for item in matching}

    asyncio.run(scenario())


@pytest.mark.parametrize("event_format", ["OFFLINE", "HYBRID"])
def test_address_only_location_round_trip(event_format: str) -> None:
    async def scenario() -> None:
        async with client() as (http, _database):
            owner = await user(http)
            online_url = "https://example.org/live" if event_format == "HYBRID" else None
            card = await event(
                http, owner, format=event_format, online_url=online_url,
                location={"address_line": "Main street, 10"},
            )
            assert card["location"]["latitude"] is None
            assert card["location"]["longitude"] is None
            response = await http.get(
                f"/api/events/{card['id']}?viewer_id={owner}", headers=acting_as(owner),
            )
            assert response.status_code == 200, response.text
            assert response.json()["location"]["address_line"] == "Main street, 10"
            for location in (
                    {"address_line": "Map point", "latitude": "55.75", "longitude": "37.61"},
                    {"address_line": "Another street, 20"},
            ):
                response = await http.put(
                    f"/api/events/{card['id']}?actor_id={owner}",
                    headers=acting_as(owner),
                    json={
                        "title": card["title"], "starts_at": card["starts_at"],
                        "format": event_format, "online_url": online_url, "location": location,
                    },
                )
                assert response.status_code == 200, response.text
            saved = response.json()["location"]
            assert saved["address_line"] == "Another street, 20"
            assert saved["latitude"] is None
            assert saved["longitude"] is None

    asyncio.run(scenario())


async def invite(http: httpx.AsyncClient, event_id: str, owner: str, recipient: str) -> str:
    response = await http.post(
        f"/api/events/{event_id}/invitations",
        headers=acting_as(owner),
        json={
            "actor_id": owner,
            "invitee_id": recipient,
        },
    )
    assert response.status_code == 200, response.text
    return response.json()["id"]


def test_profile_patch_and_friend_request_inboxes() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            first, second = await user(http), await user(http)
            first_auth, second_auth = acting_as(first), acting_as(second)
            first_requests = f"/api/users/{first}/friends/requests"
            second_requests = f"/api/users/{second}/friends/requests"
            response = await http.patch(
                f"/api/users/{first}",
                headers=first_auth,
                json={
                    "display_name": "Updated",
                    "bio": None,
                    "city": "Москва",
                },
            )
            assert response.status_code == 200, response.text
            assert response.json()["display_name"] == "Updated"
            assert response.json()["city"] == "Москва"
            assert "latitude" not in response.json() and "longitude" not in response.json()
            for patch in ({}, {"display_name": None}, {"latitude": "1"}, {"unknown": True}):
                assert (await http.patch(
                    f"/api/users/{first}", json=patch, headers=first_auth,
                )).status_code == 422
            name = (await http.get(f"/api/users/{second}")).json()["username"]
            assert (
                       await http.patch(
                           f"/api/users/{first}", json={"username": name},
                           headers=acting_as(first, name),
                       )
                   ).status_code == 409
            assert (await http.put(
                f"/api/users/{first}/friends/{second}", headers=first_auth,
            )).status_code == 200
            inbox = (await http.get(second_requests, headers=second_auth)).json()
            assert inbox[0]["user"]["id"] == first
            assert (await http.get(first_requests, headers=first_auth)).json() == []
            sent = (
                await http.get(
                    first_requests, params={"direction": "outgoing"}, headers=first_auth,
                )
            ).json()
            assert sent[0]["user"]["id"] == second
            assert (
                       await http.patch(
                           f"/api/users/{second}/friends/{first}",
                           headers=second_auth,
                           json={
                               "accept": True,
                           },
                       )
                   ).status_code == 200
            assert (await http.get(second_requests, headers=second_auth)).json() == []

    asyncio.run(scenario())


def test_favorites_dismissal_personal_cards_and_retry_logs() -> None:
    async def scenario() -> None:
        async with client() as (http, database):
            owner, viewer, other = await user(http), await user(http), await user(http)
            viewer_auth = acting_as(viewer)
            card = await event(http, owner)
            event_id = card["id"]
            favorites = f"/api/users/{viewer}/favorites"
            favorite = f"{favorites}/{event_id}"
            feed = f"/api/events?viewer_id={viewer}&limit=100"
            responses = await asyncio.gather(
                http.put(favorite, headers=viewer_auth), http.put(favorite, headers=viewer_auth),
            )
            assert all(response.status_code == 200 for response in responses)
            assert responses[0].json()["personal_state"]["is_favorite"]
            mine = await http.get(favorites, headers=viewer_auth)
            assert event_id in {item["id"] for item in mine.json()}
            other_favorites = await http.get(
                f"/api/users/{other}/favorites", headers=acting_as(other),
            )
            assert other_favorites.json() == []
            dismissal = f"/api/users/{viewer}/dismissed/{event_id}"
            for _ in range(2):
                assert (await http.put(dismissal, headers=viewer_auth)).status_code == 200
            dismissed_feed = await http.get(feed, headers=viewer_auth)
            assert event_id not in {item["id"] for item in dismissed_feed.json()}
            detailed = await http.get(
                f"/api/events/{event_id}?viewer_id={viewer}", headers=viewer_auth,
            )
            state = detailed.json()["personal_state"]
            assert state == {
                "is_favorite": False,
                "is_dismissed": True,
                "participation_status": None,
                "invitation_id": None,
                "available_actions": ["JOIN"],
            }
            assert (await http.get(f"/api/events/{event_id}")).json()["personal_state"] is None
            mine = await http.get(favorites, headers=viewer_auth)
            assert event_id not in {item["id"] for item in mine.json()}
            restored = await http.put(favorite, headers=viewer_auth)
            assert restored.json()["personal_state"] == {
                "is_favorite": True,
                "is_dismissed": False,
                "participation_status": None,
                "invitation_id": None,
                "available_actions": ["JOIN"],
            }
            cleared_dismissal = await http.delete(dismissal, headers=viewer_auth)
            assert cleared_dismissal.json()["personal_state"]["is_favorite"]
            restored_feed = await http.get(feed, headers=viewer_auth)
            assert event_id in {item["id"] for item in restored_feed.json()}
            for _ in range(2):
                assert (await http.delete(favorite, headers=viewer_auth)).status_code == 200
            async with database.session() as session:
                rows = (
                    await session.execute(
                        select(EventInteraction.type, func.count())
                        .where(EventInteraction.user_id == viewer)
                        .group_by(EventInteraction.type)
                    )
                ).all()
                assert dict(rows) == {
                    InteractionType.FAVORITE_ADD: 2,
                    InteractionType.FAVORITE_REMOVE: 2,
                    InteractionType.NOT_INTERESTED: 1,
                }
            opposing = await asyncio.gather(
                http.put(favorite, headers=viewer_auth), http.put(dismissal, headers=viewer_auth),
            )
            assert all(response.status_code == 200 for response in opposing)
            for response in opposing:
                state = response.json()["personal_state"]
                assert state["is_favorite"] != state["is_dismissed"]
            final = await http.get(f"/api/events/{event_id}", headers=viewer_auth)
            state = final.json()["personal_state"]
            assert state["is_favorite"] != state["is_dismissed"]
            missing = await http.put(f"{favorites}/{uuid4()}", headers=viewer_auth)
            assert missing.status_code == 404

    asyncio.run(scenario())


def test_my_events_and_participation_states() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            owner, participant = await user(http), await user(http)
            owner_auth, participant_auth = acting_as(owner), acting_as(participant)
            card = await event(http, owner, participation_type="REQUEST")
            event_id = card["id"]
            participant_events = f"/api/users/{participant}/events"
            requested_events = f"{participant_events}?kind=requested"
            assert (await http.get(participant_events, headers=participant_auth)).json() == []
            organized = (await http.get(f"/api/users/{owner}/events", headers=owner_auth)).json()
            assert [item["id"] for item in organized] == [event_id]
            assert (
                       await http.post(
                           f"/api/events/{event_id}/participants",
                           headers=participant_auth,
                           json={
                               "user_id": participant,
                           },
                       )
                   ).json()["status"] == "REQUESTED"
            requests = (await http.get(requested_events, headers=participant_auth)).json()
            assert requests[0]["personal_state"]["participation_status"] == "REQUESTED"
            assert (
                       await http.patch(
                           f"/api/events/{event_id}/participants/{participant}",
                           headers=owner_auth,
                           json={
                               "actor_id": owner,
                               "accept": False,
                               "reason": "Full group",
                           },
                       )
                   ).json()["status"] == "REJECTED"
            rejected_event = await http.get(
                f"/api/events/{event_id}?viewer_id={participant}", headers=participant_auth,
            )
            assert rejected_event.json()["personal_state"]["participation_status"] == "REJECTED"
            assert (await http.get(requested_events, headers=participant_auth)).json() == []
            assert (
                       await http.post(
                           f"/api/events/{event_id}/participants",
                           headers=participant_auth,
                           json={
                               "user_id": participant,
                           },
                       )
                   ).status_code == 409
            open_card = await event(http, owner)
            assert (
                       await http.post(
                           f"/api/events/{open_card['id']}/participants",
                           headers=participant_auth,
                           json={
                               "user_id": participant,
                           },
                       )
                   ).json()["status"] == "GOING"
            going = (await http.get(
                participant_events, params={"kind": "participating"}, headers=participant_auth,
            )).json()
            assert going[0]["personal_state"]["participation_status"] == "GOING"
            assert (
                       await http.get(f"{participant_events}?kind=wrong", headers=participant_auth)
                   ).status_code == 422
            assert (
                       await http.get(
                           f"/api/users/{participant}/favorites?limit=101",
                           headers=participant_auth,
                       )
                   ).status_code == 422

    asyncio.run(scenario())


def test_invitation_permission_capacity_and_idempotent_acceptance() -> None:
    async def scenario() -> None:
        async with client() as (http, database):
            owner, first, second, stranger = [await user(http) for _ in range(4)]
            card = await event(http, owner, participation_type="PRIVATE", capacity=1)
            event_id = card["id"]
            assert (
                       await http.post(
                           f"/api/events/{event_id}/invitations",
                           headers=acting_as(stranger),
                           json={
                               "actor_id": stranger,
                               "invitee_id": first,
                           },
                       )
                   ).status_code == 403
            invitations = [
                await invite(http, event_id, owner, recipient) for recipient in (first, second)
            ]
            assert await invite(http, event_id, owner, first) == invitations[0]
            received = await http.get(f"/api/users/{first}/invitations", headers=acting_as(first))
            inbox = received.json()
            assert inbox[0]["event"]["id"] == event_id
            assert inbox[0]["invitation"]["id"] == invitations[0]
            assert (
                       await http.patch(
                           f"/api/invitations/{invitations[0]}",
                           headers=acting_as(stranger),
                           json={
                               "user_id": stranger,
                               "accept": True,
                           },
                       )
                   ).status_code == 403
            responses = await asyncio.gather(
                *[
                    http.patch(
                        f"/api/invitations/{invitation_id}",
                        headers=acting_as(recipient),
                        json={
                            "user_id": recipient,
                            "accept": True,
                        },
                    )
                    for invitation_id, recipient in zip(invitations, (first, second), strict=True)
                ]
            )
            assert sorted(response.status_code for response in responses) == [200, 409]
            winner = 0 if responses[0].status_code == 200 else 1
            loser = (second, first)[winner]
            inbox = await http.get(f"/api/users/{loser}/invitations", headers=acting_as(loser))
            state = inbox.json()[0]["event"]["personal_state"]
            assert state["available_actions"] == ["DECLINE_INVITATION"]
            for _ in range(2):
                retry = await http.patch(
                    f"/api/invitations/{invitations[winner]}",
                    headers=acting_as((first, second)[winner]),
                    json={
                        "user_id": (first, second)[winner],
                        "accept": True,
                    },
                )
                assert retry.status_code == 200, retry.text
            async with database.session() as session:
                participations = (
                    await session.scalars(
                        select(EventParticipation).where(
                            EventParticipation.occurrence_id == card["occurrence_id"]
                        )
                    )
                ).all()
                assert len(participations) == 1
                assert (
                           await session.scalar(
                               select(func.count())
                               .select_from(ParticipationStatusHistory)
                               .where(ParticipationStatusHistory.participation_id == participations[
                                   0].id)
                           )
                       ) == 1

    asyncio.run(scenario())


def test_flutter_cannot_create_or_convert_an_event_to_private() -> None:
    async def scenario() -> None:
        async with client() as (http, _database):
            owner = await user(http)
            headers = {**acting_as(owner), "X-Dvizh-Client": "flutter"}
            fields = {
                "title": "Private test",
                "starts_at": (datetime.now(UTC) + timedelta(days=7)).isoformat(),
                "format": "ONLINE",
                "online_url": "https://example.com/live",
                "participation_type": "PRIVATE",
            }
            for path in ("/api/events", "/api/events/drafts"):
                created = await http.post(path, headers=headers, json={
                    **fields, "organizer_id": owner,
                })
                assert created.status_code == 403, created.text

            card = await event(http, owner)
            path = f"/api/events/{card['id']}"
            edited = await http.put(path, params={"actor_id": owner}, headers=headers, json=fields)
            assert edited.status_code == 403, edited.text
            stored = await http.get(path, headers=headers)
            assert stored.status_code == 200, stored.text
            assert stored.json()["participation_type"] == "OPEN"

    asyncio.run(scenario())


def test_link_and_personal_invitation_share_enrollment_and_discovery() -> None:
    async def scenario() -> None:
        async with client() as (http, database):
            owner, by_link, by_invitation, other = [await user(http) for _ in range(4)]
            hashtag = "#закрытое_" + uuid4().hex
            card = await event(
                http, owner, title=hashtag, participation_type="PRIVATE",
                format="OFFLINE", online_url=None,
                location={"address_line": "Test point", "latitude": "60", "longitude": "30"},
            )
            assert card["participation_type"] == "PRIVATE"
            event_url = f"/api/events/{card['id']}"
            assert (await http.get(event_url)).status_code == 200
            mobile = {"X-Dvizh-Client": "flutter"}
            assert (await http.get(event_url, headers=mobile)).status_code == 404
            web_catalog = await http.get("/api/events/participation-types")
            assert web_catalog.status_code == 200, web_catalog.text
            assert [kind["id"] for kind in web_catalog.json()] == [
                "OPEN", "REQUEST", "FRIENDS", "PRIVATE",
            ]
            catalog = await http.get("/api/events/participation-types", headers=mobile)
            assert catalog.status_code == 200, catalog.text
            assert [kind["id"] for kind in catalog.json()] == ["OPEN", "REQUEST", "FRIENDS"]
            assert all(kind["name"] and kind["description"] for kind in catalog.json())
            invitations = [
                await invite(http, card["id"], owner, recipient)
                for recipient in (by_link, by_invitation)
            ]

            async def check_discovery(
                viewer: str | None, *, visible: bool, use_flutter: bool = False,
            ) -> None:
                headers = acting_as(viewer) if viewer is not None else {}
                if use_flutter:
                    headers = {**headers, **mobile}
                expected = [card["id"]] if visible else []
                listing = await http.get("/api/events", params={"q": hashtag}, headers=headers)
                assert listing.status_code == 200, listing.text
                assert [item["id"] for item in listing.json()] == expected
                discovery = await http.post("/api/events/discovery", headers=headers, json={
                    "filters": {"q": hashtag},
                    "include_map": True,
                    "viewport": {
                        "west": 29, "east": 31, "south": 59, "north": 61, "zoom": 24,
                        "center": {"longitude": 30, "latitude": 60},
                    },
                })
                assert discovery.status_code == 200, discovery.text
                result = discovery.json()
                assert [item["id"] for item in result["feed"]["items"]] == expected
                assert [item["event_id"] for item in result["map"]["items"]] == expected

            await check_discovery(by_invitation, visible=False)
            async with database.session() as session:
                # Simulate a pending RSVP preserved by the participation type migration.
                session.add(EventParticipation(
                    occurrence_id=card["occurrence_id"], user_id=by_link, status="REQUESTED",
                ))
            await check_discovery(by_link, visible=False)
            joined = await http.post(
                f"{event_url}/participants", headers=acting_as(by_link), json={"user_id": by_link},
            )
            assert joined.status_code == 200, joined.text
            assert joined.json()["status"] == "GOING"
            inbox = await http.get(f"/api/users/{by_link}/invitations", headers=acting_as(by_link))
            assert inbox.status_code == 200, inbox.text
            assert inbox.json() == []
            for invitation_id, recipient in zip(invitations, (by_link, by_invitation), strict=True):
                accepted = await http.patch(
                    f"/api/invitations/{invitation_id}", headers=acting_as(recipient),
                    json={"user_id": recipient, "accept": True},
                )
                assert accepted.status_code == 200, accepted.text
                assert accepted.json()["status"] == "ACCEPTED"
                await check_discovery(recipient, visible=True)
                await check_discovery(recipient, visible=False, use_flutter=True)
                mobile_actor = {**acting_as(recipient), **mobile}
                mobile_detail = await http.get(event_url, headers=mobile_actor)
                assert mobile_detail.status_code == 404, mobile_detail.text
                mobile_calendar = await http.get(
                    f"/api/users/{recipient}/calendar", headers=mobile_actor,
                )
                assert mobile_calendar.status_code == 200, mobile_calendar.text
                assert mobile_calendar.json() == []
            for viewer in (None, other):
                await check_discovery(viewer, visible=False)
            await check_discovery(owner, visible=True)
            await check_discovery(owner, visible=True, use_flutter=True)
            cancelled = await http.delete(
                f"{event_url}/participants/{by_link}", headers=acting_as(by_link),
            )
            assert cancelled.status_code == 204, cancelled.text
            await check_discovery(by_link, visible=False)

    asyncio.run(scenario())


@pytest.mark.parametrize("participation_type", ["OPEN", "FRIENDS", "PRIVATE"])
def test_author_keeps_own_event_in_flutter_after_dismissal(participation_type: str) -> None:
    async def scenario() -> None:
        async with client() as (http, _database):
            owner = await user(http)
            mobile = {**acting_as(owner), "X-Dvizh-Client": "flutter"}
            title = "#ownership_" + uuid4().hex
            card = await event(
                http, owner, title=title, participation_type=participation_type,
                format="OFFLINE", online_url=None,
                location={"address_line": "Test point", "latitude": "60", "longitude": "30"},
            )
            event_id = card["id"]
            detail = await http.get(f"/api/events/{event_id}", headers=mobile)
            assert detail.status_code == 200, detail.text
            dismissed = await http.put(
                f"/api/users/{owner}/dismissed/{event_id}", headers=mobile,
            )
            assert dismissed.status_code == 200, dismissed.text
            assert dismissed.json()["personal_state"]["is_dismissed"]

            payload = {
                "filters": {"q": title},
                "viewport": {
                    "west": 29, "east": 31, "south": 59, "north": 61, "zoom": 24,
                    "center": {"longitude": 30, "latitude": 60},
                },
            }
            response = await http.post("/api/events/discovery", headers=mobile, json=payload)
            assert response.status_code == 200, response.text
            data = response.json()
            assert [item["id"] for item in data["feed"]["items"]] == [event_id]
            assert [item["event_id"] for item in data["map"]["items"]] == [event_id]

            cell = await http.post("/api/events/discovery/cell", headers=mobile, json=payload)
            assert cell.status_code == 200, cell.text
            assert [item["event"]["id"] for item in cell.json()["items"]] == [event_id]

    asyncio.run(scenario())


def test_expired_declined_revoked_and_manager_invitations() -> None:
    async def scenario() -> None:
        async with client() as (http, database):
            owner, recipient, manager = [await user(http) for _ in range(3)]
            recipient_auth, manager_auth = acting_as(recipient), acting_as(manager)
            card = await event(http, owner, participation_type="PRIVATE")
            async with database.session() as session:
                session.add(
                    EventManager(
                        event_id=card["id"], user_id=manager, role=EventManagerRole.MANAGER
                    )
                )
            invitation_id = await invite(http, card["id"], manager, recipient)
            for _ in range(2):
                assert (
                           await http.patch(
                               f"/api/invitations/{invitation_id}",
                               headers=recipient_auth,
                               json={
                                   "user_id": recipient,
                                   "accept": False,
                               },
                           )
                       ).json()["status"] == "DECLINED"
            assert await invite(http, card["id"], owner, recipient) == invitation_id
            async with database.session() as session:
                await session.execute(
                    update(EventInvitation)
                    .where(EventInvitation.id == invitation_id)
                    .values(status="EXPIRED")
                )
            inbox = await http.get(f"/api/users/{recipient}/invitations", headers=recipient_auth)
            assert inbox.json() == []
            assert (
                       await http.patch(
                           f"/api/invitations/{invitation_id}",
                           headers=recipient_auth,
                           json={
                               "user_id": recipient,
                               "accept": True,
                           },
                       )
                   ).status_code == 409
            assert await invite(http, card["id"], owner, recipient) == invitation_id
            assert (
                       await http.delete(
                           f"/api/invitations/{invitation_id}?actor_id={recipient}",
                           headers=recipient_auth,
                       )
                   ).status_code == 403
            for _ in range(2):
                assert (
                           await http.delete(
                               f"/api/invitations/{invitation_id}?actor_id={manager}",
                               headers=manager_auth,
                           )
                       ).json()["status"] == "REVOKED"
            assert (
                       await http.patch(
                           f"/api/invitations/{invitation_id}",
                           headers=recipient_auth,
                           json={
                               "user_id": recipient,
                               "accept": True,
                           },
                       )
                   ).status_code == 409

    asyncio.run(scenario())


def test_organizer_can_list_and_revoke_sent_invitations_after_reload() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            owner, recipient = await user(http), await user(http)
            owner_auth, recipient_auth = acting_as(owner), acting_as(recipient)
            card = await event(http, owner)
            invitation_id = await invite(http, card["id"], owner, recipient)
            path = f"/api/events/{card['id']}/invitations"
            denied = await http.get(path, params={"actor_id": recipient}, headers=recipient_auth)
            assert denied.status_code == 403
            listed = await http.get(
                path, params={"actor_id": owner, "limit": 1}, headers=owner_auth,
            )
            assert listed.status_code == 200, listed.text
            assert listed.json()[0]["id"] == invitation_id
            later = await http.get(
                path, params={"actor_id": owner, "offset": 1}, headers=owner_auth,
            )
            assert later.json() == []
            revoked = await http.delete(
                f"/api/invitations/{invitation_id}", params={"actor_id": owner}, headers=owner_auth,
            )
            assert revoked.status_code == 200, revoked.text
            refreshed = await http.get(path, params={"actor_id": owner}, headers=owner_auth)
            assert refreshed.json()[0]["status"] == "REVOKED"
            inbox = await http.get(f"/api/users/{recipient}/invitations", headers=recipient_auth)
            assert inbox.json() == []

    asyncio.run(scenario())


def test_participation_graph_and_invitation_projection() -> None:
    async def scenario() -> None:
        async with client() as (http, database):
            owner, member, other = await user(http), await user(http), await user(http)
            auth = acting_as(member)
            admin = acting_as(owner)
            card = await event(http, owner, participation_type="REQUEST", capacity=1)
            url = f"/api/events/{card['id']}"
            roster = f"{url}/participants"
            invitation = await invite(http, card["id"], owner, member)

            async def detail():
                response = await http.get(url, headers=auth)
                assert response.status_code == 200, response.text
                return response.json()

            async def manage(action, expected=200, actor=owner, target=member):
                response = await http.patch(
                    f"{roster}/{target}", headers=acting_as(actor),
                    json={"actor_id": actor, "action": action},
                )
                assert response.status_code == expected, response.text
                return response.json()

            invited = await detail()
            assert invited["participants_count"] == 0
            state = invited["personal_state"]
            assert state["participation_status"] == "INVITED"
            assert state["invitation_id"] == invitation
            assert state["available_actions"] == ["ACCEPT_INVITATION", "DECLINE_INVITATION"]
            assert (await http.get(roster, headers=admin)).json()[0]["status"] == "INVITED"
            assert (await http.get(roster, headers=acting_as(other))).json() == []
            assert (await http.get(f"/api/users/{member}/calendar", headers=auth)).json() == []
            answer = f"/api/invitations/{invitation}"
            response = await http.patch(answer, headers=auth, json={
                "user_id": member, "accept": False,
            })
            assert response.status_code == 200
            assert (await detail())["personal_state"]["available_actions"] == ["REQUEST"]
            assert await invite(http, card["id"], owner, member) == invitation
            response = await http.patch(answer, headers=auth, json={
                "user_id": member, "accept": True,
            })
            assert response.status_code == 200
            assert (await detail())["participants_count"] == 1
            await manage("EXCLUDE", 403, actor=other)
            await manage("REJECT", 409)
            excluded = await manage("EXCLUDE")
            assert excluded["status"] == "REJECTED"
            assert excluded["available_actions"] == ["RESTORE", "REOPEN"]
            assert (await detail())["personal_state"]["available_actions"] == []
            assert (await http.get(roster, headers=acting_as(other))).json() == []
            for collection in ("events?kind=participating", "events?kind=requested", "calendar"):
                response = await http.get(f"/api/users/{member}/{collection}", headers=auth)
                assert response.json() == []
            response = await http.post(roster, headers=auth, json={"user_id": member})
            assert response.status_code == 409
            response = await http.post(f"{url}/invitations", headers=admin, json={
                "actor_id": owner, "invitee_id": member,
            })
            assert response.status_code == 409
            response = await http.patch(answer, headers=auth, json={
                "user_id": member, "accept": True,
            })
            assert response.status_code == 409
            assert (await manage("REOPEN"))["status"] == "REQUESTED"
            assert (await manage("APPROVE"))["status"] == "GOING"
            assert (await manage("MARK_ATTENDED"))["status"] == "ATTENDED"
            assert (await detail())["participants_count"] == 1
            assert (await manage("MARK_NO_SHOW"))["status"] == "NO_SHOW"
            assert (await detail())["participants_count"] == 0
            await http.post(roster, headers=acting_as(other), json={"user_id": other})
            await manage("APPROVE", target=other)
            await manage("MARK_ATTENDED", 409)
            await http.delete(f"{roster}/{other}", headers=acting_as(other))
            await manage("RESTORE", 409, target=other)
            assert (await manage("MARK_ATTENDED"))["status"] == "ATTENDED"
            async with database.session() as session:
                changes = (await session.scalars(
                    select(ParticipationStatusHistory.to_status)
                    .join(EventParticipation)
                    .where(EventParticipation.user_id == member)
                    .order_by(ParticipationStatusHistory.id)
                )).all()
                assert changes == [
                    "GOING", "REJECTED", "REQUESTED", "GOING", "ATTENDED", "NO_SHOW", "ATTENDED",
                ]

    asyncio.run(scenario())


def test_friend_preview_ranks_shared_past_participations() -> None:
    async def scenario() -> None:
        async with client() as (http, database):
            me, host = await user(http), await user(http)
            auth = acting_as(me)
            url = f"/api/users/{me}/friends"
            assert (await http.get(url + "/preview", headers=auth)).json() == {
                "items": [], "total": 0,
            }
            assert (await http.get(url + "/preview", headers=acting_as(host))).status_code == 403
            friends = [await user(http) for _ in range(4)]
            for friend in [*friends, host]:
                assert (await http.put(f"{url}/{friend}", headers=auth)).status_code == 200
                if friend != host:
                    response = await http.patch(
                        f"/api/users/{friend}/friends/{me}", headers=acting_as(friend),
                        json={"accept": True},
                    )
                    assert response.status_code == 200
            for days in (-1, -2, -3, 1, 2):
                start = datetime.now(UTC) + timedelta(days=days)
                card = await event(http, host, starts_at=start.isoformat())
                going = friends[:4 + days] if days < 0 else friends[3:]
                async with database.session() as session:
                    for uid in [me, *friends]:
                        session.add(EventParticipation(
                            occurrence_id=card["occurrence_id"], user_id=uid,
                            status="GOING" if uid == me or uid in going else "REJECTED",
                        ))
            data = (await http.get(url + "/preview", headers=auth)).json()
            assert data["total"] == 4
            assert [item["id"] for item in data["items"]] == friends[:3]

    asyncio.run(scenario())
