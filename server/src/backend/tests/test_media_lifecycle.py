"""HTTP tests require dedicated PostgreSQL and SeaweedFS test instances."""

import asyncio
import httpx
import os
import pytest
from PIL import Image
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from datetime import UTC, datetime, timedelta
from io import BytesIO
from sqlalchemy import func, select
from sqlalchemy.engine import make_url
from uuid import UUID, uuid4

from api_identities import acting_as, fake_account
from api_identities import test_actor as fake_actor
from dvizh_backend.api.dependencies import (
    get_database_service,
    get_discovery_viewer,
    get_media_storage,
    get_optional_account,
)
from dvizh_backend.config import Settings, get_settings
from dvizh_backend.database.database_service import DatabaseService
from dvizh_backend.database.models import (
    EventFavorite,
    EventManager,
    Friendship,
    MediaAsset,
)
from dvizh_backend.database.models.enums import EventManagerRole, FriendshipStatus
from dvizh_backend.main import app
from dvizh_backend.services.media_errors import StorageUnavailableError
from dvizh_backend.storage import MediaStorage
from test_personal_scenarios import user as user

TEST_DATABASE_URL = os.getenv("TEST_DATABASE_URL")
TEST_S3_ENDPOINT = os.getenv("TEST_S3_ENDPOINT")
pytestmark = pytest.mark.skipif(
    not TEST_DATABASE_URL or not TEST_S3_ENDPOINT,
    reason="Requires isolated PostgreSQL and SeaweedFS",
)


def png(size: tuple[int, int] = (24, 24)) -> bytes:
    stream = BytesIO()
    Image.new("RGB", size, "red").save(stream, format="PNG")
    return stream.getvalue()


@asynccontextmanager
async def client() -> AsyncIterator[tuple[httpx.AsyncClient, DatabaseService, MediaStorage]]:
    assert TEST_DATABASE_URL and make_url(TEST_DATABASE_URL).database == "dvizh_media_test"
    settings = Settings(
        _env_file=None,
        database_url=TEST_DATABASE_URL,
        s3_endpoint=TEST_S3_ENDPOINT,
        s3_access_key="media_test",
        s3_secret_key="media-test-password",
        s3_bucket="media-test",
        media_max_mib=1,
        media_max_pixels=100_000,
    )
    database, storage = DatabaseService(TEST_DATABASE_URL), MediaStorage(settings)
    overrides = dict(app.dependency_overrides)
    app.dependency_overrides[get_database_service] = lambda: database
    app.dependency_overrides[get_discovery_viewer] = fake_actor
    app.dependency_overrides[get_optional_account] = fake_account
    app.dependency_overrides[get_media_storage] = lambda: storage
    app.dependency_overrides[get_settings] = lambda: settings
    try:
        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=app), base_url="http://test"
        ) as http:
            yield http, database, storage
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(overrides)
        await database.dispose()


def event_body(owner: str, **changes: object) -> dict:
    return {
        "organizer_id": owner,
        "title": "Test " + uuid4().hex,
        "starts_at": (datetime.now(UTC) + timedelta(days=7)).isoformat(),
        "format": "ONLINE",
        "online_url": "https://example.com/live",
        **changes,
    }


async def event(http: httpx.AsyncClient, owner: str, *, draft: bool = False) -> dict:
    response = await http.post(
        "/api/events/drafts" if draft else "/api/events",
        headers=acting_as(owner),
        json=event_body(owner),
    )
    assert response.status_code == 201, response.text
    return response.json()


async def upload(http: httpx.AsyncClient, owner: str) -> dict:
    response = await http.post(
        f"/api/media?user_id={owner}&filename=photo.png",
        content=png(),
        headers={**acting_as(owner), "Content-Type": "application/octet-stream"},
    )
    assert response.status_code == 201, response.text
    return response.json()


def test_real_upload_avatar_cover_and_draft_media_privacy() -> None:
    async def scenario() -> None:
        async with client() as (http, _, storage):
            owner, stranger = await user(http), await user(http)
            asset = await upload(http, owner)
            assert asset["content_type"] == "image/webp"
            assert "bucket" not in asset and "object_key" not in asset
            content_url = asset["content_url"]
            assert (await http.get(content_url)).status_code == 403
            assert (await http.get(f"{content_url}?viewer_id={owner}")).status_code == 403
            downloaded = await http.get(
                f"{content_url}?viewer_id={owner}", headers=acting_as(owner)
            )
            assert downloaded.status_code == 200
            with Image.open(BytesIO(downloaded.content)) as image:
                assert image.format == "WEBP" and image.size == (24, 24)
            assert (
                storage.client.stat_object("media-test", f"images/{owner}/{asset['id']}.webp").size
                == asset["size_bytes"]
            )
            assert (
                       await http.put(
                           f"/api/users/{stranger}/avatar",
                           headers=acting_as(stranger),
                           json={"media_id": asset["id"]},
                       )
                   ).status_code == 403
            avatar = await http.put(
                f"/api/users/{owner}/avatar",
                headers=acting_as(owner),
                json={"media_id": asset["id"]},
            )
            assert avatar.status_code == 200 and avatar.json()["avatar_url"] == content_url
            assert (await http.get(content_url)).status_code == 200
            assert (
                       await http.put(
                           f"/api/users/{owner}/avatar", headers=acting_as(owner),
                           json={"media_id": None}
                       )
                   ).status_code == 200
            card = await event(http, owner, draft=True)
            cover = await http.put(
                f"/api/events/{card['id']}/cover?actor_id={owner}",
                headers=acting_as(owner),
                json={"media_id": asset["id"]},
            )
            assert cover.status_code == 200 and cover.json()["cover_media_id"] == asset["id"]
            assert (await http.get(content_url)).status_code == 403
            assert (
                       await http.get(f"{content_url}?viewer_id={stranger}",
                                      headers=acting_as(stranger))
                   ).status_code == 403
            assert (
                       await http.post(
                           f"/api/events/{card['id']}/publish",
                           headers=acting_as(owner),
                           json={"actor_id": owner},
                       )
                   ).status_code == 200
            assert (await http.get(content_url)).status_code == 200
            assert (
                       await http.put(
                           f"/api/events/{card['id']}/cover?actor_id={owner}",
                           headers=acting_as(owner),
                           json={"media_id": None},
                       )
                   ).json()["cover_media_id"] is None

    asyncio.run(scenario())


def test_avatar_replacement_and_removal_propagate_to_profiles_friends_and_participants() -> None:
    async def scenario() -> None:
        async with client() as (http, _, _storage):
            owner, participant = await user(http), await user(http)
            owner_image = await upload(http, owner)
            participant_image = await upload(http, participant)
            for user_id, asset in ((owner, owner_image), (participant, participant_image)):
                response = await http.put(
                    f"/api/users/{user_id}/avatar",
                    headers=acting_as(user_id),
                    json={"media_id": asset["id"]},
                )
                assert response.status_code == 200, response.text
            assert (
                       await http.put(
                           f"/api/users/{owner}/friends/{participant}", headers=acting_as(owner)
                       )
                   ).status_code == 200
            assert (
                       await http.patch(
                           f"/api/users/{participant}/friends/{owner}",
                           headers=acting_as(participant),
                           json={"accept": True},
                       )
                   ).status_code == 200
            card = await event(http, owner)
            assert card["organizer"]["avatar_url"] == owner_image["content_url"]
            assert (
                       await http.post(
                           f"/api/events/{card['id']}/participants",
                           headers=acting_as(participant),
                           json={"user_id": participant},
                       )
                   ).status_code == 200
            replacement = await upload(http, participant)
            for asset in (participant_image, replacement, None):
                response = await http.put(
                    f"/api/users/{participant}/avatar",
                    headers=acting_as(participant),
                    json={"media_id": asset["id"] if asset else None},
                )
                assert response.status_code == 200, response.text
                expected_url = asset["content_url"] if asset else None
                assert response.json()["avatar_url"] == expected_url
                profile = (await http.get(f"/api/users/{participant}")).json()
                assert profile["avatar_url"] == expected_url
                friends = (
                    await http.get(f"/api/users/{owner}/friends", headers=acting_as(owner))
                ).json()
                assert friends[0]["avatar_url"] == expected_url
                participants = (await http.get(f"/api/events/{card['id']}/participants")).json()
                assert participants[0]["user"]["avatar_url"] == expected_url
                assert "avatar_media_id" not in participants[0]["user"]
            assert (await http.get(replacement["content_url"])).status_code == 403

    asyncio.run(scenario())


def test_upload_validation_stream_limits_and_storage_compensation() -> None:
    async def scenario() -> None:
        async with client() as (http, database, storage):
            owner = await user(http)
            path = f"/api/media?user_id={owner}"
            assert (
                       await http.post(
                           path,
                           content=b"not an image",
                           headers={**acting_as(owner), "Content-Type": "image/png"},
                       )
                   ).status_code == 415
            assert (
                       await http.post(path, headers=acting_as(owner), content=png((400, 400)))
                   ).status_code == 413
            assert (
                       await http.post(
                           path, content=png(), headers={**acting_as(owner), "Content-Length": "-1"}
                       )
                   ).status_code == 400
            assert (
                       await http.post(
                           path, content=png(),
                           headers={**acting_as(owner), "Content-Length": "1048577"}
                       )
                   ).status_code == 413

            async def too_large() -> AsyncIterator[bytes]:
                yield b"x" * 524288
                yield b"x" * 524289

            assert (
                       await http.post(path, headers=acting_as(owner), content=too_large())
                   ).status_code == 413
            original_put = storage.put

            async def put_then_fail(bucket: str, key: str, data: bytes) -> None:
                await original_put(bucket, key, data)
                raise StorageUnavailableError("Simulated failure after upload")

            storage.put = put_then_fail
            assert (
                       await http.post(path, headers=acting_as(owner), content=png())
                   ).status_code == 503
            assert list(storage.client.list_objects("media-test", prefix=f"images/{owner}/")) == []
            async with database.session() as session:
                assert (
                    await session.scalar(
                        select(func.count())
                        .select_from(MediaAsset)
                        .where(MediaAsset.uploaded_by_user_id == UUID(owner))
                    )
                    == 0
                )

    asyncio.run(scenario())


def test_draft_publish_update_cancel_and_transactional_notifications() -> None:
    async def scenario() -> None:
        async with client() as (http, database, _):
            owner, participant, follower, stranger = [await user(http) for _ in range(4)]
            card = await event(http, owner, draft=True)
            event_id = card["id"]
            assert card["status"] == "DRAFT" and card["published_at"] is None
            assert (await http.get(f"/api/events/{event_id}")).status_code == 403
            assert (
                       await http.get(
                           f"/api/events/{event_id}?viewer_id={owner}", headers=acting_as(owner)
                       )
                   ).status_code == 200
            assert (
                       await http.get(
                           f"/api/events/{event_id}?viewer_id={stranger}",
                           headers=acting_as(stranger)
                       )
                   ).status_code == 403
            assert (
                len((await http.get(f"/api/users/{owner}/drafts", headers=acting_as(owner))).json())
                == 1
            )
            assert event_id not in {
                item["id"] for item in (await http.get("/api/events?limit=100")).json()
            }
            assert (
                       await http.post(
                           f"/api/events/{event_id}/participants",
                           headers=acting_as(participant),
                           json={"user_id": participant},
                       )
                   ).status_code == 409
            assert (
                       await http.post(
                           f"/api/events/{event_id}/publish",
                           headers=acting_as(stranger),
                           json={"actor_id": stranger},
                       )
                   ).status_code == 403
            for _ in range(2):
                assert (
                           await http.post(
                               f"/api/events/{event_id}/publish",
                               headers=acting_as(owner),
                               json={"actor_id": owner},
                           )
                       ).json()["status"] == "PUBLISHED"
            assert (
                       await http.get(f"/api/users/{owner}/drafts", headers=acting_as(owner))
                   ).json() == []
            assert (
                       await http.post(
                           f"/api/events/{event_id}/participants",
                           headers=acting_as(participant),
                           json={"user_id": participant},
                       )
                   ).status_code == 200
            async with database.session() as session:
                session.add_all(
                    [
                        EventFavorite(user_id=UUID(follower), event_id=UUID(event_id)),
                        EventFavorite(user_id=UUID(participant), event_id=UUID(event_id)),
                    ]
                )
            updated = {
                key: card[key]
                for key in (
                    "title",
                    "description",
                    "starts_at",
                    "ends_at",
                    "timezone",
                    "is_all_day",
                    "format",
                    "online_url",
                    "location",
                    "participation_type",
                )
            }
            updated["tag_ids"] = [tag["id"] for tag in card["tags"]]
            updated["title"] = "Changed title"
            assert (
                       await http.put(
                           f"/api/events/{event_id}?actor_id={stranger}",
                           headers=acting_as(stranger),
                           json=updated,
                       )
                   ).status_code == 403
            for _ in range(2):
                response = await http.put(
                    f"/api/events/{event_id}?actor_id={owner}",
                    headers=acting_as(owner),
                    json=updated,
                )
                assert response.status_code == 200, response.text
            notices = (
                await http.get(
                    f"/api/users/{participant}/notifications", headers=acting_as(participant)
                )
            ).json()
            assert len(notices) == 1 and notices[0]["kind"] == "EVENT_UPDATED"
            assert notices[0]["payload"]["changed_fields"] == ["title"]
            assert (
                len(
                    (
                        await http.get(
                            f"/api/users/{follower}/notifications", headers=acting_as(follower)
                        )
                    ).json()
                )
                == 1
            )
            assert (
                       await http.get(f"/api/users/{owner}/notifications", headers=acting_as(owner))
                   ).json() == []
            assert (
                       await http.put(
                           f"/api/users/{stranger}/notifications/{notices[0]['id']}/read",
                           headers=acting_as(stranger),
                       )
                   ).status_code == 403
            for _ in range(2):
                assert (
                           await http.put(
                               f"/api/users/{participant}/notifications/{notices[0]['id']}/read",
                               headers=acting_as(participant),
                           )
                       ).json()["read_at"] is not None
            assert (
                       await http.get(
                           f"/api/users/{participant}/notifications?unread_only=true",
                           headers=acting_as(participant),
                       )
                   ).json() == []
            for _ in range(2):
                response = await http.post(
                    f"/api/events/{event_id}/cancel",
                    headers=acting_as(owner),
                    json={"actor_id": owner},
                )
                assert response.status_code == 200, response.text
            assert (
                       await http.get(f"/api/users/{participant}/calendar",
                                      headers=acting_as(participant))
                   ).json() == []
            assert (
                       await http.post(
                           f"/api/events/{event_id}/participants",
                           headers=acting_as(stranger),
                           json={"user_id": stranger},
                       )
                   ).status_code == 409
            assert (
                len(
                    (
                        await http.get(
                            f"/api/users/{participant}/notifications",
                            headers=acting_as(participant),
                        )
                    ).json()
                )
                == 2
            )
            assert (
                       await http.post(
                           f"/api/events/{event_id}/publish",
                           headers=acting_as(owner),
                           json={"actor_id": owner},
                       )
                   ).status_code == 409

    asyncio.run(scenario())


def test_manager_draft_access_cover_and_cancel_permissions() -> None:
    async def scenario() -> None:
        async with client() as (http, database, _):
            owner, manager, stranger = [await user(http) for _ in range(3)]
            card = await event(http, owner, draft=True)
            async with database.session() as session:
                session.add(
                    EventManager(
                        event_id=UUID(card["id"]),
                        user_id=UUID(manager),
                        role=EventManagerRole.MANAGER,
                    )
                )
            assert (
                       await http.get(
                           f"/api/events/{card['id']}?viewer_id={manager}",
                           headers=acting_as(manager)
                       )
                   ).status_code == 200
            asset = await upload(http, manager)
            assert (
                       await http.put(
                           f"/api/events/{card['id']}/cover?actor_id={manager}",
                           headers=acting_as(manager),
                           json={"media_id": asset["id"]},
                       )
                   ).status_code == 200
            assert (
                       await http.post(
                           f"/api/events/{card['id']}/cancel",
                           headers=acting_as(stranger),
                           json={"actor_id": stranger},
                       )
                   ).status_code == 403
            assert (
                       await http.post(
                           f"/api/events/{card['id']}/cancel",
                           headers=acting_as(manager),
                           json={"actor_id": manager},
                       )
                   ).json()["status"] == "CANCELLED"
            assert (
                       await http.put(
                           f"/api/events/{card['id']}/cover?actor_id={manager}",
                           headers=acting_as(manager),
                           json={"media_id": None},
                       )
                   ).status_code == 409

    asyncio.run(scenario())


def test_friends_and_unlisted_event_and_cover_access() -> None:
    async def scenario() -> None:
        async with client() as (http, database, _):
            owner, friend, stranger = [await user(http) for _ in range(3)]
            asset = await upload(http, owner)
            response = await http.post(
                "/api/events",
                headers=acting_as(owner),
                json=event_body(owner, participation_type="FRIENDS"),
            )
            card = response.json()
            assert (
                       await http.put(
                           f"/api/events/{card['id']}/cover?actor_id={owner}",
                           headers=acting_as(owner),
                           json={"media_id": asset["id"]},
                       )
                   ).status_code == 200
            async with database.session() as session:
                low, high = sorted([UUID(owner), UUID(friend)], key=lambda value: value.int)
                session.add(
                    Friendship(
                        user_low_id=low,
                        user_high_id=high,
                        requested_by_user_id=UUID(owner),
                        status=FriendshipStatus.ACCEPTED,
                    )
                )
            assert (
                       await http.get(
                           f"{asset['content_url']}?viewer_id={friend}", headers=acting_as(friend)
                       )
                   ).status_code == 200
            assert (
                       await http.get(
                           f"{asset['content_url']}?viewer_id={stranger}",
                           headers=acting_as(stranger)
                       )
                   ).status_code == 403
            friends_event = f"/api/events/{card['id']}"
            assert (await http.get(friends_event, headers=acting_as(friend))).status_code == 200
            assert (await http.get(friends_event, headers=acting_as(stranger))).status_code == 403
            unlisted_asset = await upload(http, owner)
            response = await http.post(
                "/api/events",
                headers=acting_as(owner),
                json=event_body(owner, participation_type="PRIVATE"),
            )
            assert response.status_code == 201, response.text
            card = response.json()
            unlisted_event = f"/api/events/{card['id']}"
            assert (await http.get(unlisted_event)).status_code == 200
            assert (
                       await http.put(
                           unlisted_event + f"/cover?actor_id={owner}",
                           headers=acting_as(owner),
                           json={"media_id": unlisted_asset["id"]},
                       )
                   ).status_code == 200
            assert (await http.get(unlisted_asset["content_url"])).status_code == 200

    asyncio.run(scenario())


def test_pending_participant_is_visible_only_to_managers_and_author() -> None:
    async def scenario() -> None:
        async with client() as (http, _, _):
            owner, participant, stranger = [await user(http) for _ in range(3)]
            created = await http.post(
                "/api/events",
                headers=acting_as(owner),
                json=event_body(owner, participation_type="REQUEST"),
            )
            assert created.status_code == 201, created.text
            path = f"/api/events/{created.json()['id']}/participants"
            requested = await http.post(
                path, json={"user_id": participant}, headers=acting_as(participant),
            )
            assert requested.status_code == 200
            assert requested.json()["status"] == "REQUESTED"
            assert (await http.get(path)).json() == []
            assert (await http.get(path, headers=acting_as(stranger))).json() == []
            for viewer in (participant, owner):
                listed = await http.get(path, headers=acting_as(viewer))
                actions = ["APPROVE", "REJECT"] if viewer == owner else []
                assert listed.json() == [{**requested.json(), "available_actions": actions}]

    asyncio.run(scenario())
