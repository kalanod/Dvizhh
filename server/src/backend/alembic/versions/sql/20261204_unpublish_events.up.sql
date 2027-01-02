UPDATE events
SET status       = 'DRAFT',
    published_at = NULL
WHERE status = 'PUBLISHED'
  AND (join_policy = 'EXTERNAL'
    OR (visibility IN ('FRIENDS', 'UNLISTED') AND join_policy <> 'OPEN'));
