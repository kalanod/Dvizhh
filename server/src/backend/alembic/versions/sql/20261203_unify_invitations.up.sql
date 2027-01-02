UPDATE events
SET visibility  = 'UNLISTED',
    join_policy = 'OPEN'
WHERE (visibility = 'UNLISTED' AND join_policy <> 'OPEN')
   OR (visibility = 'PUBLIC' AND join_policy = 'INVITE_ONLY');
