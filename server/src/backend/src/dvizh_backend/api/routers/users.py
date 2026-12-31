import uuid

from fastapi import APIRouter, HTTPException, status

from dvizh_backend.api.dependencies import (
    EventServiceDep,
    RequiredAccountDep,
    RequiredActorDep,
    UserServiceDep,
    check_actor,
)
from dvizh_backend.api.schemas.event import EventDTO
from dvizh_backend.api.schemas.user import CreateProfileDTO, ProfileDTO, UserCreate

router = APIRouter(prefix="/api/users")


@router.post(
    "",
    status_code=status.HTTP_201_CREATED,
    tags=["profiles"],
    summary="Создать пользователя.",
    description="Username должен быть уникальным, иначе вернётся 409.",
)
async def create_user(
        body: UserCreate, users: UserServiceDep, account: RequiredAccountDep,
) -> ProfileDTO:
    check_actor(account.id, body.id)
    if account.username is None:
        raise HTTPException(503, "Authenticated account username unavailable")
    if body.username != account.username:
        raise HTTPException(403, "Username does not match the authenticated account")
    profile = CreateProfileDTO(id=account.id, **body.model_dump(exclude={"id"}))
    return await users.create_profile(profile)


@router.get("/{user_id}", tags=["profiles"], summary="Получить профиль пользователя.")
async def get_user(user_id: uuid.UUID, users: UserServiceDep) -> ProfileDTO:
    return await users.get_profile(user_id)


@router.get(
    "/{user_id}/calendar",
    tags=["calendar"],
    summary="Календарь пользователя.",
    description="События, на которые пользователь идёт (статус GOING), по возрастанию начала.",
)
async def get_calendar(
        user_id: uuid.UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> list[EventDTO]:
    check_actor(actor, user_id)
    return await events.list_calendar(actor)
