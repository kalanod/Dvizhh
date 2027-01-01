from uuid import UUID

from sqlalchemy import Select, case, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from dvizh_backend.domain.transitions import OCCUPIED

from ..models import Event, EventOccurrence, EventParticipation, Friendship, Profile
from ..models.enums import FriendshipStatus, ProfileStatus
from .event_queries import EventQueryService


class FriendshipService:
    """Direct friendship persistence. State transitions belong to UserService."""

    def __init__(self, session: AsyncSession) -> None:
        self.session = session

    async def get_pair(
            self, user_low_id: UUID, user_high_id: UUID, *, for_update: bool = False
    ) -> Friendship | None:
        statement = select(Friendship).where(
            Friendship.user_low_id == user_low_id,
            Friendship.user_high_id == user_high_id,
        )
        if for_update:
            statement = statement.with_for_update()
        return await self.session.scalar(statement)

    async def add(self, friendship: Friendship) -> Friendship:
        self.session.add(friendship)
        await self.session.flush()
        return friendship

    async def flush(self) -> None:
        await self.session.flush()

    async def list_accepted_for_user(self, user_id: UUID) -> list[Friendship]:
        result = await self.session.scalars(
            select(Friendship)
            .where(
                Friendship.status == FriendshipStatus.ACCEPTED,
                or_(Friendship.user_low_id == user_id, Friendship.user_high_id == user_id),
            )
            .order_by(
                Friendship.responded_at.desc(), Friendship.user_low_id, Friendship.user_high_id
            )
        )
        return list(result.all())

    @staticmethod
    def _active_friends(user_id: UUID) -> Select[tuple[Profile]]:
        other_id = case(
            (Friendship.user_low_id == user_id, Friendship.user_high_id),
            else_=Friendship.user_low_id,
        )
        return select(Profile).join(Friendship, Profile.id == other_id).where(
            Friendship.status == FriendshipStatus.ACCEPTED,
            or_(Friendship.user_low_id == user_id, Friendship.user_high_id == user_id),
            Profile.status == ProfileStatus.ACTIVE,
            Profile.deleted_at.is_(None),
        )

    async def preview(self, user_id: UUID, *, limit: int) -> tuple[list[Profile], int]:
        mine = (
            select(EventParticipation.occurrence_id)
            .join(EventOccurrence, EventOccurrence.id == EventParticipation.occurrence_id)
            .join(Event, Event.id == EventOccurrence.event_id)
            .where(
                EventParticipation.user_id == user_id,
                EventParticipation.status.in_(OCCUPIED),
                Event.deleted_at.is_(None),
                EventQueryService.active_or_completed(),
                ~EventQueryService.current_occurrence(func.now()),
            )
        )
        shared = (
            select(EventParticipation.user_id, func.count().label("meetings"))
            .where(
                EventParticipation.occurrence_id.in_(mine),
                EventParticipation.status.in_(OCCUPIED),
            )
            .group_by(EventParticipation.user_id)
            .subquery()
        )
        rows = (await self.session.execute(
            self._active_friends(user_id)
            .outerjoin(shared, shared.c.user_id == Profile.id)
            .add_columns(func.count().over())
            .order_by(
                shared.c.meetings.desc().nulls_last(), func.lower(Profile.display_name), Profile.id,
            )
            .limit(limit)
        )).all()
        return [row[0] for row in rows], rows[0][1] if rows else 0

    async def search_friends(
            self, user_id: UUID, query: str, *, offset: int, limit: int,
    ) -> list[Profile]:
        statement = self._active_friends(user_id)
        if query:
            statement = statement.where(or_(
                func.lower(Profile.display_name).contains(query.lower(), autoescape=True),
                func.lower(Profile.username).contains(query.lower(), autoescape=True),
            ))
        result = await self.session.scalars(statement.order_by(
            func.lower(Profile.display_name), Profile.id,
        ).offset(offset).limit(limit))
        return list(result.all())

    async def list_pending(
            self, user_id: UUID, *, incoming: bool, offset: int = 0, limit: int = 20
    ) -> list[Friendship]:
        direction = (
            Friendship.requested_by_user_id != user_id
            if incoming
            else Friendship.requested_by_user_id == user_id
        )
        result = await self.session.scalars(
            select(Friendship)
            .where(
                Friendship.status == FriendshipStatus.PENDING,
                or_(Friendship.user_low_id == user_id, Friendship.user_high_id == user_id),
                direction,
            )
            .order_by(
                Friendship.requested_at.desc(), Friendship.user_low_id, Friendship.user_high_id
            )
            .offset(offset)
            .limit(limit)
        )
        return list(result.all())
