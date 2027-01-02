UPDATE events
SET visibility  = CASE participation_type
                      WHEN 'FRIENDS' THEN 'FRIENDS'::event_visibility
                      WHEN 'PRIVATE' THEN 'UNLISTED'::event_visibility
                      ELSE 'PUBLIC'::event_visibility
    END,
    join_policy = CASE participation_type
                      WHEN 'REQUEST' THEN 'REQUEST'::event_join_policy
                      ELSE 'OPEN'::event_join_policy
        END;
