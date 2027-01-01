"""Merge visibility and joining into an event participation type."""

from alembic import op

revision = "20261204_participation_type"
down_revision = "20261204_remove_invite_only"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        "CREATE TYPE event_participation_type AS ENUM ('OPEN', 'REQUEST', 'FRIENDS', 'PRIVATE')"
    )
    op.execute("ALTER TABLE events ADD COLUMN participation_type event_participation_type")
    op.execute("""
               UPDATE events
               SET participation_type = CASE
                                            WHEN visibility = 'FRIENDS' THEN 'FRIENDS'::event_participation_type
                                            WHEN visibility = 'UNLISTED' THEN 'PRIVATE'::event_participation_type
                                            WHEN join_policy = 'REQUEST' THEN 'REQUEST'::event_participation_type
                                            ELSE 'OPEN'::event_participation_type
                   END
               """)
    # Keep unsupported published combinations offline until the organizer reviews them.
    op.execute("""
               UPDATE events
               SET status       = 'DRAFT',
                   published_at = NULL
               WHERE status = 'PUBLISHED'
                 AND (join_policy = 'EXTERNAL'
                   OR (visibility IN ('FRIENDS', 'UNLISTED') AND join_policy <> 'OPEN'))
               """)
    op.execute("""
               ALTER TABLE events
                   ALTER COLUMN participation_type SET DEFAULT 'OPEN',
               ALTER
               COLUMN participation_type SET NOT NULL
               """)
    op.drop_index("ix_events_discovery", table_name="events")
    op.drop_column("events", "visibility")
    op.drop_column("events", "join_policy")
    op.drop_column("events", "registration_url")
    op.execute("DROP TYPE event_visibility")
    op.execute("DROP TYPE event_join_policy")
    op.create_index(
        "ix_events_discovery", "events", ["status", "participation_type", "published_at"]
    )
    op.execute("""
               UPDATE event_notifications
               SET payload = jsonb_set(payload, '{changed_fields}',
                                       (SELECT coalesce(jsonb_agg(field ORDER BY first_position), '[]'::jsonb)
                                        FROM (SELECT CASE
                                                         WHEN field IN ('visibility', 'join_policy')
                                                             THEN 'participation_type'
                                                         ELSE field END AS field,
                                                     min(ordinal)       AS first_position
                                              FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                                       WITH ORDINALITY AS changed(field, ordinal)
                                              WHERE field <> 'registration_url'
                                              GROUP BY 1) AS fields))
               WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
                 AND (payload - > 'changed_fields') ?| ARRAY['visibility', 'join_policy', 'registration_url']
               """)


def downgrade() -> None:
    op.execute("CREATE TYPE event_visibility AS ENUM ('PUBLIC', 'FRIENDS', 'UNLISTED')")
    op.execute("CREATE TYPE event_join_policy AS ENUM ('OPEN', 'REQUEST', 'EXTERNAL')")
    op.execute("""
               ALTER TABLE events
                   ADD COLUMN visibility event_visibility NOT NULL DEFAULT 'PUBLIC',
          ADD COLUMN join_policy event_join_policy NOT NULL DEFAULT 'OPEN',
          ADD COLUMN registration_url text
               """)
    op.execute("""
               UPDATE events
               SET visibility  = CASE participation_type
                                     WHEN 'FRIENDS' THEN 'FRIENDS'::event_visibility
                                     WHEN 'PRIVATE' THEN 'UNLISTED'::event_visibility
                                     ELSE 'PUBLIC'::event_visibility
                   END,
                   join_policy = CASE participation_type
                                     WHEN 'REQUEST' THEN 'REQUEST'::event_join_policy
                                     ELSE 'OPEN'::event_join_policy
                       END
               """)
    op.drop_index("ix_events_discovery", table_name="events")
    op.drop_column("events", "participation_type")
    op.execute("DROP TYPE event_participation_type")
    op.create_index("ix_events_discovery", "events", ["status", "visibility", "published_at"])
    op.execute("""
               UPDATE event_notifications
               SET payload = jsonb_set(payload, '{changed_fields}', (SELECT jsonb_agg(
                                                                                    CASE
                                                                                        WHEN field = 'participation_type'
                                                                                            THEN 'join_policy'
                                                                                        ELSE field END ORDER BY ordinal
                                                                            )
                                                                     FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                                                              WITH ORDINALITY AS changed(field, ordinal)))
               WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
                 AND (payload - > 'changed_fields') ? 'participation_type'
               """)
