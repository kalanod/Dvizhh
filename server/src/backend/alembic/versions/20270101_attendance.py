"""Allow recording attendance without inferring it from a date."""
from pathlib import Path

from alembic import op

revision = "20270101_attendance"
down_revision = "20261205_event_preference"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute("ALTER TYPE participation_status ADD VALUE 'ATTENDED'")
    op.execute("ALTER TYPE participation_status ADD VALUE 'NO_SHOW'")


def downgrade() -> None:
    # Never silently rewrite historical attendance into a different decision.
    op.execute("ALTER TYPE participation_status RENAME TO participation_status_new")
    op.execute(
        "CREATE TYPE participation_status AS ENUM ('REQUESTED', 'GOING', 'REJECTED', 'CANCELLED')"
    )
    op.execute((SQL / "20270101_participation_status.down.sql").read_text(encoding="utf-8"))
    op.execute((SQL / "20270101_history_status.down.sql").read_text(encoding="utf-8"))
    op.execute("DROP TYPE participation_status_new")
