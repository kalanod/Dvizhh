"""Indexed generated geographic position for event discovery."""

from pathlib import Path

import sqlalchemy as sa

from alembic import op
from dvizh_backend.database.geo import GeoPoint

revision = "20261117_discovery_geo"
down_revision = "20261114_admin_tags"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.execute("CREATE EXTENSION IF NOT EXISTS postgis")
    op.add_column(
        "locations",
        sa.Column(
            "position",
            GeoPoint(),
            sa.Computed(
                (SQL / "20261117_location_position.sql").read_text(encoding="utf-8").strip(),
                persisted=True,
            ),
            nullable=True,
        ),
    )
    op.create_index(
        "ix_locations_position_gist", "locations", ["position"], postgresql_using="gist"
    )


def downgrade() -> None:
    op.drop_index("ix_locations_position_gist", table_name="locations")
    op.drop_column("locations", "position")
    # The shared PostGIS extension is deliberately retained.
