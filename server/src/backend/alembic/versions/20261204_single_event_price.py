"""Store one event price in rubles."""

import sqlalchemy as sa

from alembic import op

revision = "20261204_single_event_price"
down_revision = "20261203_unify_invitations"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "events", sa.Column("price", sa.Numeric(12, 2), nullable=False, server_default=sa.text("0"))
    )
    op.execute("""
        DO $$
        BEGIN
            IF EXISTS (
                SELECT 1 FROM events
                WHERE currency <> 'RUB' AND greatest(price_min, price_max) > 0
            ) THEN
                RAISE EXCEPTION 'Cannot migrate positive event prices outside RUB';
            END IF;
        END;
        $$
    """)
    op.drop_constraint(op.f("ck_events_price_fields_match_type"), "events", type_="check")
    op.drop_index("ix_events_price", table_name="events")
    op.execute("""
               UPDATE events
               SET price      = price_min,
                   price_type = CASE WHEN price_min = 0 THEN 'FREE'::event_price_type ELSE price_type END
               WHERE price_type = 'PAID'
               """)
    op.drop_column("events", "currency")
    op.drop_column("events", "price_max")
    op.drop_column("events", "price_min")
    op.create_check_constraint(
        op.f("ck_events_price_matches_type"),
        "events",
        "(price_type = 'FREE' AND price = 0) OR "
        "(price_type = 'PAID' AND price > 0 AND price <> 'NaN'::numeric)",
    )
    op.create_index("ix_events_price", "events", ["price_type", "price"])
    op.execute("""
               UPDATE event_notifications
               SET payload = jsonb_set(payload, '{changed_fields}', (SELECT jsonb_agg(field ORDER BY first_position)
                                                                     FROM (SELECT CASE
                                                                                      WHEN field IN ('price_min', 'price_max', 'currency')
                                                                                          THEN 'price'
                                                                                      ELSE field END AS field,
                                                                                  min(ordinal)       AS first_position
                                                                           FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                                                                    WITH ORDINALITY AS changed(field, ordinal)
                                                                           GROUP BY 1) AS fields))
               WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
                 AND (payload - > 'changed_fields') ?| ARRAY['price_min', 'price_max', 'currency']
               """)


def downgrade() -> None:
    op.execute("""
               UPDATE event_notifications
               SET payload = jsonb_set(payload, '{changed_fields}', (SELECT jsonb_agg(CASE
                                                                                          WHEN field = 'price'
                                                                                              THEN 'price_min'
                                                                                          ELSE field END ORDER BY ordinal)
                                                                     FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                                                              WITH ORDINALITY AS changed(field, ordinal)))
               WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
                 AND (payload - > 'changed_fields') ? 'price'
               """)
    op.add_column("events", sa.Column("price_min", sa.Numeric(12, 2), nullable=True))
    op.add_column("events", sa.Column("price_max", sa.Numeric(12, 2), nullable=True))
    op.add_column("events", sa.Column("currency", sa.String(3), nullable=True))
    op.execute("""
               UPDATE events
               SET price_min = price,
                   currency  = 'RUB'
               WHERE price_type = 'PAID'
               """)
    op.drop_constraint(op.f("ck_events_price_matches_type"), "events", type_="check")
    op.drop_index("ix_events_price", table_name="events")
    op.drop_column("events", "price")
    op.create_check_constraint(
        op.f("ck_events_price_fields_match_type"),
        "events",
        "(price_type = 'FREE' AND price_min IS NULL AND price_max IS NULL "
        "AND currency IS NULL) OR "
        "(price_type = 'PAID' AND price_min IS NOT NULL AND price_min >= 0 "
        "AND (price_max IS NULL OR price_max >= price_min) AND currency IS NOT NULL)",
    )
    op.create_index("ix_events_price", "events", ["price_type", "price_min", "price_max"])
