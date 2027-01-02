UPDATE event_notifications
SET payload = jsonb_set(payload, '{changed_fields}', (SELECT jsonb_agg(field ORDER BY first_position)
                                                      FROM (SELECT CASE
                                                                       WHEN field IN ('price_min', 'price_max', 'currency')
                                                                           THEN 'price'
                                                                       ELSE field END AS field,
                                                                   min(ordinal)       AS first_position
                                                            FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                                                     WITH ORDINALITY AS changed(field, ordinal)
                                                            GROUP BY 1) AS fields))
WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
  AND (payload - > 'changed_fields') ?| ARRAY['price_min', 'price_max', 'currency'];
