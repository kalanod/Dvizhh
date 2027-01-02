UPDATE event_notifications
SET payload = jsonb_set(payload, '{changed_fields}', (SELECT jsonb_agg(
                                                                     CASE
                                                                         WHEN field = 'participation_type'
                                                                             THEN 'join_policy'
                                                                         ELSE field END ORDER BY ordinal
                                                             )
                                                      FROM jsonb_array_elements_text(payload - > 'changed_fields')
                                                               WITH ORDINALITY AS changed(field, ordinal)))
WHERE jsonb_typeof(payload - > 'changed_fields') = 'array'
  AND (payload - > 'changed_fields') ? 'participation_type';
