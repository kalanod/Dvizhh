"""Read-only discovery endpoint; actors come from the verified account cookie."""

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Response

from dvizh_backend.api.dependencies import get_discovery_service, get_discovery_viewer
from dvizh_backend.api.schemas.discovery import (
    DiscoveryBootstrapRequest,
    DiscoveryBootstrapResponse,
    DiscoveryCellRequest,
    DiscoveryCellResponse,
    DiscoveryPointsRequest,
    DiscoveryPointsResponse,
    DiscoveryRequest,
    DiscoveryResponse,
)
from dvizh_backend.api.security import check_viewer_filters
from dvizh_backend.services.discovery_service import EventDiscoveryService

router = APIRouter(prefix="/api/events", tags=["discovery"])


@router.post(
    "/discovery/bootstrap", summary="Ближайшая опорная точка для начальной камеры.",
    openapi_extra={"security": [{}]},
)
async def bootstrap(
        body: DiscoveryBootstrapRequest,
        response: Response,
        service: Annotated[EventDiscoveryService, Depends(get_discovery_service)],
        viewer_id: Annotated[UUID | None, Depends(get_discovery_viewer)],
) -> DiscoveryBootstrapResponse:
    check_viewer_filters(viewer_id, body.filters.viewer_id, body.filters.friends_of)
    response.headers["Cache-Control"] = "private, no-store"
    return await service.bootstrap(body, viewer_id)


@router.post(
    "/discovery/points",
    summary="Точки событий для локальной кластеризации.",
    openapi_extra={"security": [{}]},
)
async def points(
        body: DiscoveryPointsRequest,
        response: Response,
        service: Annotated[EventDiscoveryService, Depends(get_discovery_service)],
        viewer_id: Annotated[UUID | None, Depends(get_discovery_viewer)],
) -> DiscoveryPointsResponse:
    check_viewer_filters(viewer_id, body.filters.viewer_id, body.filters.friends_of)
    response.headers["Cache-Control"] = "private, no-store"
    return await service.points(body, viewer_id)


@router.post(
    "/discovery/cell",
    summary="Версионированная страница событий географической ячейки.",
    openapi_extra={"security": [{}]},
)
async def cell(
        body: DiscoveryCellRequest,
        response: Response,
        service: Annotated[EventDiscoveryService, Depends(get_discovery_service)],
        viewer_id: Annotated[UUID | None, Depends(get_discovery_viewer)],
) -> DiscoveryCellResponse:
    check_viewer_filters(viewer_id, body.filters.viewer_id, body.filters.friends_of)
    response.headers["Cache-Control"] = "private, no-store"
    return await service.cell(body, viewer_id)


@router.post(
    "/discovery", summary="Единая географическая выдача карты и ленты.",
    openapi_extra={"security": [{}]},
)
async def discovery(
        body: DiscoveryRequest,
        response: Response,
        service: Annotated[EventDiscoveryService, Depends(get_discovery_service)],
        viewer_id: Annotated[UUID | None, Depends(get_discovery_viewer)],
) -> DiscoveryResponse:
    check_viewer_filters(viewer_id, body.filters.viewer_id, body.filters.friends_of)
    response.headers["Cache-Control"] = "private, no-store"
    return await service.discover(body, viewer_id)
