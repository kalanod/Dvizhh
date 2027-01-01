from datetime import UTC, datetime
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from uuid import UUID

from dvizh_backend.domain.transitions import (
    INVITATION,
    MANAGER,
    MEMBER,
    OCCUPIED,
    ManagerAction,
    MemberAction,
    active,
    entry_action,
    member_state,
)
from .access import can_manage_event, can_view_event_details
from .exceptions import (
    CapacityReachedError,
    EntityNotFoundError,
    InvalidStateTransitionError,
    JoinUnavailableError,
    PermissionDeniedError,
)
from ..models import (
    Event,
    EventInvitation,
    EventOccurrence,
    EventParticipation,
    ParticipationStatusHistory,
)
from ..models.enums import (
    InvitationStatus,
    ParticipationStatus,
)


class ParticipationService:
    def __init__(self, session: AsyncSession) -> None:
        self.session = session

    async def join(self, occurrence_id: UUID, user_id: UUID) -> EventParticipation:
        occurrence, event = await self._lock_occurrence_and_event(occurrence_id)
        await self._require_entry(occurrence, event, user_id)

        invitation = await self._lock_pending_invitation(occurrence.id, user_id)
        participation = await self._get_participation(occurrence.id, user_id, lock=True)
        if invitation is None and participation and participation.status in (
                ParticipationStatus.GOING, ParticipationStatus.REQUESTED,
        ):
            return participation
        action = entry_action(event.participation_type, invitation is not None)
        participation = await self._enter(
            occurrence, event, participation, user_id, action,
        )
        if invitation is not None:
            await self._mark_invitation_accepted(invitation)
        return participation

    async def manage(
            self, participation_id: UUID, actor_user_id: UUID, *,
            action: ManagerAction, reason: str | None = None,
    ) -> EventParticipation:
        participation = await self.session.get(EventParticipation, participation_id)
        if participation is None:
            raise EntityNotFoundError("Participation not found")
        # All participation changes lock occurrence before participation.
        occurrence, event = await self._lock_occurrence_and_event(participation.occurrence_id)
        invitation = await self._lock_pending_invitation(occurrence.id, participation.user_id)
        participation = await self.session.scalar(
            select(EventParticipation)
            .where(EventParticipation.id == participation_id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
        if participation is None:
            raise EntityNotFoundError("Participation not found")
        if not await can_manage_event(self.session, event, actor_user_id):
            raise PermissionDeniedError("User cannot manage participants")
        if participation.user_id == actor_user_id:
            raise PermissionDeniedError("Cannot moderate your own participation")
        self._require_joinable(occurrence, event)
        target_status = MANAGER.target(participation.status, action)
        if target_status is None:
            raise InvalidStateTransitionError("Action unavailable for current participation")
        if target_status in OCCUPIED and participation.status not in OCCUPIED:
            await self._require_capacity(occurrence, event)
        if invitation is not None:
            invitation.status = InvitationStatus.REVOKED
            invitation.responded_at = datetime.now(UTC)

        return await self._set_status(
            participation,
            occurrence_id=occurrence.id,
            user_id=participation.user_id,
            target_status=target_status,
            actor_user_id=actor_user_id,
            reason=reason,
        )

    async def cancel(self, occurrence_id: UUID, user_id: UUID) -> EventParticipation:
        occurrence, event = await self._lock_occurrence_and_event(occurrence_id)
        self._require_joinable(occurrence, event)
        invitation = await self._lock_pending_invitation(occurrence.id, user_id)
        participation = await self._get_participation(occurrence_id, user_id, lock=True)
        action = (
            MemberAction.LEAVE
            if participation and participation.status == ParticipationStatus.GOING
            else MemberAction.WITHDRAW
        )
        if not participation or MEMBER.target(participation.status, action) is None:
            raise InvalidStateTransitionError("There is no active participation to cancel")
        if invitation is not None:
            invitation.status = InvitationStatus.DECLINED
            invitation.responded_at = datetime.now(UTC)

        return await self._set_status(
            participation,
            occurrence_id=occurrence_id,
            user_id=user_id,
            target_status=ParticipationStatus.CANCELLED,
            actor_user_id=user_id,
        )

    async def accept_invitation(self, invitation_id: UUID, user_id: UUID) -> EventParticipation:
        invitation = await self.session.get(EventInvitation, invitation_id)
        if invitation is None:
            raise EntityNotFoundError("Invitation not found")
        # Use the same lock order as invite(): occurrence, then invitation.
        occurrence, event = await self._lock_occurrence_and_event(invitation.occurrence_id)
        invitation = await self.session.scalar(
            select(EventInvitation)
            .where(EventInvitation.id == invitation_id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
        if invitation is None:
            raise EntityNotFoundError("Invitation not found")
        if invitation.invitee_user_id != user_id:
            raise PermissionDeniedError("Invitation belongs to another user")
        if invitation.status == InvitationStatus.ACCEPTED:
            participation = await self._get_participation(occurrence.id, user_id, lock=True)
            if participation is not None and participation.status == ParticipationStatus.GOING:
                return participation
            raise InvalidStateTransitionError("Accepted invitation cannot be used again")
        if invitation.status != InvitationStatus.PENDING:
            raise InvalidStateTransitionError("Invitation is no longer pending")

        await self._require_entry(occurrence, event, user_id)

        participation = await self._get_participation(occurrence.id, user_id, lock=True)
        participation = await self._enter(
            occurrence, event, participation, user_id, MemberAction.ACCEPT_INVITATION,
        )
        await self._mark_invitation_accepted(invitation)
        return participation

    async def _lock_pending_invitation(
            self, occurrence_id: UUID, user_id: UUID
    ) -> EventInvitation | None:
        return await self.session.scalar(
            select(EventInvitation)
            .where(
                EventInvitation.occurrence_id == occurrence_id,
                EventInvitation.invitee_user_id == user_id,
                EventInvitation.status == InvitationStatus.PENDING,
            )
            .with_for_update()
            .execution_options(populate_existing=True)
        )

    async def _mark_invitation_accepted(self, invitation: EventInvitation) -> None:
        target = INVITATION.target(invitation.status, "accept")
        if target is None:
            raise InvalidStateTransitionError("Invitation is no longer pending")
        invitation.status = target
        invitation.responded_at = datetime.now(UTC)
        await self.session.flush()
        await self.session.refresh(invitation)

    async def _enter(
            self,
            occurrence: EventOccurrence,
            event: Event,
            participation: EventParticipation | None,
            user_id: UUID,
            action: MemberAction,
    ) -> EventParticipation:
        current = participation.status if participation else None
        invited = action == MemberAction.ACCEPT_INVITATION
        if invited and current == ParticipationStatus.GOING:
            return participation
        state = member_state(current, invited)
        target_status = MEMBER.target(state or ParticipationStatus.CANCELLED, action)
        if target_status is None:
            raise InvalidStateTransitionError("Cannot enter from current participation")
        if target_status == ParticipationStatus.GOING:
            await self._require_capacity(occurrence, event)
        return await self._set_status(
            participation,
            occurrence_id=occurrence.id,
            user_id=user_id,
            target_status=target_status,
            actor_user_id=user_id,
        )

    async def _require_entry(
            self, occurrence: EventOccurrence, event: Event, user_id: UUID
    ) -> None:
        self._require_joinable(occurrence, event)
        if not await can_view_event_details(
                self.session, event, user_id,
        ):
            raise PermissionDeniedError("User cannot access this event")

    async def _lock_occurrence_and_event(
            self, occurrence_id: UUID
    ) -> tuple[EventOccurrence, Event]:
        # Event edits lock the event before updating its occurrences.
        event = await self.session.scalar(
            select(Event)
            .join(EventOccurrence, EventOccurrence.event_id == Event.id)
            .where(EventOccurrence.id == occurrence_id)
            .with_for_update(read=True, of=Event)
            .execution_options(populate_existing=True)
        )
        if event is None:
            raise EntityNotFoundError("Event occurrence not found")
        occurrence = await self.session.scalar(
            select(EventOccurrence)
            .where(EventOccurrence.id == occurrence_id, EventOccurrence.event_id == event.id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
        if occurrence is None:
            raise EntityNotFoundError("Event occurrence not found")
        return occurrence, event

    @staticmethod
    def _require_joinable(occurrence: EventOccurrence, event: Event) -> None:
        if not active(event, occurrence):
            raise JoinUnavailableError("Event or occurrence is not open for participation")

    async def _require_capacity(self, occurrence: EventOccurrence, event: Event) -> None:
        capacity = occurrence.capacity_override
        if capacity is None:
            capacity = event.capacity
        if capacity is None:
            return

        going_count = await self.session.scalar(
            select(func.count(EventParticipation.id)).where(
                EventParticipation.occurrence_id == occurrence.id,
                EventParticipation.status.in_(OCCUPIED),
            )
        )
        if (going_count or 0) >= capacity:
            raise CapacityReachedError("No places are available")

    async def _get_participation(
            self, occurrence_id: UUID, user_id: UUID, *, lock: bool
    ) -> EventParticipation | None:
        statement = select(EventParticipation).where(
            EventParticipation.occurrence_id == occurrence_id,
            EventParticipation.user_id == user_id,
        )
        if lock:
            statement = statement.with_for_update().execution_options(populate_existing=True)
        return await self.session.scalar(statement)

    async def _set_status(
            self,
            participation: EventParticipation | None,
            *,
            occurrence_id: UUID,
            user_id: UUID,
            target_status: ParticipationStatus,
            actor_user_id: UUID,
            reason: str | None = None,
    ) -> EventParticipation:
        now = datetime.now(UTC)
        previous_status = participation.status if participation is not None else None
        if participation is None:
            participation = EventParticipation(
                occurrence_id=occurrence_id,
                user_id=user_id,
                status=target_status,
            )
            self.session.add(participation)
            await self.session.flush()
        else:
            participation.status = target_status

        participation.rejection_reason = None
        if target_status == ParticipationStatus.REQUESTED:
            participation.joined_at = None
            participation.requested_at = now
            participation.decided_at = None
            participation.decided_by_user_id = None
            participation.cancelled_at = None
        elif target_status == ParticipationStatus.GOING:
            participation.joined_at = now
            participation.cancelled_at = None
            if previous_status in {ParticipationStatus.REQUESTED, ParticipationStatus.REJECTED}:
                participation.decided_at = now
                participation.decided_by_user_id = actor_user_id
            else:
                participation.decided_at = None
                participation.decided_by_user_id = None
        elif target_status == ParticipationStatus.REJECTED:
            participation.decided_at = now
            participation.decided_by_user_id = actor_user_id
            participation.rejection_reason = reason
        elif target_status == ParticipationStatus.CANCELLED:
            participation.cancelled_at = now

        self.session.add(
            ParticipationStatusHistory(
                participation_id=participation.id,
                from_status=previous_status,
                to_status=target_status,
                changed_by_user_id=actor_user_id,
                reason=reason,
            )
        )
        await self.session.flush()
        return participation
