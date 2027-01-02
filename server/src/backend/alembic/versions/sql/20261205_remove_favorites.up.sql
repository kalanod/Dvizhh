DELETE
FROM event_favorites AS favorite USING event_dismissals AS dismissal
WHERE favorite.user_id = dismissal.user_id
  AND favorite.event_id = dismissal.event_id
  AND favorite.created_at <= dismissal.created_at;
