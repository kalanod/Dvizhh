"""Keep only the most recent mark when old favorites and dismissals overlap."""

from alembic import op

revision = "20261205_event_preference"
down_revision = "20261204_participation_type"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
               DELETE
               FROM event_favorites AS favorite USING event_dismissals AS dismissal
               WHERE favorite.user_id = dismissal.user_id
                 AND favorite.event_id = dismissal.event_id
                 AND favorite.created_at <= dismissal.created_at
               """)
    op.execute("""
               DELETE
               FROM event_dismissals AS dismissal USING event_favorites AS favorite
               WHERE dismissal.user_id = favorite.user_id
                 AND dismissal.event_id = favorite.event_id
                 AND dismissal.created_at
                   < favorite.created_at
               """)


def downgrade() -> None:
    """Discarded conflicting marks cannot be reconstructed."""
