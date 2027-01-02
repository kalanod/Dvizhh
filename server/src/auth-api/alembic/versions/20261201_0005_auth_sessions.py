"""Store independently revocable web and mobile sessions."""

from pathlib import Path

import sqlalchemy as sa

from alembic import op

revision = "20261201_0005"
down_revision = "20261113_0004"
branch_labels = None
depends_on = None


def upgrade() -> None:
    expiry_check = Path(__file__).with_name("sql") / "20261201_0005_client_expiry.check.sql"
    op.create_table(
        "auth_sessions",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("account_id", sa.Uuid(), sa.ForeignKey("accounts.id", ondelete="CASCADE"),
                  nullable=False),
        sa.Column("client", sa.String(10), nullable=False),
        sa.Column("refresh_digest", sa.String(64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("refreshed_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True)),
        sa.CheckConstraint(
            expiry_check.read_text(encoding="utf-8").strip(),
            name="ck_auth_sessions_client_expiry",
        ),
    )
    op.create_index("ix_auth_sessions_account_id", "auth_sessions", ["account_id"])
    op.create_table(
        "consumed_refresh_tokens",
        sa.Column("session_id", sa.Uuid(),
                  sa.ForeignKey("auth_sessions.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("digest", sa.String(64), primary_key=True),
    )


def downgrade() -> None:
    op.drop_table("consumed_refresh_tokens")
    op.drop_table("auth_sessions")
