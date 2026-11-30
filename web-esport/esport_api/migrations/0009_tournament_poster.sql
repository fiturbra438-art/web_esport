ALTER TABLE tournaments ADD COLUMN poster_image TEXT;

CREATE OR REPLACE VIEW vw_tournaments AS
SELECT
    t.id,
    t.name,
    t.status,
    t.total_slots,
    t.available_slots,
    t.created_at,
    t.poster_image
FROM tournaments AS t;

DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER);
DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, INTEGER);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER);

CREATE FUNCTION fn_create_tournament(
    p_name TEXT,
    p_max_teams INTEGER,
    p_poster_image TEXT DEFAULT NULL
)
RETURNS TABLE(
    id INTEGER,
    name VARCHAR,
    status VARCHAR,
    total_slots INTEGER,
    available_slots INTEGER,
    poster_image TEXT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_max_teams IS NULL OR p_max_teams <= 0 THEN
        RAISE EXCEPTION 'Jumlah maksimal tim harus lebih dari 0'
            USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    INSERT INTO tournaments (name, total_slots, available_slots, status, poster_image)
    VALUES (p_name, p_max_teams, p_max_teams, 'open', p_poster_image)
    RETURNING
        tournaments.id,
        tournaments.name,
        tournaments.status,
        tournaments.total_slots,
        tournaments.available_slots,
        tournaments.poster_image;
END;
$$;

CREATE PROCEDURE pr_create_tournament(
    IN p_actor_id INTEGER,
    IN p_name TEXT,
    IN p_max_teams INTEGER,
    IN p_poster_image TEXT,
    OUT id INTEGER,
    OUT name VARCHAR,
    OUT status VARCHAR,
    OUT total_slots INTEGER,
    OUT available_slots INTEGER,
    OUT poster_image TEXT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola turnamen'
            USING ERRCODE = '42501';
    END IF;

    SELECT
        created_tournament.id,
        created_tournament.name,
        created_tournament.status,
        created_tournament.total_slots,
        created_tournament.available_slots,
        created_tournament.poster_image
    INTO id, name, status, total_slots, available_slots, poster_image
    FROM fn_create_tournament(p_name, p_max_teams, p_poster_image) AS created_tournament;
    COMMIT;
END;
$$;

DROP PROCEDURE IF EXISTS pr_get_tournaments(REFCURSOR);
CREATE PROCEDURE pr_get_tournaments(
    IN p_cursor REFCURSOR DEFAULT 'tournaments_cursor'
)
LANGUAGE plpgsql
AS $$
BEGIN
    OPEN p_cursor FOR
        SELECT id, name, status, total_slots, available_slots, poster_image
        FROM vw_tournaments;
END;
$$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'esport_app') THEN
        GRANT EXECUTE ON PROCEDURE pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournaments(REFCURSOR) TO esport_app;
        GRANT SELECT ON vw_tournaments TO esport_app;
    END IF;
END
$$;
