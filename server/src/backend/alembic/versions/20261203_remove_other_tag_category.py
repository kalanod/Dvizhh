"""Remove the legacy catch-all tag category and its event assignments."""

import sqlalchemy as sa
from uuid import NAMESPACE_URL, uuid5

from alembic import op

revision = "20261203_remove_other_tags"
down_revision = "20261119_invite_no_expiry"
branch_labels = None
depends_on = None

OTHER_CATEGORY_ID = uuid5(NAMESPACE_URL, "https://dvizzh.space/catalog/category/other")


def upgrade() -> None:
    op.execute(sa.text("""
                       DELETE
                       FROM event_tags
                       WHERE tag_id IN (SELECT id FROM tags WHERE category_id = :category_id)
                       """).bindparams(category_id=OTHER_CATEGORY_ID))
    op.execute(sa.text("DELETE FROM tags WHERE category_id = :category_id").bindparams(
        category_id=OTHER_CATEGORY_ID,
    ))
    op.execute(sa.text("DELETE FROM tag_categories WHERE id = :category_id").bindparams(
        category_id=OTHER_CATEGORY_ID,
    ))


def downgrade() -> None:
    # Deleted tags and event assignments cannot be reconstructed.
    op.execute(sa.text("""
                       INSERT INTO tag_categories (id, name, color, sort_order)
                       VALUES (:category_id, 'Прочее', '#667085', 100)
                       """).bindparams(category_id=OTHER_CATEGORY_ID))
