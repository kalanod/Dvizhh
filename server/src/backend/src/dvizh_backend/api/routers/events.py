import uuid
from datetime import date
from typing import Annotated

from fastapi import APIRouter, Depends, Query, Response, status

from dvizh_backend.api.dependencies import (
    EventServiceDep,
    FlutterClientDep,
    OptionalActorDep,
    RequiredActorDep,
    check_actor,
    get_discovery_viewer,
)
from dvizh_backend.api.schemas.event import (
    CreateEventDTO,
    EventDetailDTO,
    EventDTO,
    EventSort,
    JoinEventDTO,
    ParticipantDTO,
    ParticipationTypeDTO,
    ReviewParticipationDTO,
    UpdateEventDTO,
)
from dvizh_backend.api.security import check_viewer_filters
from dvizh_backend.database.models.enums import EventParticipationType
from dvizh_backend.services.participation_types import PARTICIPATION_TYPES

router = APIRouter(prefix="/api/events")


@router.get(
    "",
    tags=["events"],
    openapi_extra={"security": [{}]},
    summary="Лента событий.",
    description=(
            "Возвращает открытые события, события по заявке и собственные события пользователя. "
            "В вебе также доступны частные события, в которых пользователь участвует. "
            "Сортировка по умолчанию — «По новизне». "
            "Все фильтры необязательны и комбинируются "
            "между собой и с сортировкой. Если указан friends_of, среди подходящих под фильтры "
            "событий первыми идут те, на которые идёт больше друзей пользователя; внутри этих "
            "групп действует выбранная сортировка."
    ),
)
async def list_events(
        events: EventServiceDep,
        response: Response,
        current_viewer: Annotated[uuid.UUID | None, Depends(get_discovery_viewer)],
        q: Annotated[
            str | None, Query(description="Полнотекстовый поиск по названию и описанию.")
        ] = None,
        tag_id: Annotated[uuid.UUID | None, Query(description="Тематика события.")] = None,
        date_from: Annotated[
            date | None,
            Query(
                alias="from",
                description="Начало периода: события, которые заканчиваются не раньше этой даты.",
            ),
        ] = None,
        date_to: Annotated[
            date | None,
            Query(
                alias="to",
                description="Конец периода: события, которые начинаются не позже этой даты.",
            ),
        ] = None,
        free_only: Annotated[bool, Query(description="Только бесплатные события.")] = False,
        available_only: Annotated[
            bool, Query(description="Только события со свободными местами.")
        ] = False,
        friends_of: Annotated[
            uuid.UUID | None,
            Query(
                description=(
                        "Идентификатор пользователя: сначала показывать события, "
                        "на которые идут его друзья."
                )
            ),
        ] = None,
        sort: Annotated[
            EventSort,
            Query(
                description=(
                        "relevance — рекомендации по действиям viewer_id, novelty — новые, "
                        "title — по названию, start — по дате начала, "
                        "distance — ближе к latitude/longitude "
                        "(без них — к точке из профиля viewer_id)."
                )
            ),
        ] = "novelty",
        latitude: Annotated[
            float | None, Query(ge=-90, le=90, description="Широта точки для sort=distance.")
        ] = None,
        longitude: Annotated[
            float | None, Query(ge=-180, le=180, description="Долгота точки для sort=distance.")
        ] = None,
        offset: Annotated[
            int, Query(ge=0, description="Сколько событий пропустить (для пагинации).")
        ] = 0,
        limit: Annotated[int, Query(ge=1, le=100, description="Сколько событий вернуть.")] = 20,
        viewer_id: Annotated[
            uuid.UUID | None,
            Query(description="Пользователь для персональных состояний и исключения «Не интересно»."),
        ] = None,
) -> list[EventDTO]:
    check_viewer_filters(current_viewer, viewer_id, friends_of)
    response.headers["Cache-Control"] = "private, no-store"
    return await events.list_public(
        text_query=q,
        tag_id=tag_id,
        date_from=date_from,
        date_to=date_to,
        free_only=free_only,
        available_only=available_only,
        friends_of=friends_of,
        sort=sort,
        latitude=latitude,
        longitude=longitude,
        offset=offset,
        limit=limit,
        viewer_id=current_viewer,
    )


@router.post(
    "",
    tags=["events"],
    status_code=status.HTTP_201_CREATED,
    summary="Создать событие.",
    description=(
            "Событие сразу публикуется. Обязательны название, начало и организатор; для формата "
            "OFFLINE нужно место, для ONLINE — ссылка на трансляцию. Цена не указана или 0 — "
            "событие бесплатное; capacity не указан — без лимита участников."
    ),
)
async def create_event(
        body: CreateEventDTO, events: EventServiceDep, actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, body.organizer_id)
    return await events.create_event(body)


@router.get(
    "/participation-types",
    tags=["events"],
    openapi_extra={"security": [{}]},
    summary="Получить типы участия, доступные в текущем клиенте.",
)
async def list_participation_types(
        response: Response, flutter_client: FlutterClientDep,
) -> list[ParticipationTypeDTO]:
    response.headers["Vary"] = "X-Dvizh-Client"
    return [
        ParticipationTypeDTO(id=kind, name=name, description=description)
        for kind, (name, description) in PARTICIPATION_TYPES.items()
        if not flutter_client or kind != EventParticipationType.PRIVATE
    ]


@router.get(
    "/{event_id}",
    tags=["events"],
    openapi_extra={"security": [{}]},
    summary="Получить событие по идентификатору.",
    description="Доступ к карточке зависит от типа участия и сессии зрителя.",
)
async def get_event(
        event_id: uuid.UUID,
        events: EventServiceDep,
        actor: OptionalActorDep,
        response: Response,
        viewer_id: uuid.UUID | None = None,
) -> EventDetailDTO:
    check_viewer_filters(actor, viewer_id, None)
    response.headers["Cache-Control"] = "private, no-store"
    return await events.get_event(event_id, viewer_id=actor)


@router.put(
    "/{event_id}",
    tags=["events"],
    summary="Изменить параметры события.",
    description="Заменяет все поля события переданными значениями. Организатор не меняется.",
)
async def update_event(
        event_id: uuid.UUID,
        body: UpdateEventDTO,
        events: EventServiceDep,
        actor: RequiredActorDep,
        actor_id: uuid.UUID,
) -> EventDTO:
    check_actor(actor, actor_id)
    return await events.update_event(event_id, body, actor)


@router.delete(
    "/{event_id}",
    tags=["events"],
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Удалить событие.",
    description="Событие помечается удалённым и пропадает из ленты, календарей и поиска.",
)
async def delete_event(
        event_id: uuid.UUID, events: EventServiceDep, actor: RequiredActorDep, actor_id: uuid.UUID,
) -> None:
    check_actor(actor, actor_id)
    await events.delete_event(event_id, actor)


@router.get(
    "/{event_id}/participants",
    tags=["participation"],
    openapi_extra={"security": [{}]},
    summary="Список участников события.",
    description="Заявки (REQUESTED) доступны менеджерам и самим заявителям.",
)
async def list_participants(
        event_id: uuid.UUID, events: EventServiceDep, actor: OptionalActorDep, response: Response,
        viewer_id: uuid.UUID | None = None,
) -> list[ParticipantDTO]:
    check_viewer_filters(actor, viewer_id, None)
    response.headers["Cache-Control"] = "private, no-store"
    return await events.list_participants(event_id, actor)


@router.post(
    "/{event_id}/participants",
    tags=["participation"],
    summary="«Иду»: присоединиться к событию.",
    description=(
            "Для REQUEST создаётся заявка, которую рассматривает организатор. "
            "Для остальных доступных типов запись происходит сразу при наличии мест. "
            "Повтор запроса сохраняет участие; "
            "после отклонения заявки повторная запись недоступна."
    ),
)
async def join_event(
        event_id: uuid.UUID, body: JoinEventDTO, events: EventServiceDep, actor: RequiredActorDep,
) -> ParticipantDTO:
    check_actor(actor, body.user_id)
    return await events.join(event_id, actor)


@router.patch(
    "/{event_id}/participants/{user_id}",
    tags=["participation"],
    summary="Принять или отклонить заявку на участие.",
    description=(
            "Действие организатора или менеджера события. Рассмотреть можно только заявку "
            "в статусе REQUESTED; принять нельзя, если мест уже нет."
    ),
)
async def review_participation(
        event_id: uuid.UUID,
        user_id: uuid.UUID,
        body: ReviewParticipationDTO,
        events: EventServiceDep,
        actor: RequiredActorDep,
) -> ParticipantDTO:
    check_actor(actor, body.actor_id)
    return await events.review_participation(
        event_id, user_id, actor, accept=body.accept, reason=body.reason
    )


@router.delete(
    "/{event_id}/participants/{user_id}",
    tags=["participation"],
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Отменить участие или отозвать заявку.",
)
async def leave_event(
        event_id: uuid.UUID, user_id: uuid.UUID, events: EventServiceDep, actor: RequiredActorDep,
) -> None:
    check_actor(actor, user_id)
    await events.leave(event_id, actor)
