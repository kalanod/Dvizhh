from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, computed_field

from dvizh_backend.database.models.enums import MediaStatus


class ImageDTO(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: UUID
    uploaded_by_user_id: UUID
    width: int | None
    height: int | None
    created_at: datetime

    @computed_field
    @property
    def content_url(self) -> str:
        return f"/api/media/{self.id}/content"


class MediaDTO(ImageDTO):
    original_filename: str | None
    content_type: str
    size_bytes: int
    status: MediaStatus


class GalleryPhotoDTO(ImageDTO):
    can_delete: bool

    @classmethod
    def from_photo(cls, photo: object, *, can_delete: bool) -> "GalleryPhotoDTO":
        image = ImageDTO.model_validate(photo, from_attributes=True)
        return cls(**image.model_dump(exclude={"content_url"}), can_delete=can_delete)


class GalleryPageDTO(BaseModel):
    total: int
    items: list[GalleryPhotoDTO]
    can_upload: bool
    has_more: bool


class MediaSelectionDTO(BaseModel):
    model_config = ConfigDict(extra="forbid")
    media_id: UUID | None


class MediaConfigDTO(BaseModel):
    max_bytes: int
    max_pixels: int
    formats: list[Literal["JPEG", "PNG", "WEBP"]]
