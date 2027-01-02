UPDATE event_invitations
SET status       = 'EXPIRED',
    responded_at = COALESCE(responded_at, now())
WHERE status = 'PENDING'
  AND expires_at IS NOT NULL
  AND expires_at <= now();
