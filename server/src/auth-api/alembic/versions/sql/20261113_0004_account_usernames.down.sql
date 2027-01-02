UPDATE accounts
SET email = CASE
                WHEN id = :admin_id THEN 'admin'
                ELSE 'user_' || replace(id::text, '-', '') || '@migration.invalid'
    END
WHERE email IS NULL;
