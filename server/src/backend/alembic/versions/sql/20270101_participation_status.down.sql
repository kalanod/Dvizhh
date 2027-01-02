ALTER TABLE event_participations
    ALTER COLUMN status TYPE participation_status USING status::text::participation_status;
