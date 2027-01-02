"""Use mandatory usernames and optional email addresses for account credentials."""

from pathlib import Path
from uuid import UUID

import sqlalchemy as sa

from alembic import op

revision = "20261113_0004"
down_revision = "20261113_0003"
branch_labels = None
depends_on = None

ADMIN_ID = "d035b112-2cdf-5d23-9361-5db5dc3f162c"


def _sql(filename: str) -> sa.TextClause:
    path = Path(__file__).with_name("sql") / filename
    return sa.text(path.read_text(encoding="utf-8"))


def upgrade() -> None:
    op.add_column("accounts", sa.Column("username", sa.String(50)))
    op.alter_column("accounts", "email", existing_type=sa.String(254), nullable=True)
    connection = op.get_bind()
    connection.execute(
        _sql("20261113_0004_account_usernames.up.sql"),
        {"admin_id": ADMIN_ID},
    )
    connection.execute(
        sa.text("UPDATE accounts SET email = NULL WHERE id = :admin_id AND email = 'admin'"),
        {"admin_id": ADMIN_ID},
    )
    connection.execute(_sql("20261113_0004_deduplicate_emails.up.sql"))
    connection.execute(sa.text("UPDATE accounts SET email = lower(btrim(email))"))
    op.alter_column("accounts", "username", nullable=False)
    op.create_unique_constraint("uq_accounts_username", "accounts", ["username"])
    op.create_check_constraint(
        "ck_accounts_username",
        "accounts",
        "username ~ '^[a-z0-9_]{3,50}$'",
    )
    op.create_check_constraint(
        "ck_accounts_email",
        "accounts",
        "email IS NULL OR email = lower(btrim(email))",
    )


def downgrade() -> None:
    op.drop_constraint("ck_accounts_email", "accounts", type_="check")
    op.drop_constraint("ck_accounts_username", "accounts", type_="check")
    op.drop_constraint("uq_accounts_username", "accounts", type_="unique")
    op.execute(
        _sql("20261113_0004_account_usernames.down.sql").bindparams(admin_id=UUID(ADMIN_ID))
    )
    op.alter_column("accounts", "email", existing_type=sa.String(254), nullable=False)
    op.drop_column("accounts", "username")
