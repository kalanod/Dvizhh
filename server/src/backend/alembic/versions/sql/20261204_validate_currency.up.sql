DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM events
        WHERE currency <> 'RUB' AND greatest(price_min, price_max) > 0
    ) THEN
        RAISE EXCEPTION 'Cannot migrate positive event prices outside RUB';
    END IF;
END;
$$;
