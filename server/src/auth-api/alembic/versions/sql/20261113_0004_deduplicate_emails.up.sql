WITH duplicates AS (SELECT id,
                           row_number() OVER (
        PARTITION BY lower(btrim(email))
        ORDER BY created_at, id
    ) AS position
FROM accounts
WHERE email IS NOT NULL
    )
UPDATE accounts
SET email = NULL FROM duplicates
WHERE accounts.id = duplicates.id AND duplicates.position > 1;
