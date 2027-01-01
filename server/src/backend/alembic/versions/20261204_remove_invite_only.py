"""Remove separate private visibility and invite-only participation."""

from alembic import op

revision = "20261204_remove_invite_only"
down_revision = "20261204_single_event_price"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("LOCK TABLE events IN ACCESS EXCLUSIVE MODE")
    op.execute("""
        DO $$
        BEGIN
            IF EXISTS (
                SELECT 1 FROM events
                WHERE visibility = 'PRIVATE' OR join_policy = 'INVITE_ONLY'
            ) THEN
                RAISE EXCEPTION 'Cannot remove invitation modes while events still use them';
            END IF;
        END;
        $$
    """)
    op.execute("ALTER TYPE event_visibility RENAME TO event_visibility_old")
    op.execute("ALTER TYPE event_join_policy RENAME TO event_join_policy_old")
    op.execute("CREATE TYPE event_visibility AS ENUM ('PUBLIC', 'FRIENDS', 'UNLISTED')")
    op.execute("CREATE TYPE event_join_policy AS ENUM ('OPEN', 'REQUEST', 'EXTERNAL')")
    op.execute("""
               ALTER TABLE events
                   ALTER COLUMN visibility DROP DEFAULT,
               ALTER
               COLUMN join_policy DROP
               DEFAULT,
          ALTER
               COLUMN visibility TYPE event_visibility USING visibility::text::event_visibility,
          ALTER
               COLUMN join_policy TYPE event_join_policy USING join_policy::text::event_join_policy
               """)
    op.execute("""
               ALTER TABLE events
                   ALTER COLUMN visibility SET DEFAULT 'PUBLIC',
               ALTER
               COLUMN join_policy SET DEFAULT 'OPEN'
               """)
    op.execute("DROP TYPE event_visibility_old")
    op.execute("DROP TYPE event_join_policy_old")


def downgrade() -> None:
    op.execute("ALTER TYPE event_visibility ADD VALUE 'PRIVATE'")
    op.execute("ALTER TYPE event_join_policy ADD VALUE 'INVITE_ONLY' BEFORE 'EXTERNAL'")
