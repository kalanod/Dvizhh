"""Single application pipeline for map aggregates and paginated event cards."""

from datetime import UTC, datetime
from uuid import UUID

from sqlalchemy.ext.asyncio import AsyncSession

from dvizh_backend.api.schemas.discovery import (
    MAP_POINT_LIMIT,
    DiscoveryAnchor,
    DiscoveryBootstrapRequest,
    DiscoveryBootstrapResponse,
    DiscoveryCellPoint,
    DiscoveryCellRequest,
    DiscoveryCellResponse,
    DiscoveryFeed,
    DiscoveryMap,
    DiscoveryPoint,
    DiscoveryPointsRequest,
    DiscoveryPointsResponse,
    DiscoveryRequest,
    DiscoveryResponse,
    MapBounds,
    MapItem,
    MapPoint,
    MapViewport,
)
from dvizh_backend.api.schemas.event import EventDTO
from dvizh_backend.config import Settings
from dvizh_backend.database.models.enums import MapMarkerPriority
from dvizh_backend.database.services.discovery import DiscoveryRepository
from dvizh_backend.database.services.event_queries import EventQueryService
from dvizh_backend.database.services.exceptions import EventSortError
from dvizh_backend.services.discovery_tokens import (
    DiscoveryContextError,
    DiscoveryTokens,
    fingerprint,
)
from dvizh_backend.services.event_presenter import EventPresenter
from dvizh_backend.services.map_clustering import cluster_map
from dvizh_backend.services.place_geocoding import ProfileCityGeocoder
from dvizh_backend.services.user_service import UserService


class EventDiscoveryService:
    def __init__(
            self,
            session: AsyncSession,
            settings: Settings,
            cities: ProfileCityGeocoder | None = None,
    ):
        self.cities = cities or ProfileCityGeocoder.from_settings(settings)
        self.session = session
        self.tokens = DiscoveryTokens(
            settings.discovery_token_secret, settings.discovery_token_ttl_seconds
        )
        self.queries = EventQueryService(session)
        self.presenter = EventPresenter(self.queries)

    async def bootstrap(
            self, request: DiscoveryBootstrapRequest, viewer_id: UUID | None,
    ) -> DiscoveryBootstrapResponse:
        if viewer_id:
            await UserService(self.session).get_profile(viewer_id)
        filters = request.filters.model_copy(
            update={"q": request.filters.q.strip(), "viewer_id": viewer_id}
        )
        repository = DiscoveryRepository(self.session, filters, datetime.now(UTC), None)
        nearest = await repository.nearest(request.origin)
        anchor = DiscoveryAnchor(
            event_id=nearest["event_id"],
            point=MapPoint(latitude=nearest["latitude"], longitude=nearest["longitude"]),
        ) if nearest else None
        return DiscoveryBootstrapResponse(nearest=anchor)

    async def _events(self, occurrence_ids: list[UUID], viewer_id: UUID | None) -> list[EventDTO]:
        cards = await self.queries.get_occurrences(occurrence_ids)
        by_occurrence = {card.occurrence.id: card for card in cards}
        return await self.presenter.to_dtos(
            [by_occurrence[key] for key in occurrence_ids], viewer_id=viewer_id,
        )

    async def points(
            self, request: DiscoveryPointsRequest, viewer_id: UUID | None,
    ) -> DiscoveryPointsResponse:
        if viewer_id is not None:
            await UserService(self.session).get_profile(viewer_id)
        filters = request.filters.model_copy(
            update={"q": request.filters.q.strip(), "viewer_id": viewer_id}
        )
        repository = DiscoveryRepository(self.session, filters, datetime.now(UTC), request.viewport)
        center = request.origin if request.sort == "distance" else None
        rows, _, has_more = await repository.feed(
            request.sort, center or request.viewport.center, MAP_POINT_LIMIT,
            include_total=False,
        )
        if has_more:
            return DiscoveryPointsResponse(items=[], complete=False)
        points = await self._points([row["occurrence_id"] for row in rows], viewer_id)
        return DiscoveryPointsResponse(items=points, complete=True)

    async def _points(
            self, occurrence_ids: list[UUID], viewer_id: UUID | None,
    ) -> list[DiscoveryPoint]:
        events = await self._events(occurrence_ids, viewer_id)
        items = []
        for event in events:
            location = event.location
            if location is None or location.latitude is None or location.longitude is None:
                continue
            category = event.tags[0].category if event.tags else None
            items.append(
                DiscoveryPoint(
                    event=event,
                    latitude=float(location.latitude),
                    longitude=float(location.longitude),
                    border_color=category.color if category else None,
                )
            )
        return items

    async def cell(
            self, request: DiscoveryCellRequest, viewer_id: UUID | None,
    ) -> DiscoveryCellResponse:
        if viewer_id is not None:
            await UserService(self.session).get_profile(viewer_id)
        filters = request.filters.model_copy(
            update={"q": request.filters.q.strip(), "viewer_id": viewer_id}
        )
        context = fingerprint(
            {
                "filters": filters.model_dump(mode="json"),
                "viewport": request.viewport.model_dump(mode="json"),
                "sort": request.sort,
                "origin": request.origin.model_dump(mode="json") if request.origin else None,
                "ordering_version": 1,
            }
        )
        as_of = datetime.now(UTC)
        after = ranking = None
        if request.cursor is not None:
            cursor = self.tokens.decode("cell", request.cursor)
            if cursor.get("context") != context:
                raise DiscoveryContextError("Порядок или область ячейки изменились.")
            as_of = datetime.fromisoformat(cursor["as_of"])
            after, ranking = cursor["after"], cursor["ranking"]
        repository = DiscoveryRepository(self.session, filters, as_of, request.viewport)
        center = request.origin if request.sort == "distance" else None
        try:
            rows, _, has_more = await repository.feed(
                request.sort, center or request.viewport.center, MAP_POINT_LIMIT,
                after, ranking=ranking, include_total=False, include_map_rank=True,
            )
        except EventSortError as error:
            if request.cursor is not None:
                raise DiscoveryContextError(str(error)) from error
            raise
        by_occurrence = {row["occurrence_id"]: row for row in rows}
        points = await self._points(list(by_occurrence), viewer_id)
        items = [
            DiscoveryCellPoint(
                event=point.event,
                latitude=point.latitude,
                longitude=point.longitude,
                border_color=point.border_color,
                shape=point.shape,
                rank=by_occurrence[point.event.occurrence_id]["rank"],
                is_past=by_occurrence[point.event.occurrence_id]["is_past"],
            )
            for point in points
        ]
        revision = fingerprint([item.model_dump(mode="json") for item in items])
        next_cursor = None
        if has_more:
            next_cursor = self.tokens.encode(
                "cell",
                {
                    "context": context,
                    "as_of": as_of.isoformat(),
                    "after": rows[-1]["after"],
                    "ranking": repository.ranking,
                },
            )
        unchanged = request.revision == revision
        return DiscoveryCellResponse(
            items=[] if unchanged else items,
            revision=revision,
            unchanged=unchanged,
            next_cursor=next_cursor,
        )

    async def discover(
            self,
            request: DiscoveryRequest,
            viewer_id: UUID | None,
    ) -> DiscoveryResponse:
        filters = request.filters.model_copy(
            update={"q": request.filters.q.strip(), "viewer_id": viewer_id}
        )
        profile = await UserService(self.session).get_profile(viewer_id) if viewer_id else None
        filter_key = fingerprint(filters.model_dump(mode="json"))
        as_of = datetime.now(UTC)
        scope = request.viewport
        cell = None
        if request.selection_token:
            selection = self.tokens.decode("cluster", request.selection_token)
            if selection.get("filters") != filter_key:
                raise DiscoveryContextError("Фильтры изменились. Выберите группу заново.")
            scope = MapViewport.model_validate(selection["viewport"])
            cell = selection["cell"]
            as_of = datetime.fromisoformat(selection["as_of"])
        context_key = fingerprint(
            {
                "filters": filter_key,
                "scope": scope.model_dump(mode="json") if scope else None,
                "cell": cell,
                "sort": request.sort,
                "origin": request.origin.model_dump(mode="json") if request.origin else None,
                "ordering_version": 2,
            }
        )
        after = None
        ranking = None
        if request.cursor:
            cursor = self.tokens.decode("cursor", request.cursor)
            if cursor.get("context") != context_key:
                raise DiscoveryContextError("Порядок или область выдачи изменились.")
            as_of = datetime.fromisoformat(cursor["as_of"])
            after = cursor["after"]
            ranking = cursor["ranking"]
        feed_repository = DiscoveryRepository(self.session, filters, as_of, scope)
        center = scope.center if scope else request.origin
        if (
                request.sort == "distance"
                and center is None
                and ranking is None
                and profile
                and profile.city
        ):
            city = await self.cities.coordinates(profile.city)
            if city:
                center = MapPoint(latitude=city[0].latitude, longitude=city[0].longitude)
        try:
            rows, total, has_more = await feed_repository.feed(
                request.sort,
                center,
                request.limit,
                after,
                cell,
                ranking=ranking,
            )
        except EventSortError as error:
            if request.cursor:
                raise DiscoveryContextError(str(error)) from error
            raise
        items = await self._events([row["occurrence_id"] for row in rows], viewer_id)
        next_cursor = None
        if has_more and rows:
            last = rows[-1]
            next_cursor = self.tokens.encode(
                "cursor",
                {
                    "context": context_key,
                    "as_of": as_of.isoformat(),
                    "after": last["after"],
                    "ranking": feed_repository.ranking,
                },
            )
        map_result = None
        if request.include_map and request.viewport is not None:
            map_repository = DiscoveryRepository(self.session, filters, as_of, request.viewport)
            groups = await cluster_map(map_repository, request.viewport.zoom)
            markers = []
            for group in groups:
                node = [group["level"], int(group["x"]), int(group["y"])]
                count = int(group["count"])
                token = None
                if count > 1:
                    token = self.tokens.encode(
                        "cluster",
                        {
                            "filters": filter_key,
                            "viewport": request.viewport.model_dump(mode="json"),
                            "cell": node,
                            "as_of": as_of.isoformat(),
                        },
                    )
                markers.append(
                    MapItem(
                        id=f"cell:{node[0]}:{node[1]}:{node[2]}",
                        type="event" if count == 1 else "cluster",
                        count=count,
                        state=MapMarkerPriority(group.get("marker_priority", 0)).name.lower(),
                        title=group.get("title") if count == 1 else None,
                        latitude=float(group["latitude"]),
                        longitude=float(group["longitude"]),
                        event_id=UUID(group["event_id"]) if count == 1 else None,
                        selection_token=token,
                        bounds=MapBounds(
                            **{key: float(group[key]) for key in ["west", "south", "east", "north"]}
                        ),
                    )
                )
            map_result = DiscoveryMap(
                items=markers, total_events=sum(item.count for item in markers)
            )
        return DiscoveryResponse(
            as_of=as_of,
            map=map_result,
            feed=DiscoveryFeed(items=items, total_events=total, next_cursor=next_cursor),
        )
