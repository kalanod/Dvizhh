DELETE
FROM event_dismissals AS dismissal USING event_favorites AS favorite
WHERE dismissal.user_id = favorite.user_id
  AND dismissal.event_id = favorite.event_id
  AND dismissal.created_at
    < favorite.created_at;
