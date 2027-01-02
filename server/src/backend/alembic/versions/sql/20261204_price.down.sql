UPDATE events
SET price_min = price,
    currency  = 'RUB'
WHERE price_type = 'PAID';
