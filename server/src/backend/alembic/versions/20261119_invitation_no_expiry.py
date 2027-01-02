"""Remove invitation expiry while keeping already expired invitations closed."""

from pathlib import Path

import sqlalchemy as sa

from alembic import op

revision = "20261119_invite_no_expiry"
down_revision = "20261118_profile_city"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute((SQL / "20261119_expire_invitations.up.sql").read_text(encoding="utf-8"))
    op.drop_column("event_invitations", "expires_at")


def downgrade() -> None:
    op.add_column("event_invitations", sa.Column(
        "expires_at", sa.DateTime(timezone=True), nullable=True,
    ))
