from uuid import UUID

from sqlalchemy import and_, exists, or_, select, true
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql.elements import ColumnElement

from ..models import (
    Event,
    EventManager,
    Friendship,
    OrganizationMember,
)
from ..models.enums import (
    PUBLIC_PARTICIPATION_TYPES,
    EventParticipationType,
    EventStatus,
    FriendshipStatus,
    OrganizationRole,
)

LINK_ACCESS_TYPES = (*PUBLIC_PARTICIPATION_TYPES, EventParticipationType.PRIVATE)


def event_audience(
        user_id: UUID | None,
        *,
        include_deleted: bool = False,
) -> ColumnElement[bool]:
    """Visibility predicate for a query whose outer event is Event."""
    published_to_guests = Event.participation_type.in_(LINK_ACCESS_TYPES)
    not_draft = Event.status != EventStatus.DRAFT
    available = true() if include_deleted else Event.deleted_at.is_(None)
    if user_id is None:
        return and_(available, not_draft, published_to_guests)
    friend = exists().where(
        Friendship.status == FriendshipStatus.ACCEPTED,
        or_(
            and_(Friendship.user_low_id == user_id,
                 Friendship.user_high_id == Event.organizer_user_id),
            and_(Friendship.user_high_id == user_id,
                 Friendship.user_low_id == Event.organizer_user_id),
        ),
    ).correlate(Event)
    return and_(
        available,
        or_(
            event_management(user_id),
            and_(not_draft, or_(
                published_to_guests,
                and_(Event.participation_type == EventParticipationType.FRIENDS, friend),
            )),
        ),
    )


async def can_view_event_details(
        session: AsyncSession,
        event: Event,
        user_id: UUID | None,
) -> bool:
    if event.deleted_at is not None:
        return False
    if event.status != EventStatus.DRAFT and event.participation_type in LINK_ACCESS_TYPES:
        return True
    if user_id is None:
        return False
    if event.organizer_user_id == user_id:
        return True
    return bool(await session.scalar(select(exists().where(
        Event.id == event.id, event_audience(user_id),
    ))))


def event_management(user_id: UUID) -> ColumnElement[bool]:
    return or_(
        Event.organizer_user_id == user_id,
        exists().where(
            EventManager.event_id == Event.id, EventManager.user_id == user_id,
        ).correlate(Event),
        exists().where(
            OrganizationMember.organization_id == Event.organizer_organization_id,
            OrganizationMember.user_id == user_id,
            OrganizationMember.role.in_(
                [OrganizationRole.OWNER, OrganizationRole.ADMIN, OrganizationRole.EDITOR]
            ),
        ).correlate(Event),
    )


async def can_manage_event(session: AsyncSession, event: Event, user_id: UUID) -> bool:
    if event.organizer_user_id == user_id:
        return True
    return bool(await session.scalar(select(exists().where(
        Event.id == event.id, event_management(user_id),
    ))))
