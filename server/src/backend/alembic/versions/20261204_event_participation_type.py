"""Merge visibility and joining into an event participation type."""

from pathlib import Path

from alembic import op

revision = "20261204_participation_type"
down_revision = "20261204_remove_invite_only"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute(
        "CREATE TYPE event_participation_type AS ENUM ('OPEN', 'REQUEST', 'FRIENDS', 'PRIVATE')"
    )
    op.execute("ALTER TABLE events ADD COLUMN participation_type event_participation_type")
    op.execute((SQL / "20261204_participation_type.up.sql").read_text(encoding="utf-8"))
    # Keep unsupported published combinations offline until the organizer reviews them.
    op.execute((SQL / "20261204_unpublish_events.up.sql").read_text(encoding="utf-8"))
    op.execute((SQL / "20261204_participation_defaults.up.sql").read_text(encoding="utf-8"))
    op.drop_index("ix_events_discovery", table_name="events")
    op.drop_column("events", "visibility")
    op.drop_column("events", "join_policy")
    op.drop_column("events", "registration_url")
    op.execute("DROP TYPE event_visibility")
    op.execute("DROP TYPE event_join_policy")
    op.create_index(
        "ix_events_discovery", "events", ["status", "participation_type", "published_at"]
    )
    op.execute((SQL / "20261204_participation_notifications.up.sql").read_text(encoding="utf-8"))


def downgrade() -> None:
    op.execute("CREATE TYPE event_visibility AS ENUM ('PUBLIC', 'FRIENDS', 'UNLISTED')")
    op.execute("CREATE TYPE event_join_policy AS ENUM ('OPEN', 'REQUEST', 'EXTERNAL')")
    op.execute((SQL / "20261204_visibility_columns.down.sql").read_text(encoding="utf-8"))
    op.execute((SQL / "20261204_participation_type.down.sql").read_text(encoding="utf-8"))
    op.drop_index("ix_events_discovery", table_name="events")
    op.drop_column("events", "participation_type")
    op.execute("DROP TYPE event_participation_type")
    op.create_index("ix_events_discovery", "events", ["status", "visibility", "published_at"])
    op.execute((SQL / "20261204_participation_notifications.down.sql").read_text(encoding="utf-8"))
