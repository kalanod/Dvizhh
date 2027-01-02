"""Remove the legacy catch-all tag category and its event assignments."""

from pathlib import Path
from uuid import NAMESPACE_URL, uuid5

import sqlalchemy as sa

from alembic import op

revision = "20261203_remove_other_tags"
down_revision = "20261119_invite_no_expiry"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")

OTHER_CATEGORY_ID = uuid5(NAMESPACE_URL, "https://dvizzh.space/catalog/category/other")


def upgrade() -> None:
    statement = sa.text((SQL / "20261203_other_assignments.up.sql").read_text(encoding="utf-8"))
    op.execute(statement.bindparams(category_id=OTHER_CATEGORY_ID))
    op.execute(sa.text("DELETE FROM tags WHERE category_id = :category_id").bindparams(
        category_id=OTHER_CATEGORY_ID,
    ))
    op.execute(sa.text("DELETE FROM tag_categories WHERE id = :category_id").bindparams(
        category_id=OTHER_CATEGORY_ID,
    ))


def downgrade() -> None:
    # Deleted tags and event assignments cannot be reconstructed.
    statement = sa.text((SQL / "20261203_other_category.down.sql").read_text(encoding="utf-8"))
    op.execute(statement.bindparams(category_id=OTHER_CATEGORY_ID))
