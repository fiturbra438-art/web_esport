-- ============================================================================
-- Migration 0010: Tournament Ownership (created_by) & Edit Tournament Support
-- Hanya admin pembuat turnamen yang dapat melihat di Admin Center, mengedit,
-- menghapus, dan mengelola pertandingan untuk turnamen tersebut.
-- ============================================================================

ALTER TABLE tournaments
    ADD COLUMN IF NOT EXISTS created_by INTEGER REFERENCES users(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_tournaments_created_by
    ON tournaments (created_by);

-- Backfill turnamen lama (seeded) ke admin pertama yang ada agar tetap memiliki pemilik
UPDATE tournaments
SET created_by = (
    SELECT id FROM users WHERE role = 'admin' ORDER BY id ASC LIMIT 1
)
WHERE created_by IS NULL;

-- Perbarui view vw_tournaments untuk menyertakan created_by
CREATE OR REPLACE VIEW vw_tournaments AS
SELECT
    t.id,
    t.name,
    t.status,
    t.total_slots,
    t.available_slots,
    t.created_at,
    t.poster_image,
    t.created_by
FROM tournaments AS t;

-- ----------------------------------------------------------------------------
-- [1] fn_create_tournament & pr_create_tournament: Simpan created_by = p_actor_id
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, TEXT);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, TEXT, INTEGER);

CREATE FUNCTION fn_create_tournament(
    p_name TEXT,
    p_max_teams INTEGER,
    p_poster_image TEXT DEFAULT NULL,
    p_created_by INTEGER DEFAULT NULL
)
RETURNS TABLE(
    id INTEGER,
    name VARCHAR,
    status VARCHAR,
    total_slots INTEGER,
    available_slots INTEGER,
    poster_image TEXT,
    created_by INTEGER
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_max_teams IS NULL OR p_max_teams <= 0 THEN
        RAISE EXCEPTION 'Jumlah maksimal tim harus lebih dari 0'
            USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    INSERT INTO tournaments (name, total_slots, available_slots, status, poster_image, created_by)
    VALUES (p_name, p_max_teams, p_max_teams, 'open', p_poster_image, p_created_by)
    RETURNING
        tournaments.id,
        tournaments.name,
        tournaments.status,
        tournaments.total_slots,
        tournaments.available_slots,
        tournaments.poster_image,
        tournaments.created_by;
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
    OUT poster_image TEXT,
    OUT created_by INTEGER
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
        created_tournament.poster_image,
        created_tournament.created_by
    INTO id, name, status, total_slots, available_slots, poster_image, created_by
    FROM fn_create_tournament(p_name, p_max_teams, p_poster_image, p_actor_id) AS created_tournament;
    COMMIT;
END;
$$;

-- ----------------------------------------------------------------------------
-- [2] pr_get_tournaments (publik) & pr_get_admin_tournaments (khusus pembuat)
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS pr_get_tournaments(REFCURSOR);
CREATE PROCEDURE pr_get_tournaments(
    IN p_cursor REFCURSOR DEFAULT 'tournaments_cursor'
)
LANGUAGE plpgsql
AS $$
BEGIN
    OPEN p_cursor FOR
        SELECT id, name, status, total_slots, available_slots, poster_image, created_by
        FROM vw_tournaments
        ORDER BY created_at DESC, id DESC;
END;
$$;

DROP PROCEDURE IF EXISTS pr_get_admin_tournaments(INTEGER, REFCURSOR);
CREATE PROCEDURE pr_get_admin_tournaments(
    IN p_actor_id INTEGER,
    IN p_cursor REFCURSOR DEFAULT 'admin_tournaments_cursor'
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengakses daftar turnamen admin'
            USING ERRCODE = '42501';
    END IF;

    OPEN p_cursor FOR
        SELECT id, name, status, total_slots, available_slots, poster_image, created_by
        FROM vw_tournaments
        WHERE created_by = p_actor_id
        ORDER BY created_at DESC, id DESC;
END;
$$;

-- ----------------------------------------------------------------------------
-- [3] pr_update_tournament: Hanya admin pembuat turnamen yang bisa mengedit
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN);
CREATE PROCEDURE pr_update_tournament(
    IN p_actor_id INTEGER,
    IN p_tournament_id INTEGER,
    IN p_name TEXT,
    IN p_max_teams INTEGER,
    IN p_status TEXT,
    IN p_poster_image TEXT,
    IN p_clear_poster BOOLEAN,
    OUT id INTEGER,
    OUT name VARCHAR,
    OUT status VARCHAR,
    OUT total_slots INTEGER,
    OUT available_slots INTEGER,
    OUT poster_image TEXT,
    OUT created_by INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_created_by INTEGER;
    v_registered_count INTEGER;
    v_clean_status TEXT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola turnamen'
            USING ERRCODE = '42501';
    END IF;

    SELECT tournaments.created_by
    INTO v_created_by
    FROM tournaments
    WHERE tournaments.id = p_tournament_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Turnamen tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat mengubah turnamen ini'
            USING ERRCODE = '42501';
    END IF;

    IF p_max_teams IS NULL OR p_max_teams <= 0 THEN
        RAISE EXCEPTION 'Jumlah maksimal tim harus lebih dari 0'
            USING ERRCODE = '22023';
    END IF;

    v_clean_status := LOWER(BTRIM(COALESCE(p_status, 'open')));
    IF v_clean_status NOT IN ('open', 'ongoing', 'completed', 'closed') THEN
        RAISE EXCEPTION 'Status turnamen tidak valid (gunakan: open, ongoing, completed, atau closed)'
            USING ERRCODE = '22023';
    END IF;

    SELECT COUNT(*)::INTEGER
    INTO v_registered_count
    FROM tournament_registrations
    WHERE tournament_id = p_tournament_id;

    IF p_max_teams < v_registered_count THEN
        RAISE EXCEPTION 'Kuota maksimal tim (%) tidak boleh kurang dari jumlah tim yang sudah terdaftar (%)',
            p_max_teams, v_registered_count
            USING ERRCODE = '22023';
    END IF;

    UPDATE tournaments
    SET
        name = BTRIM(p_name),
        total_slots = p_max_teams,
        available_slots = p_max_teams - v_registered_count,
        status = v_clean_status,
        poster_image = CASE
            WHEN COALESCE(p_clear_poster, FALSE) THEN NULL
            WHEN p_poster_image IS NOT NULL THEN p_poster_image
            ELSE tournaments.poster_image
        END
    WHERE tournaments.id = p_tournament_id
    RETURNING
        tournaments.id,
        tournaments.name,
        tournaments.status,
        tournaments.total_slots,
        tournaments.available_slots,
        tournaments.poster_image,
        tournaments.created_by
    INTO id, name, status, total_slots, available_slots, poster_image, created_by;

    COMMIT;
END;
$$;

-- ----------------------------------------------------------------------------
-- [4] pr_delete_tournament: Wajib admin pembuat turnamen
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pr_delete_tournament(
    IN p_actor_id INTEGER,
    IN p_tournament_name TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tournament_id INTEGER;
    v_created_by INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola turnamen'
            USING ERRCODE = '42501';
    END IF;

    v_tournament_id := fn_tournament_id_by_name(p_tournament_name);

    SELECT created_by
    INTO v_created_by
    FROM tournaments
    WHERE id = v_tournament_id
    FOR UPDATE;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat menghapus turnamen ini'
            USING ERRCODE = '42501';
    END IF;

    PERFORM fn_delete_tournament(v_tournament_id);
    COMMIT;
END;
$$;

-- ----------------------------------------------------------------------------
-- [5] Ownership guard pada manajemen match (create, schedule, result)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pr_create_match(
    IN p_actor_id INTEGER,
    IN p_tournament_name TEXT,
    IN p_team_a_name TEXT,
    IN p_team_b_name TEXT,
    IN p_round_number INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tournament_id INTEGER;
    v_created_by INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    v_tournament_id := fn_tournament_id_by_name(p_tournament_name);

    SELECT created_by INTO v_created_by
    FROM tournaments
    WHERE id = v_tournament_id;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat membuat pertandingan pada turnamen ini'
            USING ERRCODE = '42501';
    END IF;

    PERFORM fn_create_match(
        v_tournament_id,
        CASE
            WHEN p_team_a_name IS NULL THEN NULL
            ELSE fn_team_id_by_name(p_team_a_name)
        END,
        CASE
            WHEN p_team_b_name IS NULL THEN NULL
            ELSE fn_team_id_by_name(p_team_b_name)
        END,
        p_round_number
    );
    COMMIT;
END;
$$;

CREATE OR REPLACE PROCEDURE pr_update_match_schedule(
    IN p_actor_id INTEGER,
    IN p_match_id INTEGER,
    IN p_schedule_time TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_created_by INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT t.created_by
    INTO v_created_by
    FROM matches m
    JOIN tournaments t ON t.id = m.tournament_id
    WHERE m.id = p_match_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Match % tidak ditemukan', p_match_id
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat mengubah jadwal pertandingan ini'
            USING ERRCODE = '42501';
    END IF;

    IF NOT fn_update_match_schedule(p_match_id, p_schedule_time) THEN
        RAISE EXCEPTION 'Match % tidak ditemukan', p_match_id;
    END IF;
    COMMIT;
END;
$$;

CREATE OR REPLACE PROCEDURE pr_get_match_id_by_tournament_and_team(
    IN p_actor_id INTEGER,
    IN p_tournament_name TEXT,
    IN p_team_name TEXT,
    OUT match_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tournament_id INTEGER;
    v_created_by INTEGER;
    v_team_id INTEGER;
    v_match_count BIGINT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    v_tournament_id := fn_tournament_id_by_name(p_tournament_name);

    SELECT created_by INTO v_created_by
    FROM tournaments
    WHERE id = v_tournament_id;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat mengelola pertandingan pada turnamen ini'
            USING ERRCODE = '42501';
    END IF;

    v_team_id := fn_team_id_by_name(p_team_name);

    SELECT COUNT(*), MIN(matches.id)
    INTO v_match_count, match_id
    FROM matches
    WHERE matches.tournament_id = v_tournament_id
      AND (matches.team_a_id = v_team_id OR matches.team_b_id = v_team_id);

    IF v_match_count = 0 THEN
        RAISE EXCEPTION 'Match untuk tim "%" pada turnamen "%" tidak ditemukan', p_team_name, p_tournament_name
            USING ERRCODE = 'P0002';
    END IF;

    IF v_match_count > 1 THEN
        RAISE EXCEPTION 'Terdapat lebih dari satu match untuk tim "%" pada turnamen "%"', p_team_name, p_tournament_name
            USING ERRCODE = '21000';
    END IF;
END;
$$;

DROP PROCEDURE IF EXISTS pr_set_match_result(INTEGER, INTEGER, TEXT);
CREATE PROCEDURE pr_set_match_result(
    IN p_actor_id INTEGER,
    IN p_match_id INTEGER,
    IN p_winner_team_name TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_team_a_id INTEGER;
    v_team_b_id INTEGER;
    v_winner_id INTEGER;
    v_match_status VARCHAR(50);
    v_created_by INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE id = p_actor_id AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT m.team_a_id, m.team_b_id, m.status, t.created_by
    INTO v_team_a_id, v_team_b_id, v_match_status, v_created_by
    FROM matches m
    JOIN tournaments t ON t.id = m.tournament_id
    WHERE m.id = p_match_id
    FOR UPDATE OF m;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pertandingan tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat mencatat hasil pertandingan ini'
            USING ERRCODE = '42501';
    END IF;

    IF v_match_status = 'completed' THEN
        RAISE EXCEPTION 'Pertandingan ini sudah selesai dan hasilnya tidak dapat diubah'
            USING ERRCODE = '22023';
    END IF;

    v_winner_id := fn_team_id_by_name(p_winner_team_name);
    IF v_winner_id IS DISTINCT FROM v_team_a_id
       AND v_winner_id IS DISTINCT FROM v_team_b_id THEN
        RAISE EXCEPTION 'Pemenang harus merupakan salah satu tim yang bertanding'
            USING ERRCODE = '22023';
    END IF;

    UPDATE matches
    SET winner_id = v_winner_id, status = 'completed'
    WHERE id = p_match_id;
    COMMIT;
END;
$$;

-- ----------------------------------------------------------------------------
-- Berikan hak akses ke role aplikasi esport_app
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'esport_app') THEN
        GRANT EXECUTE ON PROCEDURE pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournaments(REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_admin_tournaments(INTEGER, REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_delete_tournament(INTEGER, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_create_match(INTEGER, TEXT, TEXT, TEXT, INTEGER) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_update_match_schedule(INTEGER, INTEGER, TIMESTAMP) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_match_id_by_tournament_and_team(INTEGER, TEXT, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_set_match_result(INTEGER, INTEGER, TEXT) TO esport_app;
        GRANT SELECT ON vw_tournaments TO esport_app;
    END IF;
END
$$;
