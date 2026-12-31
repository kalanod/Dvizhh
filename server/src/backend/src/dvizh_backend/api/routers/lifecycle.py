from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query

from dvizh_backend.api.dependencies import (
    EventServiceDep,
    NotificationServiceDep,
    RequiredActorDep,
    check_actor,
)
from dvizh_backend.api.schemas.event import CreateEventDTO, EventDTO, PersonalEventSort
from dvizh_backend.api.schemas.lifecycle import ActorDTO, NotificationDTO

router = APIRouter(prefix="/api")


@router.post(
    "/events/drafts", tags=["lifecycle"], status_code=201, summary="Создать заполненный черновик."
)
async def create_draft(
        body: CreateEventDTO, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, body.organizer_id)
    return await events.create_event(body, draft=True)


@router.get("/users/{user_id}/drafts", tags=["lifecycle"], summary="Черновики пользователя.")
async def list_drafts(
        user_id: UUID,
        events: EventServiceDep,
        actor: RequiredActorDep,
        offset: Annotated[int, Query(ge=0)] = 0,
        limit: Annotated[int, Query(ge=1, le=100)] = 20,
        sort: PersonalEventSort | None = None,
) -> list[EventDTO]:
    check_actor(actor, user_id)
    return await events.list_drafts(actor, offset=offset, limit=limit, sort=sort)


@router.post("/events/{event_id}/publish", tags=["lifecycle"], summary="Опубликовать черновик.")
async def publish_event(
        event_id: UUID, body: ActorDTO, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, body.actor_id)
    return await events.publish(event_id, actor)


@router.post("/events/{event_id}/cancel", tags=["lifecycle"], summary="Отменить событие.")
async def cancel_event(
        event_id: UUID, body: ActorDTO, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, body.actor_id)
    return await events.cancel_event(event_id, actor)


@router.get(
    "/users/{user_id}/notifications",
    tags=["notifications"],
    summary="Уведомления об изменениях событий.",
)
async def list_notifications(
        user_id: UUID,
        notifications: NotificationServiceDep,
        actor: RequiredActorDep,
        unread_only: bool = False,
        offset: Annotated[int, Query(ge=0)] = 0,
        limit: Annotated[int, Query(ge=1, le=100)] = 20,
) -> list[NotificationDTO]:
    check_actor(actor, user_id)
    return [
        NotificationDTO.model_validate(item)
        for item in await notifications.list_for_user(
            actor, unread_only=unread_only, offset=offset, limit=limit
        )
    ]


@router.put(
    "/users/{user_id}/notifications/{notification_id}/read",
    tags=["notifications"],
    summary="Отметить прочитанным.",
)
async def mark_read(
        user_id: UUID,
        notification_id: UUID,
        notifications: NotificationServiceDep,
        actor: RequiredActorDep,
) -> NotificationDTO:
    check_actor(actor, user_id)
    return NotificationDTO.model_validate(await notifications.mark_read(notification_id, actor))
