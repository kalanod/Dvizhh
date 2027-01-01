import asyncio
import hashlib
import warnings
from PIL import Image, ImageOps, UnidentifiedImageError
from datetime import UTC, datetime
from io import BytesIO
from sqlalchemy import delete, exists, func, select
from sqlalchemy.ext.asyncio import AsyncSession
from uuid import UUID, uuid4

from dvizh_backend.api.schemas.event import EventDTO
from dvizh_backend.api.schemas.media import GalleryPageDTO, GalleryPhotoDTO, MediaDTO
from dvizh_backend.api.schemas.user import ProfileDTO, UpdateProfileDTO
from dvizh_backend.config import Settings
from dvizh_backend.database.models import Event, EventMedia, MediaAsset, Profile
from dvizh_backend.database.models.enums import (
    EventMediaRole,
    EventStatus,
    MediaStatus,
    ProfileStatus,
)
from dvizh_backend.database.services.access import can_view_event_details
from dvizh_backend.database.services.catalog import MediaAssetService
from dvizh_backend.database.services.exceptions import (
    EntityNotFoundError,
    InvalidStateTransitionError,
    PermissionDeniedError,
)
from dvizh_backend.storage import MediaStorage
from .event_service import EventService
from .media_errors import InvalidImageError, MediaTooLargeError, MediaUnavailableError
from .user_service import UserService


def normalize_image(data: bytes, *, max_pixels: int, max_bytes: int) -> tuple[bytes, int, int]:
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(BytesIO(data)) as source:
                if (
                        source.format not in {"JPEG", "PNG", "WEBP"}
                        or getattr(source, "n_frames", 1) != 1
                ):
                    raise InvalidImageError("Use a static JPEG, PNG or WebP image")
                if source.width * source.height > max_pixels:
                    raise MediaTooLargeError("Image has too many pixels")
                source.load()
                image = ImageOps.exif_transpose(source)
                image = image.convert(
                    "RGBA" if "A" in image.getbands() or "transparency" in image.info else "RGB"
                )
                image.info.clear()
                image.thumbnail((4096, 4096))
                output = BytesIO()
                image.save(output, format="WEBP", quality=85)
                result = output.getvalue()
                if len(result) > max_bytes:
                    raise MediaTooLargeError("Processed image exceeds upload limit")
                return result, image.width, image.height
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise InvalidImageError("Invalid or corrupt image") from exc
    except (Image.DecompressionBombWarning, Image.DecompressionBombError) as exc:
        raise MediaTooLargeError("Image has too many pixels") from exc


class MediaService:
    def __init__(self, session: AsyncSession, storage: MediaStorage, settings: Settings) -> None:
        self.session, self.storage, self.settings = session, storage, settings
        self.assets = MediaAssetService(session)

    @property
    def max_upload_bytes(self) -> int:
        return self.settings.media_max_mib * 1024 * 1024

    async def set_avatar(self, user_id: UUID, media_id: UUID | None) -> ProfileDTO:
        """Coordinate media ownership/readiness and the profile's own invariants."""
        if media_id is not None:
            await self.require_owned(media_id, user_id)
        return await UserService(self.session).update_profile(
            user_id, UpdateProfileDTO(avatar_media_id=media_id)
        )

    async def upload(self, user_id: UUID, data: bytes, filename: str | None) -> MediaDTO:
        await UserService(self.session).get_profile(user_id)
        limit = self.max_upload_bytes
        if len(data) > limit:
            raise MediaTooLargeError("Upload exceeds size limit")
        normalized, width, height = await asyncio.to_thread(
            normalize_image, data, max_pixels=self.settings.media_max_pixels, max_bytes=limit
        )
        media_id = uuid4()
        key = f"images/{user_id}/{media_id}.webp"
        media = MediaAsset(
            id=media_id,
            uploaded_by_user_id=user_id,
            bucket=self.settings.s3_bucket,
            object_key=key,
            original_filename=filename,
            content_type="image/webp",
            size_bytes=len(normalized),
            checksum_sha256=hashlib.sha256(normalized).hexdigest(),
            width=width,
            height=height,
            status=MediaStatus.UPLOADING,
        )
        self.session.add(media)
        await self.session.flush()

        async def cleanup() -> None:
            await self.storage.remove(self.settings.s3_bucket, key)

        self.session.info.setdefault("rollback_callbacks", []).append(cleanup)
        await self.storage.put(media.bucket, media.object_key, normalized)
        media.status, media.ready_at = MediaStatus.READY, datetime.now(UTC)
        await self.session.flush()
        await self.session.refresh(media)
        return MediaDTO.model_validate(media)

    async def require_owned(self, media_id: UUID, user_id: UUID) -> MediaAsset:
        media = await self.session.get(MediaAsset, media_id)
        if media is None:
            raise EntityNotFoundError("Media not found")
        if media.uploaded_by_user_id != user_id:
            raise PermissionDeniedError("Media belongs to another user")
        if media.status != MediaStatus.READY or media.deleted_at is not None:
            raise MediaUnavailableError("Media is not ready")
        if await self.assets.gallery_event_id(media_id) is not None:
            raise MediaUnavailableError("Gallery photos cannot be used as public images")
        return media

    async def _gallery_access(self, event_id: UUID, actor: UUID) -> bool:
        """Require membership and return whether the actor is the organizer."""
        await EventService(self.session)._require_active_profile(actor)
        return await self.assets.require_gallery_access(event_id, actor)

    async def gallery(
            self, event_id: UUID, actor: UUID, *, limit: int, offset: int
    ) -> GalleryPageDTO:
        organizer = await self._gallery_access(event_id, actor)
        photos, total = await self.assets.gallery_photos(event_id, limit=limit, offset=offset)
        return GalleryPageDTO(
            items=[
                GalleryPhotoDTO.from_photo(
                    photo,
                    can_delete=organizer or photo.uploaded_by_user_id == actor,
                )
                for photo in photos
            ],
            can_upload=True,
            total=total,
            has_more=offset + len(photos) < total,
        )

    async def add_gallery_photo(
            self, event_id: UUID, actor: UUID, data: bytes
    ) -> GalleryPhotoDTO:
        await self._gallery_access(event_id, actor)
        photo = await self.upload(actor, data, None)
        # Do not lock an event during S3 I/O. Recheck after serializing with participation writes.
        await EventService(self.session).events._get_locked(event_id)
        await self._gallery_access(event_id, actor)
        self.session.add(
            EventMedia(event_id=event_id, media_id=photo.id, role=EventMediaRole.GALLERY)
        )
        await self.session.flush()
        return GalleryPhotoDTO.from_photo(photo, can_delete=True)

    async def delete_gallery_photo(self, event_id: UUID, actor: UUID, media_id: UUID) -> None:
        events = EventService(self.session)
        await events._require_active_profile(actor)
        event = await events.events._get_locked(event_id)
        link = await self.session.get(EventMedia, (event_id, media_id))
        if link is None or link.role != EventMediaRole.GALLERY:
            raise EntityNotFoundError("Gallery photo not found")
        photo = await self.session.get(MediaAsset, media_id)
        if photo is None:
            raise EntityNotFoundError("Gallery photo not found")
        if actor not in (event.organizer_user_id, photo.uploaded_by_user_id):
            raise PermissionDeniedError("Only the author or organizer can delete this photo")
        await self.session.delete(link)
        photo.status = MediaStatus.DELETED
        photo.deleted_at = datetime.now(UTC)
        await self.session.flush()

        async def cleanup() -> None:
            await self.storage.remove(photo.bucket, photo.object_key)

        self.session.info.setdefault("commit_callbacks", []).append(cleanup)

    async def content(self, media_id: UUID, viewer_id: UUID | None) -> tuple[bytes, str]:
        media = await self.session.get(MediaAsset, media_id)
        if media is None or media.status != MediaStatus.READY or media.deleted_at is not None:
            raise EntityNotFoundError("Media not found")
        event_id = await self.assets.gallery_event_id(media_id)
        if event_id is not None:
            if viewer_id is None:
                raise PermissionDeniedError("Gallery photos are private")
            await self._gallery_access(event_id, viewer_id)
        allowed = event_id is not None or media.uploaded_by_user_id == viewer_id
        if not allowed:
            allowed = bool(
                await self.session.scalar(
                    select(
                        exists().where(
                            Profile.avatar_media_id == media_id,
                            Profile.deleted_at.is_(None),
                            Profile.status == ProfileStatus.ACTIVE,
                        )
                    )
                )
            )
        if not allowed:
            events = (
                await self.session.scalars(
                    select(Event)
                    .join(EventMedia, EventMedia.event_id == Event.id)
                    .where(
                        EventMedia.media_id == media_id,
                        EventMedia.role == EventMediaRole.COVER,
                        Event.deleted_at.is_(None),
                    )
                )
            ).all()
            for event in events:
                if await can_view_event_details(self.session, event, viewer_id):
                    allowed = True
                    break
        if not allowed:
            raise PermissionDeniedError("Media is not publicly available")
        return (
            await self.storage.read(
                media.bucket, media.object_key, self.settings.media_max_mib * 1024 * 1024
            ),
            media.content_type,
        )

    async def set_cover(self, event_id: UUID, actor_id: UUID, media_id: UUID | None) -> EventDTO:
        events = EventService(self.session)
        await events._require_active_profile(actor_id)
        event = await events.events._get_locked(event_id)
        await events.events._require_manager(event, actor_id)
        if event.status not in {EventStatus.DRAFT, EventStatus.PUBLISHED}:
            raise InvalidStateTransitionError("Cannot change the cover of this event")
        if media_id is not None:
            await self.require_owned(media_id, actor_id)
        existing = await self.session.scalar(
            select(EventMedia.media_id).where(
                EventMedia.event_id == event_id, EventMedia.role == EventMediaRole.COVER
            )
        )
        if existing != media_id:
            await self.session.execute(
                delete(EventMedia).where(
                    EventMedia.event_id == event_id, EventMedia.role == EventMediaRole.COVER
                )
            )
            if media_id is not None:
                self.session.add(
                    EventMedia(event_id=event_id, media_id=media_id, role=EventMediaRole.COVER)
                )
            event.updated_at = func.now()
            await self.session.flush()
            if event.status == EventStatus.PUBLISHED:
                await events.notifications.event_changed(
                    event, actor_id, kind="EVENT_UPDATED", changed_fields=["cover_media_id"]
                )
        return await events.get_event(event_id, viewer_id=actor_id)
