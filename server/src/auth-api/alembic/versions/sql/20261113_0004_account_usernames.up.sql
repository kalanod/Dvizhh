UPDATE accounts
SET username = CASE
                   WHEN id = :admin_id THEN 'admin'
                   ELSE 'user_' || replace(id::text, '-', '')
    END;
