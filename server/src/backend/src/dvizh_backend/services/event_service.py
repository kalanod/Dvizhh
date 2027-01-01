import re
from datetime import UTC, date, datetime
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from typing import Literal
from uuid import UUID, uuid4

from dvizh_backend.api.schemas.event import (
    CreateEventDTO,
    EventDetailDTO,
    EventDTO,
    EventSort,
    LocationDTO,
    ParticipantDTO,
    PersonalEventSort,
    UpdateEventDTO,
    UserSummaryDTO,
)
from dvizh_backend.api.schemas.invitation import (
    CreateInvitationDTO,
    InvitationCardDTO,
    InvitationDTO,
)
from dvizh_backend.config import get_settings
from dvizh_backend.database.models import Event, EventInvitation, EventOccurrence, Profile
from dvizh_backend.database.models.enums import (
    EventOrigin,
    EventParticipationType,
    EventStatus,
    ProfileStatus,
)
from dvizh_backend.database.services.access import can_manage_event, can_view_event_details
from dvizh_backend.database.services.catalog import LocationService, ProfileService
from dvizh_backend.database.services.engagement import EngagementService, InvitationService
from dvizh_backend.database.services.event_queries import EventQueryService, EventRow
from dvizh_backend.database.services.event_read_scope import private_events_hidden
from dvizh_backend.database.services.events import EventService as EventCRUDService
from dvizh_backend.database.services.exceptions import (
    EntityNotFoundError,
    InvalidStateTransitionError,
    PermissionDeniedError,
)
from dvizh_backend.database.services.participation import ParticipationService
from dvizh_backend.domain.transitions import OCCUPIED, ManagerAction, manager_actions
from dvizh_backend.services.event_presenter import EventPresenter
from dvizh_backend.services.place_geocoding import ProfileCityGeocoder
from .errors import UserInactiveError, UserNotFoundError
from .notification_service import NotificationService


class EventService:
    """Event and participation rules within one request-scoped database transaction.

    The API works with one occurrence per event: an event is created together with its
    occurrence, and participation is addressed through the earliest occurrence.
    """

    def __init__(self, session: AsyncSession, cities: ProfileCityGeocoder | None = None) -> None:
        self.cities = cities or ProfileCityGeocoder.from_settings(get_settings())
        self.events = EventCRUDService(session)
        self.queries = EventQueryService(session)
        self.presenter = EventPresenter(self.queries)
        self.participations = ParticipationService(session)
        self.profiles = ProfileService(session)
        self.locations = LocationService(session)
        self.session = session
        self.notifications = NotificationService(session)
        self.engagement = EngagementService(session)
        self.invitations = InvitationService(session)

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
    ) -> list[EventDTO]:
        if viewer_id is not None:
            await self._require_active_profile(viewer_id)
        if sort == "distance" and latitude is None and longitude is None and viewer_id:
            profile = await self.profiles.get(viewer_id)
            city = await self.cities.coordinates(profile.city) if profile and profile.city else None
            if city:
                latitude, longitude = city[0].latitude, city[0].longitude
        rows = await self.queries.list_public(
            text_query=text_query.strip() if text_query and text_query.strip() else None,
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
            viewer_id=viewer_id,
        )
        return await self.presenter.to_dtos(rows, viewer_id=viewer_id)

    async def list_calendar(self, user_id: UUID) -> list[EventDTO]:
        await self._require_active_profile(user_id)
        return await self.presenter.to_dtos(
            await self.queries.list_going(user_id), viewer_id=user_id
        )

    async def get_event(
            self, event_id: UUID, viewer_id: UUID | None = None,
    ) -> EventDetailDTO:
        if viewer_id is not None:
            await self._require_active_profile(viewer_id)
        row = await self._require_visible_row(event_id, viewer_id)
        card = (await self.presenter.to_dtos([row], viewer_id=viewer_id))[0]
        detail = EventDetailDTO.model_validate(card, from_attributes=True)
        detail.co_organizers = [
            UserSummaryDTO.model_validate(profile)
            for profile in await self.queries.event_managers(row.event.id)
            if profile.id != row.event.organizer_user_id
        ]
        return detail

    async def _require_visible_row(self, event_id: UUID, viewer_id: UUID | None) -> EventRow:
        row = await self._require_row(event_id)
        if not await can_view_event_details(
                self.session, row.event, viewer_id,
        ):
            raise PermissionDeniedError("Event details are not available")
        return row

    async def list_personal(
            self,
            user_id: UUID,
            *,
            kind: Literal["organized", "participating", "requested", "favorites", "dismissed"],
            offset: int = 0,
            limit: int = 20,
            sort: PersonalEventSort | None = None,
    ) -> list[EventDTO]:
        await self._require_active_profile(user_id)
        rows = await self.queries.list_personal(
            user_id, kind=kind, offset=offset, limit=limit, sort=sort,
        )
        return await self.presenter.to_dtos(rows, viewer_id=user_id)

    async def set_favorite(self, event_id: UUID, user_id: UUID, *, enabled: bool) -> EventDTO:
        await self._require_active_profile(user_id)
        row = await self._require_visible_row(event_id, user_id)
        await self.engagement.set_favorite(user_id, event_id, enabled=enabled)
        return (await self.presenter.to_dtos([row], viewer_id=user_id))[0]

    async def set_dismissed(self, event_id: UUID, user_id: UUID, *, enabled: bool) -> EventDTO:
        await self._require_active_profile(user_id)
        row = await self._require_visible_row(event_id, user_id)
        await self.engagement.set_dismissed(user_id, event_id, enabled=enabled)
        return (await self.presenter.to_dtos([row], viewer_id=user_id))[0]

    async def invite(self, event_id: UUID, data: CreateInvitationDTO) -> InvitationDTO:
        await self._require_active_profile(data.actor_id)
        await self._require_active_profile(data.invitee_id)
        row = await self._require_row(event_id)
        invitation = await self.invitations.invite(
            occurrence_id=row.occurrence.id,
            inviter_user_id=data.actor_id,
            invitee_user_id=data.invitee_id,
            message=data.message,
        )
        return InvitationDTO.model_validate(invitation)

    async def list_invitations(
            self, user_id: UUID, *, offset: int = 0, limit: int = 20
    ) -> list[InvitationCardDTO]:
        await self._require_active_profile(user_id)
        invitations = await self.invitations.list_incoming(user_id, offset=offset, limit=limit)
        rows = await self.queries.get_occurrences([item.occurrence_id for item in invitations])
        dtos = {
            card.occurrence_id: card
            for card in await self.presenter.to_dtos(rows, viewer_id=user_id)
        }
        return [
            InvitationCardDTO(
                invitation=InvitationDTO.model_validate(item), event=card
            )
            for item in invitations
            if (card := dtos.get(item.occurrence_id)) is not None
               and card.personal_state is not None and card.personal_state.invitation_id == item.id
        ]

    async def list_event_invitations(
            self, event_id: UUID, actor_id: UUID, *, offset: int = 0, limit: int = 20
    ) -> list[InvitationDTO]:
        await self._require_active_profile(actor_id)
        row = await self._require_row(event_id)
        await self.events._require_manager(row.event, actor_id)
        items = await self.session.scalars(
            select(EventInvitation)
            .where(EventInvitation.occurrence_id == row.occurrence.id)
            .order_by(EventInvitation.created_at.desc(), EventInvitation.id)
            .offset(offset)
            .limit(limit)
        )
        invitations = list(items)
        profiles = await self.profiles.list_active_by_ids(
            [item.invitee_user_id for item in invitations]
        )
        names = {profile.id: profile.display_name for profile in profiles}
        return [InvitationDTO.model_validate(item).model_copy(update={
            "invitee_name": names.get(item.invitee_user_id),
        }) for item in invitations]

    async def respond_to_invitation(
            self, invitation_id: UUID, user_id: UUID, *, accept: bool
    ) -> InvitationDTO:
        await self._require_active_profile(user_id)
        if accept:
            await self.participations.accept_invitation(invitation_id, user_id)
            invitation = await self.invitations.get(invitation_id)
        else:
            invitation = await self.invitations.decline(invitation_id, user_id)
        return InvitationDTO.model_validate(invitation)

    async def revoke_invitation(self, invitation_id: UUID, actor_id: UUID) -> InvitationDTO:
        await self._require_active_profile(actor_id)
        return InvitationDTO.model_validate(await self.invitations.revoke(invitation_id, actor_id))

    def _require_supported_participation_type(
            self, participation_type: EventParticipationType,
    ) -> None:
        if (
                participation_type == EventParticipationType.PRIVATE
                and private_events_hidden(self.session)
        ):
            raise PermissionDeniedError("Private events are not available in the mobile app")

    async def create_event(self, data: CreateEventDTO, *, draft: bool = False) -> EventDTO:
        self._require_supported_participation_type(data.participation_type)
        await self._require_active_profile(data.organizer_id)
        location_id = await self._save_location(None, data.location)
        event = Event(
            slug=self._make_slug(data.title),
            origin=EventOrigin.USER,
            status=EventStatus.DRAFT if draft else EventStatus.PUBLISHED,
            published_at=None if draft else datetime.now(UTC),
            organizer_user_id=data.organizer_id,
            created_by_user_id=data.organizer_id,
            location_id=location_id,
            **data.event_columns(),
        )
        occurrence = EventOccurrence(**data.occurrence_columns())
        tag_ids = await self.queries.validate_tags(data.tag_ids)
        await self.events.create_with_occurrence(event, occurrence, tag_ids=tag_ids)
        return await self.get_event(event.id, viewer_id=data.organizer_id)

    async def list_drafts(
            self, user_id: UUID, *, offset: int = 0, limit: int = 20,
            sort: PersonalEventSort | None = None,
    ) -> list[EventDTO]:
        await self._require_active_profile(user_id)
        return await self.presenter.to_dtos(
            await self.queries.list_drafts(user_id, offset=offset, limit=limit, sort=sort),
            viewer_id=user_id,
        )

    async def publish(self, event_id: UUID, actor_id: UUID) -> EventDTO:
        await self._require_active_profile(actor_id)
        await self.events.publish(event_id, actor_id)
        return await self.get_event(event_id, viewer_id=actor_id)

    async def cancel_event(self, event_id: UUID, actor_id: UUID) -> EventDTO:
        await self._require_active_profile(actor_id)
        event = await self.events._get_locked(event_id)
        await self.events._require_manager(event, actor_id)
        if event.status != EventStatus.CANCELLED:
            await self.events.cancel(event_id, actor_id)
            await self.notifications.event_changed(
                event, actor_id, kind="EVENT_CANCELLED", changed_fields=["status"]
            )
        return await self.get_event(event_id, viewer_id=actor_id)

    async def update_event(self, event_id: UUID, data: UpdateEventDTO, actor_id: UUID) -> EventDTO:
        await self._require_active_profile(actor_id)
        locked = await self.events._get_locked(event_id)
        await self.events._require_manager(locked, actor_id)
        if locked.participation_type != data.participation_type:
            self._require_supported_participation_type(data.participation_type)
        if locked.status not in {EventStatus.DRAFT, EventStatus.PUBLISHED}:
            raise InvalidStateTransitionError("Only drafts and published events can be edited")
        before = await self.get_event(event_id, viewer_id=actor_id)
        row = await self._require_row(event_id)
        previous_location_id = row.event.location_id
        location_id = await self._save_location(previous_location_id, data.location)
        for column, value in data.occurrence_columns().items():
            setattr(row.occurrence, column, value)
        await self.events.update(row.event, location_id=location_id, **data.event_columns())
        if location_id is None and previous_location_id is not None:
            await self._delete_location(previous_location_id)
        await self.queries.replace_tags(
            event_id, await self.queries.validate_tags(data.tag_ids, event_id=event_id)
        )
        after = await self.get_event(event_id, viewer_id=actor_id)
        before_data = before.model_dump(mode="json", exclude={"personal_state"})
        after_data = after.model_dump(mode="json", exclude={"personal_state"})
        changed = [key for key, value in before_data.items() if value != after_data[key]]
        if changed and locked.status == EventStatus.PUBLISHED:
            await self.notifications.event_changed(
                locked, actor_id, kind="EVENT_UPDATED", changed_fields=changed
            )
        return after

    async def delete_event(self, event_id: UUID, actor_id: UUID) -> None:
        await self._require_active_profile(actor_id)
        event = await self.events._get_locked(event_id)
        await self.events._require_manager(event, actor_id)
        row = await self._require_row(event_id)
        if event.status == EventStatus.PUBLISHED:
            await self.cancel_event(event_id, actor_id)
        await self.events.update(row.event, deleted_at=datetime.now(UTC))

    async def list_participants(
            self, event_id: UUID, viewer_id: UUID | None = None,
    ) -> list[ParticipantDTO]:
        row = await self._require_row(event_id)
        if not await can_view_event_details(
                self.session, row.event, viewer_id,
        ):
            raise PermissionDeniedError("Participant list is not available")
        is_manager = viewer_id is not None and await can_manage_event(
            self.session, row.event, viewer_id
        )
        participants = await self.queries.list_participants(row.occurrence.id)
        return [
            ParticipantDTO(
                user=UserSummaryDTO.model_validate(profile),
                status=status,
                available_actions=manager_actions(
                    status, row.event, row.occurrence, row.participants_count,
                ) if is_manager and viewer_id != profile.id and status != "INVITED" else [],
            )
            for profile, status in participants
            if is_manager or status in OCCUPIED or profile.id == viewer_id
        ]

    async def join(self, event_id: UUID, user_id: UUID) -> ParticipantDTO:
        row = await self._require_row(event_id)
        profile = await self._require_active_profile(user_id)
        participation = await self.participations.join(row.occurrence.id, user_id)
        return ParticipantDTO(
            user=UserSummaryDTO.model_validate(profile), status=participation.status
        )

    async def review_participation(
            self,
            event_id: UUID,
            user_id: UUID,
            actor_user_id: UUID,
            *,
            action: ManagerAction,
            reason: str | None = None,
    ) -> ParticipantDTO:
        row = await self._require_row(event_id)
        participation = await self.queries.get_participation(row.occurrence.id, user_id)
        if participation is None:
            raise EntityNotFoundError("Participation not found")
        profile = await self._require_profile(user_id)
        participation = await self.participations.manage(
            participation.id, actor_user_id, action=action, reason=reason
        )
        updated = await self._require_row(event_id)
        return ParticipantDTO(
            user=UserSummaryDTO.model_validate(profile), status=participation.status,
            available_actions=manager_actions(
                participation.status, updated.event, updated.occurrence, updated.participants_count,
            ),
        )

    async def leave(self, event_id: UUID, user_id: UUID) -> None:
        row = await self._require_row(event_id)
        await self.participations.cancel(row.occurrence.id, user_id)

    async def _require_row(self, event_id: UUID) -> EventRow:
        row = await self.queries.get_primary(event_id)
        if row is None:
            raise EntityNotFoundError("Event not found")
        return row

    async def _require_profile(self, user_id: UUID) -> Profile:
        profile = await self.profiles.get_by_id(user_id)
        if profile is None:
            raise UserNotFoundError("Profile not found")
        return profile

    async def _require_active_profile(self, user_id: UUID) -> Profile:
        profile = await self._require_profile(user_id)
        if profile.status != ProfileStatus.ACTIVE or profile.deleted_at is not None:
            raise UserInactiveError("Profile is not active")
        return profile

    async def _save_location(
            self, location_id: UUID | None, data: LocationDTO | None
    ) -> UUID | None:
        """Create or update the event's own location row; returns its ID, if any."""
        if data is None:
            return None
        location = await self.locations.get_by_id(location_id) if location_id else None
        if location is None:
            return (await self.locations.create(**data.model_dump())).id
        await self.locations.update(location, **data.model_dump())
        return location.id

    async def _delete_location(self, location_id: UUID) -> None:
        location = await self.locations.get_by_id(location_id)
        if location is not None:
            await self.locations.delete(location)

    @staticmethod
    def _make_slug(title: str) -> str:
        base = re.sub(r"[^\w]+", "-", title.lower()).strip("-")[:120]
        return f"{base}-{uuid4().hex[:8]}" if base else uuid4().hex
