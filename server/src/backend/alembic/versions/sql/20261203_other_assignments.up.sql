DELETE FROM event_tags
WHERE tag_id IN (SELECT id FROM tags WHERE category_id = :category_id);
