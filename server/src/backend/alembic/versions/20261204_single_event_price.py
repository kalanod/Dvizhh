"""Store one event price in rubles."""

from pathlib import Path

import sqlalchemy as sa

from alembic import op

revision = "20261204_single_event_price"
down_revision = "20261203_unify_invitations"
branch_labels = None
depends_on = None

SQL = Path(__file__).with_name("sql")


def upgrade() -> None:
    op.add_column(
        "events", sa.Column("price", sa.Numeric(12, 2), nullable=False, server_default=sa.text("0"))
    )
    op.execute((SQL / "20261204_validate_currency.up.sql").read_text(encoding="utf-8"))
    op.drop_constraint(op.f("ck_events_price_fields_match_type"), "events", type_="check")
    op.drop_index("ix_events_price", table_name="events")
    op.execute((SQL / "20261204_price.up.sql").read_text(encoding="utf-8"))
    op.drop_column("events", "currency")
    op.drop_column("events", "price_max")
    op.drop_column("events", "price_min")
    op.create_check_constraint(
        op.f("ck_events_price_matches_type"),
        "events",
        (SQL / "20261204_price_check.up.sql").read_text(encoding="utf-8").strip(),
    )
    op.create_index("ix_events_price", "events", ["price_type", "price"])
    op.execute((SQL / "20261204_price_notifications.up.sql").read_text(encoding="utf-8"))


def downgrade() -> None:
    op.execute((SQL / "20261204_price_notifications.down.sql").read_text(encoding="utf-8"))
    op.add_column("events", sa.Column("price_min", sa.Numeric(12, 2), nullable=True))
    op.add_column("events", sa.Column("price_max", sa.Numeric(12, 2), nullable=True))
    op.add_column("events", sa.Column("currency", sa.String(3), nullable=True))
    op.execute((SQL / "20261204_price.down.sql").read_text(encoding="utf-8"))
    op.drop_constraint(op.f("ck_events_price_matches_type"), "events", type_="check")
    op.drop_index("ix_events_price", table_name="events")
    op.drop_column("events", "price")
    op.create_check_constraint(
        op.f("ck_events_price_fields_match_type"),
        "events",
        (SQL / "20261204_price_check.down.sql").read_text(encoding="utf-8").strip(),
    )
    op.create_index("ix_events_price", "events", ["price_type", "price_min", "price_max"])
