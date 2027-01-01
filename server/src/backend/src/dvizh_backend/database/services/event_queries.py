import re
from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from datetime import date, datetime
from typing import Literal
from uuid import UUID

from sqlalchemy import Date, Select, and_, case, cast, delete, exists, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql import ColumnElement

from dvizh_backend.api.schemas.event import EventPersonalStateDTO, EventSort, PersonalEventSort
from dvizh_backend.api.schemas.tag import CategoryDTO, EventTagDTO
from dvizh_backend.domain.transitions import OCCUPIED, member_actions, member_state

from ..models import (
    Event,
    EventDismissal,
    EventFavorite,
    EventInvitation,
    EventManager,
    EventMedia,
    EventOccurrence,
    EventParticipation,
    EventTag,
    Friendship,
    Location,
    MediaAsset,
    Profile,
    Tag,
    TagCategory,
)
from ..models.enums import (
    PUBLIC_PARTICIPATION_TYPES,
    EventMediaRole,
    EventParticipationType,
    EventPriceType,
    EventStatus,
    FriendshipStatus,
    InvitationStatus,
    MediaStatus,
    OccurrenceStatus,
    ParticipationStatus,
    ProfileStatus,
)
from .access import event_audience
from .event_read_scope import private_events_hidden
from .event_sorting import SORTINGS, SortContext
from .exceptions import InvalidTagSelectionError
from .tags import TagRepository

# Количество участников проведения со статусом «иду».
going_count = (
    select(func.count(EventParticipation.id))
    .where(
        EventParticipation.occurrence_id == EventOccurrence.id,
        EventParticipation.status.in_(OCCUPIED),
    )
    .correlate(EventOccurrence)
    .scalar_subquery()
)


def going_in_occurrence(user_id: UUID) -> ColumnElement[bool]:
    return exists().where(
        EventParticipation.occurrence_id == EventOccurrence.id,
        EventParticipation.user_id == user_id,
        EventParticipation.status.in_(OCCUPIED),
    ).correlate(EventOccurrence)


@dataclass(frozen=True)
class EventRow:
    event: Event
    occurrence: EventOccurrence
    participants_count: int


class EventQueryService:
    """Read models for the event API: feed, calendar, participants and event details."""

    def __init__(self, session: AsyncSession) -> None:
        self.session = session

    async def get_primary(self, event_id: UUID) -> EventRow | None:
        """Event with its earliest occurrence; the API addresses participation through it."""
        statement = (
            self._select_rows()
            .where(Event.id == event_id)
            .order_by(EventOccurrence.starts_at)
            .limit(1)
        )
        rows = await self._fetch(statement)
        return rows[0] if rows else None

    async def get_occurrences(self, occurrence_ids: list[UUID]) -> list[EventRow]:
        if not occurrence_ids:
            return []
        return await self._fetch(self._select_rows().where(EventOccurrence.id.in_(occurrence_ids)))

    @staticmethod
    def active_or_completed() -> ColumnElement[bool]:
        return and_(
            Event.status.in_([EventStatus.PUBLISHED, EventStatus.COMPLETED]),
            EventOccurrence.status.in_([
                OccurrenceStatus.SCHEDULED, OccurrenceStatus.COMPLETED,
            ]),
        )

    @classmethod
    def current_occurrence(cls, as_of: datetime | ColumnElement[datetime]) -> ColumnElement[bool]:
        end = func.coalesce(EventOccurrence.ends_at, EventOccurrence.starts_at)
        local_today = cls._local_date(as_of)
        local_start = cls._local_date(EventOccurrence.starts_at)
        return and_(
            Event.status == EventStatus.PUBLISHED,
            EventOccurrence.status == OccurrenceStatus.SCHEDULED,
            or_(
                end >= as_of,
                and_(EventOccurrence.is_all_day, local_start == local_today),
            ),
        )

    def public_statement(
            self, *, text_query: str | None = None, tag_id: UUID | None = None,
            date_from: date | None = None, date_to: date | None = None,
            free_only: bool = False, available_only: bool = False, viewer_id: UUID | None = None,
            include_completed: bool = False, occurrence_id: UUID | None = None,
    ) -> Select:
        """Shared access/eligibility predicate for map and legacy feed; no limits or ranking."""
        audience: ColumnElement[bool] = Event.participation_type.in_(PUBLIC_PARTICIPATION_TYPES)
        if viewer_id is not None:
            audience = or_(audience, Event.organizer_user_id == viewer_id)
            if not private_events_hidden(self.session):
                audience = or_(
                    audience,
                    (Event.participation_type == EventParticipationType.PRIVATE)
                    & going_in_occurrence(viewer_id),
                )
        statement = self._select_rows()
        if include_completed:
            statement = statement.where(
                self.active_or_completed(),
            )
        else:
            statement = statement.where(
                Event.status == EventStatus.PUBLISHED,
                EventOccurrence.status == OccurrenceStatus.SCHEDULED,
            )
        if occurrence_id is not None:
            # A direct link uses the same visibility checks as the event card.
            statement = statement.where(
                EventOccurrence.id == occurrence_id,
                or_(audience, and_(
                    Event.participation_type == EventParticipationType.FRIENDS,
                    event_audience(viewer_id),
                )),
            )
        else:
            statement = statement.where(audience)
        if viewer_id is not None and occurrence_id is None:
            statement = statement.where(
                or_(
                    Event.organizer_user_id == viewer_id,
                    ~exists().where(
                        EventDismissal.user_id == viewer_id, EventDismissal.event_id == Event.id,
                    ),
                )
            )

        if text_query:
            if re.fullmatch(r"#\w+", text_query.strip()):
                # Не разбиваем слова по подчёркиваниям и не находим только префикс тега.
                # После проверки \w+ в теге нет специальных символов regexp.
                hashtag = text_query.strip()
                pattern = rf"(^|[^[:alnum:]_#]){hashtag}($|[^[:alnum:]_])"
                statement = statement.where(Event.title.op("~*")(pattern))
            else:
                tsquery = func.websearch_to_tsquery("russian", text_query)
                statement = statement.where(Event.search_document.op("@@")(tsquery))
        if tag_id is not None:
            statement = statement.where(
                exists().where(
                    EventTag.event_id == Event.id,
                    EventTag.tag_id == Tag.id,
                    Tag.id == tag_id,
                )
            )
        if date_from is not None:
            last_day = self._local_date(
                func.coalesce(EventOccurrence.ends_at, EventOccurrence.starts_at)
            )
            statement = statement.where(last_day >= date_from)
        if date_to is not None:
            statement = statement.where(self._local_date(EventOccurrence.starts_at) <= date_to)
        if free_only:
            statement = statement.where(Event.price_type == EventPriceType.FREE)
        if available_only:
            capacity = func.coalesce(EventOccurrence.capacity_override, Event.capacity)
            statement = statement.where(or_(capacity.is_(None), going_count < capacity))

        return statement

    async def list_public(
            self,
            *,
            text_query: str | None = None,
            tag_id: UUID | None = None,
            date_from: date | None = None,
            date_to: date | None = None,
            free_only: bool = False,
            available_only: bool = False,
            friends_of: UUID | None = None,
            sort: EventSort = "novelty",
            latitude: float | None = None,
            longitude: float | None = None,
            offset: int = 0,
            limit: int = 20,
            viewer_id: UUID | None = None,
    ) -> list[EventRow]:
        statement = self.public_statement(
            text_query=text_query, tag_id=tag_id, date_from=date_from, date_to=date_to,
            free_only=free_only, available_only=available_only, viewer_id=viewer_id,
        )
        if friends_of is not None:
            friend_ids = select(
                case(
                    (Friendship.user_low_id == friends_of, Friendship.user_high_id),
                    else_=Friendship.user_low_id,
                )
            ).where(
                Friendship.status == FriendshipStatus.ACCEPTED,
                or_(Friendship.user_low_id == friends_of, Friendship.user_high_id == friends_of),
            )
            friends_going = (
                select(func.count(EventParticipation.id))
                .where(
                    EventParticipation.occurrence_id == EventOccurrence.id,
                    EventParticipation.status.in_(OCCUPIED),
                    EventParticipation.user_id.in_(friend_ids),
                )
                .correlate(EventOccurrence)
                .scalar_subquery()
            )
            statement = statement.order_by(friends_going.desc())

        # ORDER BY ... LIMIT: база держит только лучшие offset + limit строк, а не сортирует всё.
        sort_keys = await SORTINGS[sort].order_by(
            SortContext(self.session, viewer_id, latitude, longitude)
        )
        statement = (
            statement.order_by(*sort_keys, EventOccurrence.starts_at, Event.id)
            .offset(offset)
            .limit(limit)
        )
        return await self._fetch(statement)

    async def list_personal(
            self,
            user_id: UUID,
            *,
            kind: Literal["organized", "participating", "requested", "favorites", "dismissed"],
            offset: int = 0,
            limit: int = 20,
            sort: PersonalEventSort | None = None,
    ) -> list[EventRow]:
        statement = self._select_rows().where(
            event_audience(user_id)
        )
        if kind == "organized":
            statement = statement.where(Event.organizer_user_id == user_id)
        elif kind in {"participating", "requested"}:
            target = (
                OCCUPIED
                if kind == "participating"
                else (ParticipationStatus.REQUESTED,)
            )
            statement = statement.where(
                exists().where(
                    EventParticipation.occurrence_id == EventOccurrence.id,
                    EventParticipation.user_id == user_id,
                    EventParticipation.status.in_(target),
                )
            )
        elif kind in {"favorites", "dismissed"}:
            model = EventFavorite if kind == "favorites" else EventDismissal
            statement = statement.where(
                exists().where(model.user_id == user_id, model.event_id == Event.id)
            )
        else:
            raise ValueError("Unknown personal event list")
        ordering = (
            EventOccurrence.starts_at.desc() if sort == "start_desc" else EventOccurrence.starts_at
        )
        return await self._fetch(
            statement.order_by(ordering, Event.id, EventOccurrence.id).offset(offset).limit(limit)
        )

    async def personal_states(
            self, user_id: UUID, rows: Sequence[EventRow]
    ) -> dict[UUID, EventPersonalStateDTO]:
        if not rows:
            return {}
        event_ids = [row.event.id for row in rows]
        occurrence_ids = [row.occurrence.id for row in rows]
        favorites = set(
            (
                await self.session.scalars(
                    select(EventFavorite.event_id).where(
                        EventFavorite.user_id == user_id, EventFavorite.event_id.in_(event_ids)
                    )
                )
            ).all()
        )
        dismissals = set(
            (
                await self.session.scalars(
                    select(EventDismissal.event_id).where(
                        EventDismissal.user_id == user_id, EventDismissal.event_id.in_(event_ids)
                    )
                )
            ).all()
        )
        # Read both sources in a single snapshot, even during concurrent acceptance.
        memberships = await self.session.execute(
            select(EventOccurrence.id, EventParticipation.status, EventInvitation.id)
            .select_from(EventOccurrence)
            .outerjoin(EventParticipation, and_(
                EventParticipation.occurrence_id == EventOccurrence.id,
                EventParticipation.user_id == user_id,
            ))
            .outerjoin(EventInvitation, and_(
                EventInvitation.occurrence_id == EventOccurrence.id,
                EventInvitation.invitee_user_id == user_id,
                EventInvitation.status == InvitationStatus.PENDING,
            ))
            .where(EventOccurrence.id.in_(occurrence_ids))
        )
        states = {key: (status, invitation) for key, status, invitation in memberships}
        result = {}
        for row in rows:
            key = row.occurrence.id
            status, invitation_id = states.get(key, (None, None))
            state = member_state(status, invitation_id is not None)
            result[key] = EventPersonalStateDTO(
                is_favorite=row.event.id in favorites,
                is_dismissed=row.event.id in dismissals,
                participation_status=state,
                invitation_id=invitation_id if state == "INVITED" else None,
                available_actions=member_actions(
                    state, row.event, row.occurrence, row.participants_count,
                ),
            )
        return result

    async def list_going(self, user_id: UUID) -> list[EventRow]:
        return await self._fetch(
            self._select_rows()
            .where(
                going_in_occurrence(user_id),
                event_audience(user_id),
                Event.status == EventStatus.PUBLISHED,
                EventOccurrence.status == OccurrenceStatus.SCHEDULED,
            )
            .order_by(EventOccurrence.starts_at)
        )

    async def list_drafts(
            self, user_id: UUID, *, offset: int, limit: int, sort: PersonalEventSort | None = None,
    ) -> list[EventRow]:
        ordering = (
            EventOccurrence.starts_at.desc() if sort == "start_desc" else Event.updated_at.desc()
        )
        return await self._fetch(
            self._select_rows()
            .where(
                Event.organizer_user_id == user_id,
                Event.status == EventStatus.DRAFT,
            )
            .order_by(ordering, Event.id, EventOccurrence.id)
            .offset(offset)
            .limit(limit)
        )

    async def covers(self, event_ids: Iterable[UUID]) -> dict[UUID, UUID]:
        result = await self.session.execute(
            select(EventMedia.event_id, EventMedia.media_id)
            .join(MediaAsset, MediaAsset.id == EventMedia.media_id)
            .where(
                EventMedia.event_id.in_(list(event_ids)),
                EventMedia.role == EventMediaRole.COVER,
                MediaAsset.status == MediaStatus.READY,
                MediaAsset.deleted_at.is_(None),
            )
        )
        return dict(result.all())

    async def event_managers(self, event_id: UUID) -> Sequence[Profile]:
        return (await self.session.scalars(
            select(Profile)
            .join(EventManager, EventManager.user_id == Profile.id)
            .where(
                EventManager.event_id == event_id,
                Profile.deleted_at.is_(None),
                Profile.status == ProfileStatus.ACTIVE,
            )
            .order_by(EventManager.assigned_at, Profile.id)
        )).all()

    async def list_participants(
            self, occurrence_id: UUID,
    ) -> list[tuple[Profile, ParticipationStatus | Literal["INVITED"]]]:
        members = select(EventParticipation.user_id).where(
            EventParticipation.occurrence_id == occurrence_id,
            EventParticipation.status != ParticipationStatus.CANCELLED,
        )
        invited = select(EventInvitation.invitee_user_id).where(
            EventInvitation.occurrence_id == occurrence_id,
            EventInvitation.status == InvitationStatus.PENDING,
        )
        ids = members.union(invited).subquery()
        result = await self.session.execute(
            select(Profile, EventParticipation.status, EventInvitation.id)
            .join_from(Profile, ids, ids.c.user_id == Profile.id)
            .outerjoin(EventParticipation, and_(
                EventParticipation.occurrence_id == occurrence_id,
                EventParticipation.user_id == Profile.id,
            ))
            .outerjoin(EventInvitation, and_(
                EventInvitation.occurrence_id == occurrence_id,
                EventInvitation.invitee_user_id == Profile.id,
                EventInvitation.status == InvitationStatus.PENDING,
            ))
            .order_by(func.coalesce(EventParticipation.created_at, EventInvitation.created_at),
                      Profile.id)
        )
        return [
            (profile, state) for profile, status, invitation in result
            if (state := member_state(status, invitation is not None)) is not None
        ]

    async def get_participation(
            self, occurrence_id: UUID, user_id: UUID
    ) -> EventParticipation | None:
        return await self.session.scalar(
            select(EventParticipation).where(
                EventParticipation.occurrence_id == occurrence_id,
                EventParticipation.user_id == user_id,
            )
        )

    async def event_tags(self, event_ids: Iterable[UUID]) -> dict[UUID, list[EventTagDTO]]:
        rows = await self.session.execute(
            select(EventTag.event_id, Tag, TagCategory)
            .join(Tag, Tag.id == EventTag.tag_id)
            .join(TagCategory, TagCategory.id == Tag.category_id)
            .where(EventTag.event_id.in_(list(event_ids)))
            .order_by(TagCategory.sort_order, Tag.sort_order, Tag.name, Tag.id)
        )
        result: dict[UUID, list[EventTagDTO]] = {}
        for event_id, tag, category in rows:
            result.setdefault(event_id, []).append(
                EventTagDTO(
                    id=tag.id,
                    slug=tag.slug,
                    name=tag.name,
                    is_active=tag.is_active,
                    category=CategoryDTO.model_validate(category),
                )
            )
        return result

    async def locations(self, location_ids: Iterable[UUID]) -> dict[UUID, Location]:
        result = await self.session.scalars(
            select(Location).where(Location.id.in_(list(location_ids)))
        )
        return {location.id: location for location in result}

    async def profiles(self, user_ids: Iterable[UUID]) -> dict[UUID, Profile]:
        result = await self.session.scalars(select(Profile).where(Profile.id.in_(list(user_ids))))
        return {profile.id: profile for profile in result}

    async def validate_tags(
            self,
            tag_ids: Sequence[UUID],
            *,
            event_id: UUID | None = None,
    ) -> list[UUID]:
        if len(tag_ids) > 5 or len(set(tag_ids)) != len(tag_ids):
            raise InvalidTagSelectionError("Choose at most five unique tags")
        if not tag_ids:
            return []
        tags = await TagRepository(self.session).selected(tag_ids)
        if len(tags) != len(tag_ids):
            raise InvalidTagSelectionError("One or more tags do not exist")
        existing = set()
        if event_id is not None:
            existing = set(
                await self.session.scalars(
                    select(EventTag.tag_id).where(EventTag.event_id == event_id)
                )
            )
        if any(not tag.is_active and tag.id not in existing for tag in tags):
            raise InvalidTagSelectionError("Inactive tags cannot be newly assigned")
        return list(tag_ids)

    async def replace_tags(self, event_id: UUID, tag_ids: Iterable[UUID]) -> None:
        await self.session.execute(delete(EventTag).where(EventTag.event_id == event_id))
        self.session.add_all(EventTag(event_id=event_id, tag_id=tag_id) for tag_id in tag_ids)
        await self.session.flush()

    @staticmethod
    def _select_rows() -> Select:
        return (
            select(Event, EventOccurrence, going_count.label("participants_count"))
            .join(EventOccurrence, EventOccurrence.event_id == Event.id)
            .where(Event.deleted_at.is_(None))
        )

    @staticmethod
    def _local_date(moment):
        """Calendar date of a moment in the occurrence's own time zone."""
        return cast(func.timezone(EventOccurrence.timezone, moment), Date)

    async def _fetch(self, statement: Select) -> list[EventRow]:
        result = await self.session.execute(statement)
        return [EventRow(event, occurrence, count) for event, occurrence, count in result]
