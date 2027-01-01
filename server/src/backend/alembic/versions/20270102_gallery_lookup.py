"""Index media access checks for gallery photos and covers."""

from alembic import op

revision = "20270102_gallery_lookup"
down_revision = "20270101_attendance"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_index("ix_event_media_media_id", "event_media", ["media_id"])


def downgrade() -> None:
    op.drop_index("ix_event_media_media_id", table_name="event_media")
