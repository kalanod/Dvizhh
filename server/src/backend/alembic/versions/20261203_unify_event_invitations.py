"""Use the same event mode for a share link and a personal invitation."""

from pathlib import Path

from alembic import op

revision = "20261203_unify_invitations"
down_revision = "20261203_remove_other_tags"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute((SQL / "20261203_unify_invitations.up.sql").read_text(encoding="utf-8"))


def downgrade() -> None:
    # Older versions accept UNLISTED + OPEN. The original modes cannot be inferred.
    pass
