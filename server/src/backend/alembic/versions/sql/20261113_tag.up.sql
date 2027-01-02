INSERT INTO tags (id, category_id, slug, name, sort_order)
VALUES (:id, :category_id, :slug, :name, :order) ON CONFLICT (slug) DO
UPDATE SET category_id = EXCLUDED.category_id;
