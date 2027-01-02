UPDATE event_notifications
SET payload = jsonb_set(payload, '{changed_fields}',
                        (SELECT coalesce(jsonb_agg(field ORDER BY first_position), '[]'::jsonb)
                         FROM (SELECT CASE
                                          WHEN field IN ('visibility', 'join_policy') THEN 'participation_type'
                                          ELSE field END AS field,
                                      min(ordinal)       AS first_position
                               FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                        WITH ORDINALITY AS changed(field, ordinal)
                               WHERE field <> 'registration_url'
                               GROUP BY 1) AS fields))
WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
  AND (payload - > 'changed_fields') ?| ARRAY['visibility', 'join_policy', 'registration_url'];
