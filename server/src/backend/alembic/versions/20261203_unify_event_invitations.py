"""Use the same event mode for a share link and a personal invitation."""

from alembic import op

revision = "20261203_unify_invitations"
down_revision = "20261203_remove_other_tags"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
               UPDATE events
               SET visibility  = 'UNLISTED',
                   join_policy = 'OPEN'
               WHERE (visibility = 'UNLISTED' AND join_policy <> 'OPEN')
                  OR (visibility = 'PUBLIC' AND join_policy = 'INVITE_ONLY')
               """)


def downgrade() -> None:
    # Older versions accept UNLISTED + OPEN. The original modes cannot be inferred.
    pass
