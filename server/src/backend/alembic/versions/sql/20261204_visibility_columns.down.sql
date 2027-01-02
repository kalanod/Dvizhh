ALTER TABLE events
    ADD COLUMN visibility event_visibility NOT NULL DEFAULT 'PUBLIC',
  ADD COLUMN join_policy event_join_policy NOT NULL DEFAULT 'OPEN',
  ADD COLUMN registration_url text;
