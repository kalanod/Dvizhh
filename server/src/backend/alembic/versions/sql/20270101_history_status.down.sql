ALTER TABLE participation_status_history
    ALTER COLUMN from_status TYPE participation_status USING from_status::text::participation_status,
    ALTER COLUMN to_status TYPE participation_status USING to_status::text::participation_status;
