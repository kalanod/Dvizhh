UPDATE events
SET price      = price_min,
    price_type = CASE WHEN price_min = 0 THEN 'FREE'::event_price_type ELSE price_type END
WHERE price_type = 'PAID';
