from sqlalchemy import func, select
from uuid import UUID

from .base import BaseCRUDService
from .event_queries import going_in_occurrence
from .exceptions import EntityNotFoundError, PermissionDeniedError
from ..models import (
    Event,
    EventMedia,
    EventOccurrence,
    ExternalSource,
    Location,
    MediaAsset,
    Organization,
    Profile,
    Tag,
)
from ..models.enums import EventMediaRole, MediaStatus, ProfileStatus


class ProfileService(BaseCRUDService[Profile]):
    model = Profile

    async def get_by_username(self, username: str) -> Profile | None:
        return await self.session.scalar(select(Profile).where(Profile.username == username))

    async def get_for_update(self, user_id: UUID) -> Profile | None:
        statement = select(Profile).where(Profile.id == user_id).with_for_update()
        return await self.session.scalar(statement)

    async def list_active(self, *, offset: int = 0, limit: int = 50) -> list[Profile]:
        result = await self.session.scalars(
            select(Profile)
            .where(Profile.status == ProfileStatus.ACTIVE, Profile.deleted_at.is_(None))
            .order_by(Profile.created_at.desc(), Profile.id)
            .offset(offset)
            .limit(limit)
        )
        return list(result.all())

    async def list_active_by_ids(self, user_ids: list[UUID]) -> list[Profile]:
        if not user_ids:
            return []
        result = await self.session.scalars(
            select(Profile).where(
                Profile.id.in_(user_ids),
                Profile.status == ProfileStatus.ACTIVE,
                Profile.deleted_at.is_(None),
            )
        )
        return list(result.all())


class OrganizationService(BaseCRUDService[Organization]):
    model = Organization


class TagService(BaseCRUDService[Tag]):
    model = Tag


class LocationService(BaseCRUDService[Location]):
    model = Location


class MediaAssetService(BaseCRUDService[MediaAsset]):
    model = MediaAsset

    async def require_gallery_access(self, event_id: UUID, actor: UUID) -> bool:
        """Check the primary occurrence without counting its entire roster for every image."""
        row = (await self.session.execute(
            select(Event.organizer_user_id, going_in_occurrence(actor))
            .join(EventOccurrence, EventOccurrence.event_id == Event.id)
            .where(Event.id == event_id, Event.deleted_at.is_(None))
            .order_by(EventOccurrence.starts_at)
            .limit(1)
        )).first()
        if row is None:
            raise EntityNotFoundError("Event not found")
        organizer_id, participating = row
        if organizer_id != actor and not participating:
            raise PermissionDeniedError("Only event participants can access the gallery")
        return organizer_id == actor

    async def gallery_event_id(self, media_id: UUID) -> UUID | None:
        return await self.session.scalar(
            select(EventMedia.event_id).where(
                EventMedia.media_id == media_id, EventMedia.role == EventMediaRole.GALLERY
            )
        )

    async def gallery_photos(
            self, event_id: UUID, *, limit: int, offset: int
    ) -> tuple[list[MediaAsset], int]:
        photos = (
            select(MediaAsset)
            .join(EventMedia, EventMedia.media_id == MediaAsset.id)
            .where(
                EventMedia.event_id == event_id,
                EventMedia.role == EventMediaRole.GALLERY,
                MediaAsset.status == MediaStatus.READY,
                MediaAsset.deleted_at.is_(None),
            )
        )
        rows = (await self.session.execute(
            photos.add_columns(func.count().over())
            .order_by(EventMedia.created_at.desc(), EventMedia.media_id.desc())
            .offset(offset)
            .limit(limit)
        )).all()
        if rows:
            return [row[0] for row in rows], rows[0][1]
        # An offset past the last row has no window count.
        if offset:
            return [], await self.session.scalar(photos.with_only_columns(func.count())) or 0
        return [], 0


class ExternalSourceService(BaseCRUDService[ExternalSource]):
    model = ExternalSource
