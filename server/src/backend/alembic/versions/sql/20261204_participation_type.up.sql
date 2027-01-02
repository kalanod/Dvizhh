UPDATE events
SET participation_type = CASE
                             WHEN visibility = 'FRIENDS' THEN 'FRIENDS'::event_participation_type
                             WHEN visibility = 'UNLISTED' THEN 'PRIVATE'::event_participation_type
                             WHEN join_policy = 'REQUEST' THEN 'REQUEST'::event_participation_type
                             ELSE 'OPEN'::event_participation_type
    END;
