"""Keep only the most recent mark when old favorites and dismissals overlap."""

from pathlib import Path

from alembic import op

revision = "20261205_event_preference"
down_revision = "20261204_participation_type"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute((SQL / "20261205_remove_favorites.up.sql").read_text(encoding="utf-8"))
    op.execute((SQL / "20261205_remove_dismissals.up.sql").read_text(encoding="utf-8"))


def downgrade() -> None:
    """Discarded conflicting marks cannot be reconstructed."""
