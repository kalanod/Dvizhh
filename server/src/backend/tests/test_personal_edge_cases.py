import asyncio
from datetime import UTC, datetime, timedelta
from uuid import uuid4

from api_identities import acting_as
from test_personal_scenarios import client, event, invite, pytestmark, user  # noqa: F401


def test_parallel_profile_creation_can_recover_existing_profile() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            user_id = uuid4()
            username = "parallel_" + uuid4().hex
            headers = acting_as(user_id, username=username)
            body = {"username": username, "display_name": "Test user"}
            responses = await asyncio.gather(
                http.post("/api/users", json=body, headers=headers),
                http.post("/api/users", json=body, headers=headers),
            )
            assert sorted(response.status_code for response in responses) == [201, 409]
            profile = await http.get(f"/api/users/{user_id}")
            assert profile.json()["id"] == str(user_id)
            assert profile.json()["username"] == username

    asyncio.run(scenario())


def test_profile_rename_race_returns_conflict_instead_of_server_error() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            first, second = await user(http), await user(http)
            username = "same_" + uuid4().hex
            responses = await asyncio.gather(
                *[
                    http.patch(
                        f"/api/users/{user_id}", json={"username": username},
                        headers=acting_as(user_id, username=username),
                    )
                    for user_id in (first, second)
                ]
            )
            assert sorted(response.status_code for response in responses) == [200, 409]

    asyncio.run(scenario())


def test_deleted_events_disappear_from_personal_lists_and_invitations() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            owner, recipient = await user(http), await user(http)
            owner_auth, recipient_auth = acting_as(owner), acting_as(recipient)
            card = await event(http, owner)
            event_id = card["id"]
            recipient_path = f"/api/users/{recipient}"
            assert (
                       await http.put(f"{recipient_path}/favorites/{event_id}",
                                      headers=recipient_auth)
                   ).status_code == 200
            assert (
                       await http.put(f"{recipient_path}/dismissed/{event_id}",
                                      headers=recipient_auth)
                   ).status_code == 200
            invitation_id = await invite(http, event_id, owner, recipient)
            missing_actor = await http.delete(f"/api/events/{event_id}", headers=owner_auth)
            assert missing_actor.status_code == 422
            assert (
                       await http.delete(
                           f"/api/events/{event_id}?actor_id={recipient}", headers=recipient_auth,
                       )
                   ).status_code == 403
            assert (
                       await http.delete(f"/api/events/{event_id}?actor_id={owner}",
                                         headers=owner_auth)
                   ).status_code == 204
            for user_id, collection in (
                    (owner, "events"),
                    (recipient, "favorites"),
                    (recipient, "dismissed"),
                    (recipient, "invitations"),
            ):
                result = await http.get(
                    f"/api/users/{user_id}/{collection}", headers=acting_as(user_id),
                )
                assert result.json() == []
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


def test_already_going_invitee_does_not_consume_another_place() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            owner, recipient = await user(http), await user(http)
            recipient_auth = acting_as(recipient)
            card = await event(http, owner, capacity=1)
            invitation_id = await invite(http, card["id"], owner, recipient)
            assert (
                       await http.post(
                           f"/api/events/{card['id']}/participants",
                           headers=recipient_auth,
                           json={
                               "user_id": recipient,
                           },
                       )
                   ).status_code == 200
            inbox = await http.get(f"/api/users/{recipient}/invitations", headers=recipient_auth)
            assert inbox.json() == []
            response = await http.patch(
                f"/api/invitations/{invitation_id}",
                headers=recipient_auth,
                json={
                    "user_id": recipient,
                    "accept": True,
                },
            )
            assert response.status_code == 200, response.text
            assert (await http.get(f"/api/events/{card['id']}")).json()["participants_count"] == 1

            url = f"/api/events/{card['id']}"
            duplicate = await http.post(f"{url}/invitations", headers=acting_as(owner), json={
                "actor_id": owner, "invitee_id": recipient,
            })
            assert duplicate.status_code == 409
            leave = await http.delete(f"{url}/participants/{recipient}", headers=recipient_auth)
            assert leave.status_code == 204
            replacement = await invite(http, card["id"], owner, recipient)
            assert replacement != invitation_id
            stale = await http.patch(
                f"/api/invitations/{invitation_id}", headers=recipient_auth,
                json={"user_id": recipient, "accept": True},
            )
            assert stale.status_code == 404
            card = (await http.get(url, headers=recipient_auth)).json()
            assert card["participants_count"] == 0
            assert card["personal_state"]["invitation_id"] == replacement

    asyncio.run(scenario())


def test_invitation_validation_and_request_review_race() -> None:
    async def scenario() -> None:
        async with client() as (http, _):
            owner, recipient = await user(http), await user(http)
            owner_auth, recipient_auth = acting_as(owner), acting_as(recipient)
            card = await event(http, owner, participation_type="REQUEST")
            path = f"/api/events/{card['id']}/invitations"
            for body in (
                    {"actor_id": owner, "invitee_id": owner},
                    {
                        "actor_id": owner,
                        "invitee_id": recipient,
                        "expires_at": (datetime.now(UTC) - timedelta(hours=1)).isoformat(),
                    },
            ):
                assert (await http.post(path, json=body, headers=owner_auth)).status_code == 422
            participation = f"/api/events/{card['id']}/participants"
            participant_data = {"user_id": recipient}
            requested = await http.post(
                participation, json=participant_data, headers=recipient_auth,
            )
            assert requested.status_code == 200
            responses = await asyncio.wait_for(
                asyncio.gather(
                    http.post(participation, json=participant_data, headers=recipient_auth),
                    http.patch(
                        f"{participation}/{recipient}", json={"actor_id": owner, "accept": True},
                        headers=owner_auth,
                    ),
                ),
                timeout=10,
            )
            assert all(response.status_code == 200 for response in responses)
            accepted = await http.get(
                f"/api/events/{card['id']}?viewer_id={recipient}", headers=recipient_auth,
            )
            assert accepted.json()["personal_state"]["participation_status"] == "GOING"

    asyncio.run(scenario())
