from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query, Request, Response

from dvizh_backend.api.dependencies import (
    MediaServiceDep,
    OptionalActorDep,
    RequiredActorDep,
    SettingsDep,
    check_actor,
)
from dvizh_backend.api.schemas.event import EventDTO
from dvizh_backend.api.schemas.media import MediaConfigDTO, MediaDTO, MediaSelectionDTO
from dvizh_backend.api.schemas.user import ProfileDTO
from dvizh_backend.services.media_errors import MediaTooLargeError

router = APIRouter(prefix="/api", tags=["media"])


@router.get("/media/config", summary="Ограничения загрузки изображений.")
async def media_config(settings: SettingsDep) -> MediaConfigDTO:
    return MediaConfigDTO(
        max_bytes=settings.media_max_mib * 1024 * 1024,
        max_pixels=settings.media_max_pixels,
        formats=["JPEG", "PNG", "WEBP"],
    )


@router.post(
    "/media",
    status_code=201,
    summary="Загрузить JPEG, PNG или WebP.",
    openapi_extra={
        "requestBody": {
            "required": True,
            "content": {
                "application/octet-stream": {"schema": {"type": "string", "format": "binary"}}
            },
        }
    },
)
async def upload_media(
        request: Request,
        user_id: UUID,
        media: MediaServiceDep,
        actor: RequiredActorDep,
        filename: Annotated[str | None, Query(max_length=255)] = None,
) -> MediaDTO:
    check_actor(actor, user_id)
    limit = media.max_upload_bytes
    length = request.headers.get("content-length")
    if length is not None:
        try:
            size = int(length)
        except ValueError as exc:
            raise HTTPException(400, "Invalid Content-Length") from exc
        if size < 0:
            raise HTTPException(400, "Invalid Content-Length")
        if size > limit:
            raise MediaTooLargeError("Upload exceeds size limit")
    data = bytearray()
    async for chunk in request.stream():
        if len(data) + len(chunk) > limit:
            raise MediaTooLargeError("Upload exceeds size limit")
        data.extend(chunk)
    return await media.upload(actor, bytes(data), filename)


@router.get(
    "/media/{media_id}/content",
    summary="Получить изображение.",
    openapi_extra={"security": [{}]},
    response_class=Response,
    responses={
        200: {"content": {"image/webp": {"schema": {"type": "string", "format": "binary"}}}},
    },
)
async def media_content(
        media_id: UUID,
        media: MediaServiceDep,
        actor: OptionalActorDep,
        viewer_id: Annotated[
            UUID | None,
            Query(deprecated=True, description="Ранее использованный идентификатор зрителя."),
        ] = None,
) -> Response:
    # Keep accepting legacy image URLs while basing visibility on the actual session.
    data, content_type = await media.content(media_id, actor)
    return Response(
        data,
        media_type=content_type,
        headers={
            "X-Content-Type-Options": "nosniff",
            "Cache-Control": "private, no-store",
        },
    )


@router.put("/users/{user_id}/avatar", summary="Назначить или убрать аватар.")
async def set_avatar(
        user_id: UUID, body: MediaSelectionDTO, media: MediaServiceDep, actor: RequiredActorDep,
) -> ProfileDTO:
    check_actor(actor, user_id)
    return await media.set_avatar(actor, body.media_id)


@router.put("/events/{event_id}/cover", summary="Назначить или убрать обложку.")
async def set_cover(
        event_id: UUID,
        actor_id: UUID,
        body: MediaSelectionDTO,
        media: MediaServiceDep,
        actor: RequiredActorDep,
) -> EventDTO:
    check_actor(actor, actor_id)
    return await media.set_cover(event_id, actor, body.media_id)
