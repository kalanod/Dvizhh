(price_type = 'FREE' AND price_min IS NULL AND price_max IS NULL AND currency IS NULL) OR
(price_type = 'PAID' AND price_min IS NOT NULL AND price_min >= 0
    AND (price_max IS NULL OR price_max >= price_min) AND currency IS NOT NULL)
