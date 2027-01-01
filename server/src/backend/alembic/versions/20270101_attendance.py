"""Allow recording attendance without inferring it from a date."""
from alembic import op

revision = "20270101_attendance"
down_revision = "20261205_event_preference"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TYPE participation_status ADD VALUE 'ATTENDED'")
    op.execute("ALTER TYPE participation_status ADD VALUE 'NO_SHOW'")


def downgrade() -> None:
    # Never silently rewrite historical attendance into a different decision.
    op.execute("ALTER TYPE participation_status RENAME TO participation_status_new")
    op.execute(
        "CREATE TYPE participation_status AS ENUM ('REQUESTED', 'GOING', 'REJECTED', 'CANCELLED')"
    )
    for table, column in (
            ("event_participations", "status"),
            ("participation_status_history", "from_status"),
            ("participation_status_history", "to_status"),
    ):
        op.execute(
            f"ALTER TABLE {table} ALTER COLUMN {column} TYPE participation_status "
            f"USING {column}::text::participation_status"
        )
    op.execute("DROP TYPE participation_status_new")
