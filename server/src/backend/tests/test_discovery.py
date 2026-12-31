"""Discovery invariants independent of infrastructure and provider availability."""

import asyncio
import math
import random
from collections import defaultdict
from datetime import UTC, datetime
from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import UUID, uuid4

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError

from dvizh_backend.api.dependencies import get_discovery_service, get_discovery_viewer
from dvizh_backend.api.routers.discovery import router
from dvizh_backend.api.schemas.discovery import (
    MAP_POINT_LIMIT,
    DiscoveryBootstrapResponse,
    DiscoveryCellRequest,
    DiscoveryFeed,
    DiscoveryPoint,
    DiscoveryPointsRequest,
    DiscoveryRequest,
    DiscoveryResponse,
    MapViewport,
)
from dvizh_backend.api.schemas.event import EventDTO, LocationDTO
from dvizh_backend.config import Settings
from dvizh_backend.database.services.event_sorting import SortKey
from dvizh_backend.services import discovery_service, discovery_tokens
from dvizh_backend.services.discovery_service import EventDiscoveryService
from dvizh_backend.services.discovery_tokens import DiscoveryContextError, DiscoveryTokens
from dvizh_backend.services.map_clustering import MAX_MARKERS, cell_for, cluster_map


class PointRepository:
    """In-memory equivalent of spatial grouping, including the DB's overflow probe."""

    def __init__(self, points):
        self.points = points

    async def groups(self, level, cell=None):
        buckets = defaultdict(list)
        for index, (longitude, latitude) in enumerate(self.points):
            if cell is not None and cell_for(longitude, latitude, cell[0]) != tuple(cell[1:]):
                continue
            buckets[cell_for(longitude, latitude, level)].append((index, longitude, latitude))
        result = []
        for (x, y), members in sorted(buckets.items())[:31]:
            longitudes = [point[1] for point in members]
            latitudes = [point[2] for point in members]
            result.append({
                "level": level, "x": x, "y": y, "count": len(members),
                "event_id": str(UUID(int=members[0][0] + 1)),
                "longitude": math.degrees(math.atan2(
                    sum(math.sin(math.radians(value)) for value in longitudes),
                    sum(math.cos(math.radians(value)) for value in longitudes),
                )),
                "latitude": sum(latitudes) / len(latitudes),
                "west": min(longitudes), "east": max(longitudes),
                "south": min(latitudes), "north": max(latitudes),
            })
        return result


def distribution(kind):
    rng = random.Random(410)
    if kind == "world":
        return [(rng.uniform(-180, 180), rng.uniform(-85, 85)) for _ in range(2000)]
    if kind == "dense":
        return [(30.3 + rng.random() / 50, 59.9 + rng.random() / 50) for _ in range(2000)]
    if kind == "skewed":
        return distribution("dense") + [(value, value / 4) for value in range(-170, 171, 10)]
    return [(139.65, 35.67)] * 2000


@pytest.mark.parametrize("kind", ["world", "dense", "skewed", "same-point"])
@pytest.mark.parametrize("zoom", [0, 5.75, 13, 24])
def test_clusters_bound_marker_count_and_partition_every_event(kind, zoom):
    points = distribution(kind)
    result = asyncio.run(cluster_map(PointRepository(points), zoom))
    assert 0 < len(result) <= MAX_MARKERS
    assert sum(group["count"] for group in result) == len(points)
    for longitude, latitude in points:
        matching = [group for group in result if cell_for(
            longitude, latitude, group["level"]
        ) == (group["x"], group["y"])]
        assert len(matching) == 1, "Every eligible event must belong to exactly one visible object"
    assert result == asyncio.run(cluster_map(PointRepository(points), zoom))


def test_identical_location_stays_one_cluster_at_maximum_zoom():
    groups = asyncio.run(cluster_map(PointRepository([(30.0, 60.0)] * 100), 24))
    assert len(groups) == 1
    assert groups[0]["count"] == 100
    assert groups[0]["longitude"] == pytest.approx(30)
    assert groups[0]["latitude"] == 60
    assert asyncio.run(cluster_map(PointRepository([]), 24)) == []


@pytest.mark.parametrize("longitude,latitude", [(-180, -90), (180, 90), (-180, 90), (180, -90)])
def test_cell_coordinates_remain_in_world_at_poles_and_dateline(longitude, latitude):
    for level in [0, 1, 12, 24]:
        x, y = cell_for(longitude, latitude, level)
        assert 0 <= x < 2 ** level
        assert 0 <= y < 2 ** level


def test_tokens_bind_purpose_key_expiry_and_payload(monkeypatch):
    now = [1000]
    monkeypatch.setattr(discovery_tokens.time, "time", lambda: now[0])
    signer = DiscoveryTokens("unit-test-discovery-key", ttl=60)
    data = {"cell": [12, 123, 456], "filters": "criteria-hash"}
    token = signer.encode("cluster", data)
    assert signer.decode("cluster", token) == data
    encoded, signature = token.split(".")
    altered = ("A" if encoded[0] != "A" else "B") + encoded[1:] + "." + signature
    for purpose, value, verifier in [
        ("cursor", token, signer),
        ("cluster", altered, signer),
        ("cluster", token, DiscoveryTokens("another-key")),
        ("cluster", "not-a-token", signer),
    ]:
        with pytest.raises(DiscoveryContextError):
            verifier.decode(purpose, value)
    now[0] += 60
    with pytest.raises(DiscoveryContextError):
        signer.decode("cluster", token)


def viewport(longitude=30, latitude=60):
    return MapViewport(
        west=longitude - 1, east=longitude + 1, south=latitude - 1, north=latitude + 1,
        zoom=12, center={"longitude": longitude, "latitude": latitude},
    )


def test_local_map_points_share_rank_and_only_present_complete_areas(monkeypatch):
    first, second = uuid4(), uuid4()
    ordered_rows = [{"occurrence_id": first}, {"occurrence_id": second}]
    feed = AsyncMock(side_effect=[(ordered_rows, 2, False), ([], 201, True)])
    repository = SimpleNamespace(feed=feed)
    monkeypatch.setattr(discovery_service, "DiscoveryRepository", lambda *_: repository)
    settings = Settings(_env_file=None, discovery_token_secret="discovery-unit-test-" * 3)
    service = EventDiscoveryService(AsyncMock(), settings)
    events = [
        EventDTO.model_construct(
            occurrence_id=first,
            location=LocationDTO(latitude=60, longitude=30),
            tags=[
                SimpleNamespace(is_active=False, category=SimpleNamespace(color="#AAAAAA")),
                SimpleNamespace(is_active=True, category=SimpleNamespace(color="#3366FF")),
            ],
        ),
        EventDTO.model_construct(
            occurrence_id=second,
            location=LocationDTO(latitude=60, longitude=31),
            tags=[],
        ),
    ]
    present = AsyncMock(return_value=events)
    monkeypatch.setattr(service, "_events", present)
    request = DiscoveryPointsRequest(
        viewport=viewport(), sort="distance", origin={"latitude": 61, "longitude": 31}
    )

    async def scenario():
        complete = await service.points(request, None)
        assert complete.complete
        assert [point.event.occurrence_id for point in complete.items] == [first, second]
        assert [point.border_color for point in complete.items] == ["#AAAAAA", None]
        assert all(point.shape == "circle" for point in complete.items)
        feed.assert_awaited_once_with(
            "distance", request.origin, MAP_POINT_LIMIT, include_total=False,
        )
        present.assert_awaited_once_with([first, second], None)
        dense = await service.points(request, None)
        assert not dense.complete
        assert dense.items == []
        present.assert_awaited_once()

    asyncio.run(scenario())


def test_cell_pages_validate_independently_and_keep_cursor_context(monkeypatch):
    first, second = uuid4(), uuid4()
    ranked_first = {
        "is_past": False, "occurrence_id": first,
        "rank": [-2, first.hex], "after": [2, str(first)],
    }
    ranked_second = {
        "is_past": True, "occurrence_id": second,
        "rank": [-1, second.hex], "after": [1, str(second)],
    }
    repository = SimpleNamespace(
        ranking={"origin": [60, 30]},
        feed=AsyncMock(side_effect=[
            ([ranked_first], None, True),
            ([ranked_second], None, False),
            ([ranked_first], None, True),
            ([ranked_second], None, False),
            ([ranked_second], None, False),
        ]),
    )
    monkeypatch.setattr(discovery_service, "DiscoveryRepository", lambda *_: repository)
    settings = Settings(_env_file=None, discovery_token_secret="discovery-unit-test-" * 3)
    service = EventDiscoveryService(AsyncMock(), settings)

    async def points(ids, _viewer):
        return [
            DiscoveryPoint(
                longitude=30,
                latitude=60,
                event=EventDTO.model_construct(id=key, occurrence_id=key, title="Event"),
            )
            for key in ids
        ]

    monkeypatch.setattr(service, "_points", points)

    async def scenario():
        body = DiscoveryCellRequest(viewport=viewport(), sort="distance")
        page1 = await service.cell(body, None)
        assert not page1.unchanged
        assert page1.items[0].rank == ranked_first["rank"]
        assert page1.next_cursor is not None
        page2 = await service.cell(body.model_copy(update={"cursor": page1.next_cursor}), None)
        assert not page1.items[0].is_past and page2.items[0].is_past
        assert page2.next_cursor is None
        assert page2.revision != page1.revision

        recheck1 = await service.cell(body.model_copy(update={"revision": page1.revision}), None)
        assert recheck1.unchanged and recheck1.items == []
        assert recheck1.next_cursor is not None
        page2_request = body.model_copy(update={
            "cursor": recheck1.next_cursor, "revision": page2.revision,
        })
        recheck2 = await service.cell(page2_request, None)
        assert recheck2.unchanged and recheck2.items == []
        assert recheck2.next_cursor is None
        (_, _, _, after), options = repository.feed.await_args
        assert after == ranked_first["after"]
        assert options == {
            "ranking": repository.ranking, "include_total": False, "include_map_rank": True,
        }
        with pytest.raises(DiscoveryContextError):
            await service.cell(page2_request.model_copy(update={"viewport": viewport(31)}), None)

        ranked_second["rank"] = [-1.5, second.hex]
        changed = await service.cell(page2_request, None)
        assert not changed.unchanged
        assert changed.revision != page2.revision
        assert changed.items[0].event.id == second

    asyncio.run(scenario())


def test_rank_wire_keys_preserve_type_order_and_descending_timestamps():
    ascending = SortKey(None, "text")
    descending = SortKey(None, "datetime", descending=True)
    assert ascending.map_rank("a") < ascending.map_rank("aя")
    assert ascending.map_rank("я") < ascending.map_rank("😀")
    assert descending.map_rank(datetime(2026, 12, 3, 12, tzinfo=UTC)) < descending.map_rank(
        datetime(2026, 12, 3, 11, tzinfo=UTC)
    )
    assert descending.map_rank(None) is None


def test_selection_freezes_feed_scope_but_map_follows_current_viewport(monkeypatch):
    repositories = []

    class Repository:
        def __init__(self, session, filters, as_of, scope):
            self.scope = scope
            self.filters = filters
            self.as_of = as_of
            self.feed = AsyncMock(return_value=([], 2, False))
            repositories.append(self)

    marker = {
        "level": 0, "x": 0, "y": 0, "count": 2, "event_id": str(uuid4()),
        "longitude": 30.0, "latitude": 60.0,
        "west": 30.0, "east": 30.0, "south": 60.0, "north": 60.0,
    }
    monkeypatch.setattr(discovery_service, "DiscoveryRepository", Repository)
    monkeypatch.setattr(discovery_service, "cluster_map", AsyncMock(return_value=[marker]))
    settings = Settings(_env_file=None, discovery_token_secret="discovery-unit-test-" * 3)
    service = EventDiscoveryService(AsyncMock(), settings)

    async def scenario():
        first_view = viewport()
        first = await service.discover(DiscoveryRequest(viewport=first_view), None)
        token = first.map.items[0].selection_token
        assert token
        repositories.clear()
        current_view = viewport(80, 30)
        selected = await service.discover(
            DiscoveryRequest(viewport=current_view, selection_token=token), None,
        )
        feed_repository, map_repository = repositories
        assert feed_repository.scope == first_view
        assert feed_repository.feed.call_args.args[1] == first_view.center
        assert feed_repository.feed.call_args.args[-1] == [0, 0, 0]
        assert map_repository.scope == current_view
        assert selected.as_of == first.as_of
        assert selected.feed.total_events == 2
        with pytest.raises(DiscoveryContextError):
            await service.discover(DiscoveryRequest(
                viewport=current_view, selection_token=token, filters={"q": "different"},
            ), None)
        invalid_cursor = service.tokens.encode("cursor", {
            "context": "another-query", "as_of": datetime.now(UTC).isoformat(), "after": [],
        })
        with pytest.raises(DiscoveryContextError):
            await service.discover(
                DiscoveryRequest(viewport=first_view, cursor=invalid_cursor), None,
            )

    asyncio.run(scenario())


@pytest.mark.parametrize("field", ["viewer_id", "friends_of"])
@pytest.mark.parametrize("viewer, status", [(None, 401), (uuid4(), 403)])
def test_discovery_never_accepts_a_spoofed_actor(field, viewer, status):
    app = FastAPI()
    app.include_router(router)
    service = SimpleNamespace(discover=AsyncMock())
    app.dependency_overrides[get_discovery_service] = lambda: service
    app.dependency_overrides[get_discovery_viewer] = lambda: viewer
    with TestClient(app) as http:
        response = http.post("/api/events/discovery", json={"filters": {field: str(uuid4())}})
    assert response.status_code == status
    service.discover.assert_not_awaited()


def test_discovery_sets_private_no_store_for_a_valid_read():
    app = FastAPI()
    app.include_router(router)
    response = DiscoveryResponse(
        as_of=datetime.now(UTC), feed=DiscoveryFeed(items=[], total_events=0),
    )
    service = SimpleNamespace(discover=AsyncMock(return_value=response))
    app.dependency_overrides[get_discovery_service] = lambda: service
    app.dependency_overrides[get_discovery_viewer] = lambda: None
    with TestClient(app) as http:
        result = http.post("/api/events/discovery", json={})
    assert result.status_code == 200
    assert result.headers["cache-control"] == "private, no-store"
    assert result.json()["feed"] == {"items": [], "total_events": 0, "next_cursor": None}


def test_bootstrap_validates_origin_and_actors_without_accepting_a_viewport():
    app = FastAPI()
    app.include_router(router)
    service = SimpleNamespace(bootstrap=AsyncMock(
        return_value=DiscoveryBootstrapResponse(nearest=None),
    ))
    app.dependency_overrides[get_discovery_service] = lambda: service
    app.dependency_overrides[get_discovery_viewer] = lambda: None
    body = {"origin": {"longitude": 30, "latitude": 60}, "filters": {"q": "#поход"}}
    with TestClient(app) as http:
        response = http.post("/api/events/discovery/bootstrap", json=body)
        assert response.status_code == 200
        assert response.json() == {"nearest": None}
        assert response.headers["cache-control"] == "private, no-store"
        assert service.bootstrap.call_args.args[0].filters.q == "#поход"
        for field in ("viewer_id", "friends_of"):
            response = http.post("/api/events/discovery/bootstrap", json={
                **body, "filters": {field: str(uuid4())},
            })
            assert response.status_code == 401
        for invalid in ({}, {**body, "viewport": {}}, {"origin": {"latitude": 91, "longitude": 0}}):
            assert http.post("/api/events/discovery/bootstrap", json=invalid).status_code == 422
        assert service.bootstrap.await_count == 1


@pytest.mark.parametrize("bad", [
    {"west": 0, "east": 0, "south": 0, "north": 1},
    {"west": 0, "east": 1, "south": 0, "north": 0},
    {"west": -181, "east": 1, "south": 0, "north": 1},
    {"west": 0, "east": 1, "south": float("nan"), "north": 1},
])
def test_viewport_rejects_degenerate_and_non_finite_areas(bad):
    with pytest.raises(ValidationError):
        MapViewport(**bad, zoom=10, center={"longitude": 0, "latitude": 0})
