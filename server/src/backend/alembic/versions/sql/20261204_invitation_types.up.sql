ALTER TABLE events
    ALTER COLUMN visibility DROP DEFAULT,
ALTER
COLUMN join_policy DROP
DEFAULT,
  ALTER
COLUMN visibility TYPE event_visibility USING visibility::text::event_visibility,
  ALTER
COLUMN join_policy TYPE event_join_policy USING join_policy::text::event_join_policy;
