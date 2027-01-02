DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM events
        WHERE visibility = 'PRIVATE' OR join_policy = 'INVITE_ONLY'
    ) THEN
        RAISE EXCEPTION 'Cannot remove invitation modes while events still use them';
    END IF;
END;
$$;
