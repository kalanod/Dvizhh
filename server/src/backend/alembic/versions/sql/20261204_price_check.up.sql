    (price_type = 'FREE' AND price = 0)
    OR
(price_type = 'PAID' AND price > 0 AND price <> 'NaN'::numeric)
