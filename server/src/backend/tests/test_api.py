import asyncio
import pytest
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal
from pydantic import ValidationError
from sqlalchemy.dialects import postgresql
from unittest.mock import AsyncMock, MagicMock
from uuid import UUID

from dvizh_backend.api.errors import STATUS_BY_ERROR
from dvizh_backend.api.schemas.event import (
    CreateEventDTO,
    EventPersonalStateDTO,
    LocationDTO,
    UpdateEventDTO,
)
from dvizh_backend.api.schemas.tag import CategoryDTO, EventTagDTO
from dvizh_backend.api.schemas.user import UserCreate
from dvizh_backend.database.models import Event, EventOccurrence, Profile
from dvizh_backend.database.models.enums import (
    EventFormat,
    EventParticipationType,
    EventPriceType,
    EventStatus,
    ParticipationStatus,
    ProfileStatus,
)
from dvizh_backend.database.services.event_queries import EventQueryService, EventRow
from dvizh_backend.database.services.exceptions import EntityNotFoundError
from dvizh_backend.main import app
from dvizh_backend.services.errors import UserNotFoundError
from dvizh_backend.services.event_service import EventService

USER_ID = UUID("00000000-0000-0000-0000-000000000001")
EVENT_ID = UUID("00000000-0000-0000-0000-00000000000a")
OCCURRENCE_ID = UUID("00000000-0000-0000-0000-00000000000b")
STARTS_AT = datetime(2026, 10, 3, 18, 0, tzinfo=UTC)
LOCATION = {"name": "Антикафе", "latitude": "59.9343", "longitude": "30.3351"}


def test_openapi_lists_endpoints() -> None:
    paths = app.openapi()["paths"]

    assert "/api/events" in paths
    assert "/api/events/participation-types" in paths
    assert "/api/events/{event_id}/participants" in paths
    assert "/api/users/{user_id}/friends/{friend_id}" in paths
    assert "/api/users/{user_id}/calendar" in paths


@pytest.mark.parametrize("event_format", ["OFFLINE", "HYBRID"])
def test_event_accepts_address_without_coordinates(event_format: str) -> None:
    event = CreateEventDTO(
        organizer_id=USER_ID,
        title="Meeting",
        starts_at=STARTS_AT,
        format=event_format,
        online_url="https://example.org/live" if event_format == "HYBRID" else None,
        location={"address_line": "Main street, 10"},
    )
    assert event.location.address_line == "Main street, 10"
    assert event.location.latitude is None
    assert event.location.longitude is None


@pytest.mark.parametrize(
    "location",
    [{}, {"address_line": "   "}, {"address_line": "Street", "latitude": "55"}],
)
def test_empty_locations_and_unpaired_coordinates_are_rejected(location: dict) -> None:
    with pytest.raises(ValidationError):
        LocationDTO(**location)


def test_every_domain_error_has_http_status() -> None:
    assert STATUS_BY_ERROR[EntityNotFoundError] == 404
    assert set(STATUS_BY_ERROR) <= set(app.exception_handlers)


def test_event_end_before_start_is_rejected() -> None:
    with pytest.raises(ValidationError):
        UpdateEventDTO(
            title="Поход",
            starts_at=STARTS_AT,
            ends_at=STARTS_AT - timedelta(hours=1),
            location=LOCATION,
        )


def test_event_format_requires_matching_place_and_link() -> None:
    with pytest.raises(ValidationError):
        UpdateEventDTO(title="Поход", starts_at=STARTS_AT)
    with pytest.raises(ValidationError):
        UpdateEventDTO(title="Стрим", starts_at=STARTS_AT, format="ONLINE", location=LOCATION)

    online = UpdateEventDTO(
        title="Стрим", starts_at=STARTS_AT, format="ONLINE", online_url="https://example.com"
    )
    assert online.event_columns()["format"] == EventFormat.ONLINE


def test_event_columns_are_normalized() -> None:
    event = UpdateEventDTO(
        title="  Настолки ",
        starts_at=STARTS_AT,
        tag_ids=[EVENT_ID],
        location=LOCATION,
    )

    columns = event.event_columns()

    assert columns["title"] == "Настолки"
    assert event.tag_ids == [EVENT_ID]
    assert columns["price_type"] == EventPriceType.FREE
    assert columns["price"] == Decimal("0")

    paid = UpdateEventDTO(
        title="Концерт", starts_at=STARTS_AT, price="500.50", location=LOCATION
    ).event_columns()
    assert paid["price_type"] == EventPriceType.PAID
    assert paid["price"] == Decimal("500.50")


@pytest.mark.parametrize(
    "fields",
    [
        {"price": None}, {"price": "-0.01"}, {"price": "1.001"}, {"price": "100000000.01"},
        {"price_min": 1}, {"price_max": 1}, {"currency": "RUB"},
    ],
)
def test_event_rejects_invalid_price_and_legacy_fields(fields: dict) -> None:
    with pytest.raises(ValidationError):
        UpdateEventDTO(title="Концерт", starts_at=STARTS_AT, location=LOCATION, **fields)


@pytest.mark.parametrize(
    "fields",
    [
        {"visibility": "PUBLIC"},
        {"join_policy": "OPEN"},
        {"registration_url": "https://example.org/register"},
        {"participation_type": "EXTERNAL"},
        {"participation_type": "UNLISTED"},
    ],
)
def test_event_rejects_legacy_participation_fields_and_modes(fields: dict) -> None:
    with pytest.raises(ValidationError):
        UpdateEventDTO(title="Концерт", starts_at=STARTS_AT, location=LOCATION, **fields)


def test_feed_query_compiles_for_postgres_with_all_filters() -> None:
    async def scenario() -> str:
        session = AsyncMock()
        session.execute.return_value = []
        await EventQueryService(session).list_public(
            text_query="настолки",
            tag_id=EVENT_ID,
            date_from=date(2026, 10, 1),
            date_to=date(2026, 10, 31),
            free_only=True,
            available_only=True,
            friends_of=USER_ID,
        )
        statement = session.execute.await_args.args[0]
        return str(statement.compile(dialect=postgresql.dialect()))

    sql = asyncio.run(scenario())

    assert "websearch_to_tsquery" in sql
    assert "friendships" in sql
    assert "events.deleted_at IS NULL" in sql
    # Сначала события, на которые идут друзья, затем по новизне.
    assert sql.index("DESC") < sql.index("events.published_at DESC")


@pytest.mark.parametrize("hashtag", ["#испанские_слизни", "#Music2026", "#東京_2"])
def test_hashtag_feed_search_uses_boundaries_in_title_and_keeps_visibility(hashtag: str) -> None:
    async def scenario():
        session = AsyncMock()
        session.execute.return_value = []
        await EventQueryService(session).list_public(text_query=f"  {hashtag}  ")
        return session.execute.await_args.args[0].compile(dialect=postgresql.dialect())

    compiled = asyncio.run(scenario())
    sql = str(compiled)
    assert "events.title ~*" in sql
    assert "websearch_to_tsquery" not in sql
    assert f"(^|[^[:alnum:]_#]){hashtag}($|[^[:alnum:]_])" in compiled.params.values()
    assert "events.deleted_at IS NULL" in sql
    assert EventStatus.PUBLISHED in compiled.params.values()
    assert (EventParticipationType.OPEN, EventParticipationType.REQUEST) in (
        tuple(value) for value in compiled.params.values() if isinstance(value, (list, tuple))
    )


def make_event_service() -> EventService:
    service = EventService(AsyncMock())
    now = datetime.now(UTC)
    profile = Profile(
        id=USER_ID, username="first", display_name="First", status=ProfileStatus.ACTIVE
    )
    event = Event(
        id=EVENT_ID,
        slug="nastolki",
        title="Настолки",
        description="",
        format=EventFormat.ONLINE,
        online_url="https://example.com",
        price_type=EventPriceType.FREE,
        price=Decimal("0"),
        status=EventStatus.PUBLISHED,
        participation_type=EventParticipationType.OPEN,
        organizer_user_id=USER_ID,
        published_at=now,
        created_at=now,
    )
    occurrence = EventOccurrence(
        id=OCCURRENCE_ID,
        event_id=EVENT_ID,
        starts_at=STARTS_AT,
        timezone="Europe/Moscow",
        is_all_day=False,
    )
    service.profiles.get_by_id = AsyncMock(return_value=profile)
    service.queries.get_primary = AsyncMock(return_value=EventRow(event, occurrence, 3))
    service.queries.event_tags = AsyncMock(
        return_value={
            EVENT_ID: [
                EventTagDTO(
                    id=EVENT_ID,
                    slug="games",
                    name="Игры",
                    is_active=True,
                    category=CategoryDTO(id=USER_ID, name="Игры", color="#123456", sort_order=0),
                )
            ]
        }
    )
    service.queries.event_managers = AsyncMock(return_value=[
        profile, Profile(id=OCCURRENCE_ID, username="second", display_name="Second"),
    ])
    service.queries.locations = AsyncMock(return_value={})
    service.queries.profiles = AsyncMock(return_value={USER_ID: profile})
    service.queries.covers = AsyncMock(return_value={})
    service.queries.personal_states = AsyncMock(return_value={})
    return service


def test_event_is_assembled_from_event_occurrence_and_lookups() -> None:
    async def scenario() -> None:
        event = await make_event_service().get_event(EVENT_ID)

        assert event.occurrence_id == OCCURRENCE_ID
        assert event.starts_at == STARTS_AT
        assert event.tags[0].name == "Игры"
        assert event.participants_count == 3
        assert event.organizer is not None
        assert event.organizer.username == "first"
        assert [user.username for user in event.co_organizers] == ["second"]
        assert event.location is None
        assert event.price == Decimal("0")
        assert event.currency == "RUB"

    asyncio.run(scenario())


def test_personal_state_changes_do_not_create_event_update_notifications() -> None:
    async def scenario() -> None:
        service = make_event_service()
        before = await service.get_event(EVENT_ID)
        after = before.model_copy(
            update={"personal_state": EventPersonalStateDTO(is_favorite=True)}
        )
        row = await service._require_row(EVENT_ID)
        service.get_event = AsyncMock(side_effect=[before, after])
        service.events._get_locked = AsyncMock(return_value=row.event)
        service.events._require_manager = AsyncMock()
        service.events.update = AsyncMock()
        service._save_location = AsyncMock(return_value=None)
        service.queries.validate_tags = AsyncMock(return_value=[])
        service.queries.replace_tags = AsyncMock()
        service.notifications.event_changed = AsyncMock()
        data = UpdateEventDTO(
            title=before.title,
            starts_at=before.starts_at,
            format="ONLINE",
            online_url=before.online_url,
        )

        result = await service.update_event(EVENT_ID, data, USER_ID)

        assert result.personal_state is not None and result.personal_state.is_favorite
        service.events.update.assert_awaited_once()
        service.notifications.event_changed.assert_not_awaited()

    asyncio.run(scenario())


def test_create_event_publishes_it_with_one_occurrence() -> None:
    async def scenario() -> None:
        service = make_event_service()
        service.queries.validate_tags = AsyncMock(return_value=[])
        service.events.create_with_occurrence = AsyncMock()
        data = CreateEventDTO(
            title="Настолки",
            starts_at=STARTS_AT,
            format="ONLINE",
            online_url="https://example.com",
            organizer_id=USER_ID,
        )

        await service.create_event(data)

        event, occurrence = service.events.create_with_occurrence.await_args.args
        assert event.status == EventStatus.PUBLISHED
        assert event.published_at is not None
        assert event.organizer_user_id == USER_ID
        assert event.slug.startswith("настолки-")
        assert occurrence.starts_at == STARTS_AT

    asyncio.run(scenario())


def test_join_goes_through_the_event_occurrence() -> None:
    async def scenario() -> None:
        service = make_event_service()
        service.participations.join = AsyncMock(
            return_value=MagicMock(status=ParticipationStatus.GOING)
        )

        participant = await service.join(EVENT_ID, USER_ID)

        service.participations.join.assert_awaited_once_with(OCCURRENCE_ID, USER_ID)
        assert participant.status == ParticipationStatus.GOING
        assert participant.user.id == USER_ID

        service.profiles.get_by_id.return_value = None
        with pytest.raises(UserNotFoundError):
            await service.join(EVENT_ID, USER_ID)

    asyncio.run(scenario())


def test_missing_event_is_reported_before_any_write() -> None:
    async def scenario() -> None:
        service = make_event_service()
        service.queries.get_primary.return_value = None
        service.participations.join = AsyncMock()

        with pytest.raises(EntityNotFoundError):
            await service.join(EVENT_ID, USER_ID)
        service.participations.join.assert_not_awaited()

    asyncio.run(scenario())


def test_user_create_body_follows_profile_rules() -> None:
    body = UserCreate.model_validate({"username": "first", "display_name": "First"})
    assert body.id is None  # The router obtains omitted IDs from the verified session.

    # В JSON идентификатор приходит строкой.
    assert (
            UserCreate.model_validate(
                {"id": str(USER_ID), "username": "first", "display_name": "First"}
            ).id
            == USER_ID
    )

    for invalid in (
            {"username": "first", "display_name": "  "},
            {"username": "first", "display_name": " First"},
            {"username": "Bad Name", "display_name": "First"},
            {"username": "first", "display_name": "First", "latitude": 55.75},
            {"username": "first", "display_name": "First", "unknown_field": True},
    ):
        with pytest.raises(ValidationError):
            UserCreate.model_validate(invalid)


def test_validation_errors_inside_the_server_are_not_reported_as_client_errors() -> None:
    assert ValidationError not in app.exception_handlers


def test_sent_invitations_are_not_disclosed_to_non_managers() -> None:
    from dvizh_backend.database.services.exceptions import PermissionDeniedError

    async def scenario() -> None:
        service = make_event_service()
        service.events._require_manager = AsyncMock(side_effect=PermissionDeniedError("Denied"))
        service.session.scalars = AsyncMock()
        with pytest.raises(PermissionDeniedError):
            await service.list_event_invitations(EVENT_ID, USER_ID)
        service.session.scalars.assert_not_awaited()

    asyncio.run(scenario())
