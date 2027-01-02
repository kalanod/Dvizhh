import re
from pathlib import Path
from uuid import UUID

import pytest
from sqlalchemy import CheckConstraint

from dvizh_backend.database import models  # noqa: F401
from dvizh_backend.database.base import Base
from dvizh_backend.services.errors import FriendshipStateError
from dvizh_backend.services.user_service import UserService

EXPECTED_TABLES = {
    "event_dismissals",
    "event_favorites",
    "event_interactions",
    "event_invitations",
    "event_managers",
    "event_media",
    "event_occurrences",
    "event_participations",
    "event_stories",
    "event_tags",
    "events",
    "external_event_links",
    "external_sources",
    "friendships",
    "locations",
    "media_assets",
    "organization_members",
    "organizations",
    "participation_status_history",
    "profiles",
    "recurrence_rules",
    "story_items",
    "tags",
    "tag_categories",
}


def test_all_domain_tables_are_registered() -> None:
    assert set(Base.metadata.tables) == EXPECTED_TABLES | {"event_notifications"}


def test_migration_snapshot_covers_every_model() -> None:
    sql_dir = Path(__file__).parents[1] / "alembic" / "versions" / "sql"
    upgrade_sql = (sql_dir / "20261003_0002_core_schema.up.sql").read_text(encoding="utf-8")
    downgrade_sql = (sql_dir / "20261003_0002_core_schema.down.sql").read_text(encoding="utf-8")

    legacy_tables = (EXPECTED_TABLES - {"tags", "tag_categories", "event_tags"}) | {
        "topics",
        "event_topics",
    }
    created = re.findall(r"^\s*CREATE\s+TABLE\s+(\w+)\s*\(", upgrade_sql, re.I | re.M)
    dropped = re.findall(r"^\s*DROP\s+TABLE\s+(\w+)\s*;", downgrade_sql, re.I | re.M)
    assert set(created) == legacy_tables
    assert set(dropped) == legacy_tables


def test_critical_event_constraints_are_present() -> None:
    constraint_names = {
        constraint.name
        for constraint in Base.metadata.tables["events"].constraints
        if isinstance(constraint, CheckConstraint)
    }
    assert {
               "ck_events_location_matches_format",
               "ck_events_organizer_matches_origin",
               "ck_events_positive_capacity",
               "ck_events_price_matches_type",
           } <= constraint_names


def test_friendship_pair_is_canonical() -> None:
    first = UUID("00000000-0000-0000-0000-000000000002")
    second = UUID("00000000-0000-0000-0000-000000000001")

    assert UserService._canonical_pair(first, second) == (second, first)
    with pytest.raises(FriendshipStateError):
        UserService._canonical_pair(first, first)
