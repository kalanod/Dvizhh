"""Create the profile for the auth service's initial administrator."""

from pathlib import Path

from alembic import op

revision = "20261113_admin_profile"
down_revision = "20261111_0004"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute(
        (SQL / "20261113_admin_profile.up.sql").read_text(encoding="utf-8")
    )


def downgrade() -> None:
    # The profile can own events and other data; reverting the seed must not delete it.
    pass
