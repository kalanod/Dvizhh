CASE WHEN latitude IS NOT NULL AND longitude IS NOT NULL
     THEN ST_SetSRID(ST_MakePoint(longitude::double precision, latitude::double precision), 4326)
     ELSE NULL
END
