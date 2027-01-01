from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query, Response

from dvizh_backend.api.dependencies import (
    AccountContextDep,
    EventServiceDep,
    RequiredAccountDep,
    RequiredActorDep,
    UserServiceDep,
    check_actor,
)
from dvizh_backend.api.schemas.account import ChangePasswordCommand
from dvizh_backend.api.schemas.event import EventDTO, PersonalEventSort
from dvizh_backend.api.schemas.invitation import (
    CreateInvitationDTO,
    InvitationCardDTO,
    InvitationDTO,
    InvitationResponse,
)
from dvizh_backend.api.schemas.user import (
    FriendshipRequestDTO,
    ProfileDTO,
    ProfilePatch,
    UpdateProfileDTO,
)

router = APIRouter(prefix="/api")
Offset = Annotated[int, Query(ge=0)]
Limit = Annotated[int, Query(ge=1, le=100)]


@router.post("/personal/password", status_code=204, tags=["account"], summary="Сменить пароль.")
async def change_password(
        body: ChangePasswordCommand, context: AccountContextDep, users: UserServiceDep
) -> Response:
    await users.change_password(body, context)
    return Response(status_code=204)


@router.patch("/users/{user_id}", tags=["profiles"], summary="Изменить свой профиль.")
async def update_profile(
        user_id: UUID, body: ProfilePatch, users: UserServiceDep, account: RequiredAccountDep,
) -> ProfileDTO:
    check_actor(account.id, user_id)
    if body.username is not None:
        if account.username is None:
            raise HTTPException(503, "Authenticated account username unavailable")
        if body.username != account.username:
            raise HTTPException(403, "Username does not match the authenticated account")
    return await users.update_profile(
        account.id, UpdateProfileDTO(**body.model_dump(exclude_unset=True))
    )


@router.get("/users/{user_id}/events", tags=["personal"], summary="Мои события и заявки.")
async def list_my_events(
        user_id: UUID,
        events: EventServiceDep,
        actor: RequiredActorDep,
        kind: Literal["organized", "participating", "requested"] = "organized",
        offset: Offset = 0,
        limit: Limit = 20,
        sort: PersonalEventSort | None = None,
) -> list[EventDTO]:
    check_actor(actor, user_id)
    return await events.list_personal(actor, kind=kind, offset=offset, limit=limit, sort=sort)


@router.get("/users/{user_id}/favorites", tags=["personal"], summary="Избранные события.")
async def list_favorites(
        user_id: UUID,
        events: EventServiceDep,
        actor: RequiredActorDep,
        offset: Offset = 0,
        limit: Limit = 20,
        sort: PersonalEventSort | None = None,
) -> list[EventDTO]:
    check_actor(actor, user_id)
    return await events.list_personal(
        actor, kind="favorites", offset=offset, limit=limit, sort=sort,
    )


@router.put(
    "/users/{user_id}/favorites/{event_id}", tags=["personal"],
    summary="Сохранить событие в избранное.",
)
async def add_favorite(
        user_id: UUID, event_id: UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, user_id)
    return await events.set_favorite(event_id, actor, enabled=True)


@router.delete(
    "/users/{user_id}/favorites/{event_id}", tags=["personal"],
    summary="Удалить событие из избранного.",
)
async def remove_favorite(
        user_id: UUID, event_id: UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, user_id)
    return await events.set_favorite(event_id, actor, enabled=False)


@router.get(
    "/users/{user_id}/dismissed", tags=["personal"], summary="События «Не интересно».",
)
async def list_dismissed(
        user_id: UUID,
        events: EventServiceDep,
        actor: RequiredActorDep,
        offset: Offset = 0,
        limit: Limit = 20,
) -> list[EventDTO]:
    check_actor(actor, user_id)
    return await events.list_personal(actor, kind="dismissed", offset=offset, limit=limit)


@router.put(
    "/users/{user_id}/dismissed/{event_id}", tags=["personal"], summary="Отметить «Не интересно».",
)
async def dismiss_event(
        user_id: UUID, event_id: UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, user_id)
    return await events.set_dismissed(event_id, actor, enabled=True)


@router.delete(
    "/users/{user_id}/dismissed/{event_id}", tags=["personal"], summary="Отменить «Не интересно».",
)
async def restore_event(
        user_id: UUID, event_id: UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, user_id)
    return await events.set_dismissed(event_id, actor, enabled=False)


@router.get(
    "/users/{user_id}/friends/requests", tags=["friends"], summary="Входящие и исходящие заявки.",
)
async def list_friend_requests(
        user_id: UUID,
        users: UserServiceDep,
        actor: RequiredActorDep,
        direction: Literal["incoming", "outgoing"] = "incoming",
        offset: Offset = 0,
        limit: Limit = 20,
) -> list[FriendshipRequestDTO]:
    check_actor(actor, user_id)
    return await users.list_friendship_requests(
        actor, incoming=direction == "incoming", offset=offset, limit=limit
    )


@router.post(
    "/events/{event_id}/invitations", tags=["invitations"], summary="Пригласить на событие.",
)
async def invite_to_event(
        event_id: UUID, body: CreateInvitationDTO, events: EventServiceDep, actor: RequiredActorDep,
) -> InvitationDTO:
    check_actor(actor, body.actor_id)
    return await events.invite(event_id, body.model_copy(update={"actor_id": actor}))


@router.get(
    "/users/{user_id}/invitations", tags=["invitations"], summary="Входящие приглашения.",
)
async def list_invitations(
        user_id: UUID,
        events: EventServiceDep,
        actor: RequiredActorDep,
        offset: Offset = 0,
        limit: Limit = 20,
) -> list[InvitationCardDTO]:
    check_actor(actor, user_id)
    return await events.list_invitations(actor, offset=offset, limit=limit)


@router.patch(
    "/invitations/{invitation_id}", tags=["invitations"], summary="Ответить на приглашение.",
)
async def respond_to_invitation(
        invitation_id: UUID,
        body: InvitationResponse,
        events: EventServiceDep,
        actor: RequiredActorDep,
) -> InvitationDTO:
    check_actor(actor, body.user_id)
    return await events.respond_to_invitation(invitation_id, actor, accept=body.accept)


@router.delete(
    "/invitations/{invitation_id}", tags=["invitations"], summary="Отозвать приглашение.",
)
async def revoke_invitation(
        invitation_id: UUID, actor_id: UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> InvitationDTO:
    check_actor(actor, actor_id)
    return await events.revoke_invitation(invitation_id, actor)


@router.get(
    "/events/{event_id}/invitations", tags=["invitations"], summary="Отправленные приглашения.",
)
async def list_event_invitations(
        event_id: UUID, actor_id: UUID, events: EventServiceDep, actor: RequiredActorDep,
        offset: Offset = 0, limit: Limit = 20,
) -> list[InvitationDTO]:
    check_actor(actor, actor_id)
    return await events.list_event_invitations(event_id, actor, offset=offset, limit=limit)
