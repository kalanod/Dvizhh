import asyncio
import pytest
from minio.error import S3Error
from sqlalchemy import select
from uuid import UUID

from api_identities import acting_as
from dvizh_backend.database.models import EventOccurrence, EventParticipation
from dvizh_backend.database.models.enums import OccurrenceStatus, ParticipationStatus
from test_media_lifecycle import client, event, png, pytestmark, user  # noqa: F401


def test_gallery_access_ownership_and_storage() -> None:
    async def scenario() -> None:
        async with client() as (http, _, storage):
            owner, member, other = [await user(http) for _ in range(3)]
            host, author, guest = map(acting_as, (owner, member, other))
            card = await event(http, owner)
            path = f"/api/events/{card['id']}"
            gallery = path + "/gallery"
            assert (await http.get(gallery)).status_code == 401
            assert (await http.get(gallery, headers=guest)).status_code == 403
            assert (await http.post(gallery, headers=guest, content=png())).status_code == 403
            assert (await http.get(gallery, headers=host)).json()["items"] == []
            for uid in (member, other):
                result = await http.post(
                    path + "/participants", headers=acting_as(uid), json={"user_id": uid}
                )
                assert result.status_code == 200, result.text
            invalid = await http.post(gallery, headers=author, content=b"not an image")
            assert invalid.status_code == 415
            response = await http.post(gallery, headers=author, content=png())
            assert response.status_code == 201, response.text
            photo = response.json()
            url = photo["content_url"]
            assert photo["uploaded_by_user_id"] == member and photo["can_delete"]
            assert "original_filename" not in photo
            assert (await http.get(url + "?viewer_id=" + member)).status_code == 403
            assert (await http.get(url, headers=guest)).status_code == 200
            selected = {"media_id": photo["id"]}
            avatar = await http.put(f"/api/users/{member}/avatar", headers=author, json=selected)
            assert avatar.status_code == 409
            another = await event(http, member)
            other_path = f"/api/events/{another['id']}"
            cover = await http.put(
                other_path + "/cover?actor_id=" + member, headers=author, json=selected
            )
            assert cover.status_code == 409
            assert (
                       await http.delete(other_path + "/gallery/" + photo["id"], headers=author)
                   ).status_code == 404
            second = (await http.post(gallery, headers=host, content=png())).json()
            page = await http.get(gallery + "?limit=1", headers=guest)
            assert "no-store" in page.headers["cache-control"]
            assert page.json()["has_more"] and page.json()["items"][0]["id"] == second["id"]
            last = (await http.get(gallery + "?limit=1&offset=1", headers=guest)).json()
            assert not last["has_more"] and not last["items"][0]["can_delete"]
            beyond = (await http.get(gallery + "?offset=2", headers=guest)).json()
            assert page.json()["total"] == last["total"] == beyond["total"] == 2
            assert not beyond["items"] and not beyond["has_more"]
            target = gallery + "/" + photo["id"]
            assert (await http.delete(target, headers=guest)).status_code == 403
            assert (
                       await http.delete(path + "/participants/" + member, headers=author)
                   ).status_code == 204
            assert (await http.get(gallery, headers=author)).status_code == 403
            assert (await http.get(url, headers=author)).status_code == 403
            deleted = await asyncio.gather(
                http.delete(target, headers=author), http.delete(target, headers=author)
            )
            assert sorted(r.status_code for r in deleted) == [204, 404]
            assert (await http.get(gallery, headers=host)).json()["total"] == 1
            assert (await http.get(url, headers=host)).status_code == 404
            with pytest.raises(S3Error) as missing:
                storage.client.stat_object("media-test", f"images/{member}/{photo['id']}.webp")
            assert missing.value.code in {"NoSuchKey", "NoSuchObject"}

    asyncio.run(scenario())


def test_leaving_during_upload_rolls_back_the_private_object(
        monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def scenario() -> None:
        async with client() as (http, _, storage):
            owner, member = await user(http), await user(http)
            card = await event(http, owner)
            path = f"/api/events/{card['id']}"
            author = acting_as(member)
            joined = await http.post(
                path + "/participants", headers=author, json={"user_id": member}
            )
            assert joined.status_code == 200
            put = storage.put
            keys: list[str] = []

            async def put_then_leave(bucket: str, key: str, data: bytes) -> None:
                await put(bucket, key, data)
                keys.append(key)
                left = await http.delete(path + "/participants/" + member, headers=author)
                assert left.status_code == 204

            monkeypatch.setattr(storage, "put", put_then_leave)
            gallery = path + "/gallery"
            response = await asyncio.wait_for(
                http.post(gallery, headers=author, content=png()), timeout=20
            )
            assert response.status_code == 403
            assert (await http.get(gallery, headers=acting_as(owner))).json()["items"] == []
            with pytest.raises(S3Error) as missing:
                storage.client.stat_object("media-test", keys[0])
            assert missing.value.code in {"NoSuchKey", "NoSuchObject"}

    asyncio.run(scenario())


def test_gallery_after_completion_and_organizer_moderation() -> None:
    async def scenario() -> None:
        async with client() as (http, database, _):
            owner, member = await user(http), await user(http)
            host, author = acting_as(owner), acting_as(member)
            card = await event(http, owner)
            path = f"/api/events/{card['id']}"
            gallery = path + "/gallery"
            joined = await http.post(
                path + "/participants", headers=author, json={"user_id": member}
            )
            assert joined.status_code == 200
            async with database.session() as session:
                occurrence = await session.scalar(
                    select(EventOccurrence).where(EventOccurrence.event_id == UUID(card["id"]))
                )
                participation = await session.scalar(
                    select(EventParticipation).where(
                        EventParticipation.occurrence_id == occurrence.id,
                        EventParticipation.user_id == UUID(member),
                    )
                )
                participation.status = ParticipationStatus.ATTENDED
                occurrence.status = OccurrenceStatus.COMPLETED
            response = await http.post(gallery, headers=author, content=png())
            assert response.status_code == 201, response.text
            photo = (await http.get(gallery, headers=host)).json()["items"][0]
            assert photo["can_delete"]
            result = await http.delete(gallery + "/" + photo["id"], headers=host)
            assert result.status_code == 204
            assert (await http.get(gallery, headers=author)).json()["items"] == []

    asyncio.run(scenario())
