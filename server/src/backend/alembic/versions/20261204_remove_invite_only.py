"""Remove separate private visibility and invite-only participation."""

from pathlib import Path

from alembic import op

revision = "20261204_remove_invite_only"
down_revision = "20261204_single_event_price"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute("LOCK TABLE events IN ACCESS EXCLUSIVE MODE")
    op.execute((SQL / "20261204_validate_invitations.up.sql").read_text(encoding="utf-8"))
    op.execute("ALTER TYPE event_visibility RENAME TO event_visibility_old")
    op.execute("ALTER TYPE event_join_policy RENAME TO event_join_policy_old")
    op.execute("CREATE TYPE event_visibility AS ENUM ('PUBLIC', 'FRIENDS', 'UNLISTED')")
    op.execute("CREATE TYPE event_join_policy AS ENUM ('OPEN', 'REQUEST', 'EXTERNAL')")
    op.execute((SQL / "20261204_invitation_types.up.sql").read_text(encoding="utf-8"))
    op.execute((SQL / "20261204_invitation_defaults.up.sql").read_text(encoding="utf-8"))
    op.execute("DROP TYPE event_visibility_old")
    op.execute("DROP TYPE event_join_policy_old")


def downgrade() -> None:
    op.execute("ALTER TYPE event_visibility ADD VALUE 'PRIVATE'")
    op.execute("ALTER TYPE event_join_policy ADD VALUE 'INVITE_ONLY' BEFORE 'EXTERNAL'")
