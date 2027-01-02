    (client = 'web' AND expires_at IS NOT NULL)
    OR (client = 'mobile' AND expires_at IS NULL)
