-- ============================================================================
-- Migration 0012: Tournament Description / Keterangan Turnamen
-- Menambahkan kolom opsional `description` pada tabel tournaments,
-- memperbarui view vw_tournaments serta prosedur create, get, dan update.
-- ============================================================================

ALTER TABLE tournaments
    ADD COLUMN IF NOT EXISTS description TEXT;

-- Perbarui view vw_tournaments agar menyertakan description
DROP VIEW IF EXISTS vw_tournaments;
CREATE VIEW vw_tournaments AS
SELECT
    t.id,
    t.name,
    t.status,
    t.total_slots,
    t.available_slots,
    t.created_at,
    t.poster_image,
    t.created_by,
    t.match_format,
    t.participant_type,
    t.team_size,
    t.scoring_rules,
    t.description
FROM tournaments AS t;

-- Perbarui fn_create_tournament & pr_create_tournament
DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT, TEXT, TEXT, INTEGER);
DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT, TEXT, TEXT, INTEGER, TEXT);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, TEXT, INTEGER, TEXT, TEXT, INTEGER);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, TEXT, INTEGER, TEXT, TEXT, INTEGER, TEXT);

CREATE FUNCTION fn_create_tournament(
    p_name TEXT,
    p_max_teams INTEGER,
    p_poster_image TEXT DEFAULT NULL,
    p_created_by INTEGER DEFAULT NULL,
    p_match_format TEXT DEFAULT 'squad_vs_squad',
    p_participant_type TEXT DEFAULT 'team',
    p_team_size INTEGER DEFAULT 5,
    p_description TEXT DEFAULT NULL
)
RETURNS TABLE(
    id INTEGER,
    name VARCHAR,
    status VARCHAR,
    total_slots INTEGER,
    available_slots INTEGER,
    poster_image TEXT,
    created_by INTEGER,
    match_format VARCHAR,
    participant_type VARCHAR,
    team_size INTEGER,
    description TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_format TEXT;
    v_ptype TEXT;
    v_tsize INTEGER;
    v_desc TEXT;
BEGIN
    IF p_max_teams IS NULL OR p_max_teams <= 0 THEN
        RAISE EXCEPTION 'Jumlah maksimal slot peserta harus lebih dari 0'
            USING ERRCODE = '22023';
    END IF;

    v_format := LOWER(BTRIM(COALESCE(p_match_format, 'squad_vs_squad')));
    IF v_format NOT IN ('squad_vs_squad', 'single_player', 'battle_royale') THEN
        RAISE EXCEPTION 'Format pertandingan tidak valid'
            USING ERRCODE = '22023';
    END IF;

    v_ptype := LOWER(BTRIM(COALESCE(p_participant_type, '')));
    IF v_format = 'squad_vs_squad' THEN
        v_ptype := 'team';
    ELSIF v_format = 'single_player' THEN
        v_ptype := 'solo';
    ELSE
        IF v_ptype NOT IN ('team', 'solo') THEN
            v_ptype := 'team';
        END IF;
    END IF;

    IF v_ptype = 'solo' THEN
        v_tsize := 1;
    ELSE
        v_tsize := GREATEST(2, LEAST(20, COALESCE(p_team_size, CASE WHEN v_format = 'battle_royale' THEN 4 ELSE 5 END)));
    END IF;

    v_desc := NULLIF(BTRIM(COALESCE(p_description, '')), '');

    RETURN QUERY
    INSERT INTO tournaments (
        name, total_slots, available_slots, status, poster_image, created_by,
        match_format, participant_type, team_size, description
    )
    VALUES (
        BTRIM(p_name), p_max_teams, p_max_teams, 'open', p_poster_image, p_created_by,
        v_format, v_ptype, v_tsize, v_desc
    )
    RETURNING
        tournaments.id,
        tournaments.name,
        tournaments.status,
        tournaments.total_slots,
        tournaments.available_slots,
        tournaments.poster_image,
        tournaments.created_by,
        tournaments.match_format,
        tournaments.participant_type,
        tournaments.team_size,
        tournaments.description;
END;
$$;

CREATE PROCEDURE pr_create_tournament(
    IN p_actor_id INTEGER,
    IN p_name TEXT,
    IN p_max_teams INTEGER,
    IN p_poster_image TEXT,
    IN p_match_format TEXT,
    IN p_participant_type TEXT,
    IN p_team_size INTEGER,
    IN p_description TEXT,
    OUT id INTEGER,
    OUT name VARCHAR,
    OUT status VARCHAR,
    OUT total_slots INTEGER,
    OUT available_slots INTEGER,
    OUT poster_image TEXT,
    OUT created_by INTEGER,
    OUT match_format VARCHAR,
    OUT participant_type VARCHAR,
    OUT team_size INTEGER,
    OUT description TEXT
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
        ct.id, ct.name, ct.status, ct.total_slots, ct.available_slots,
        ct.poster_image, ct.created_by, ct.match_format, ct.participant_type,
        ct.team_size, ct.description
    INTO id, name, status, total_slots, available_slots,
         poster_image, created_by, match_format, participant_type,
         team_size, description
    FROM fn_create_tournament(
        p_name, p_max_teams, p_poster_image, p_actor_id,
        p_match_format, p_participant_type, p_team_size, p_description
    ) AS ct;
    COMMIT;
END;
$$;

-- Perbarui prosedur daftar turnamen (publik & admin)
DROP PROCEDURE IF EXISTS pr_get_tournaments(REFCURSOR);
CREATE PROCEDURE pr_get_tournaments(
    IN p_cursor REFCURSOR DEFAULT 'tournaments_cursor'
)
LANGUAGE plpgsql
AS $$
BEGIN
    OPEN p_cursor FOR
        SELECT id, name, status, total_slots, available_slots, poster_image, created_by,
               match_format, participant_type, team_size, description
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
        SELECT id, name, status, total_slots, available_slots, poster_image, created_by,
               match_format, participant_type, team_size, description
        FROM vw_tournaments
        WHERE created_by = p_actor_id
        ORDER BY created_at DESC, id DESC;
END;
$$;

-- Perbarui pr_update_tournament agar mendukung pembaruan/penghapusan description
DROP PROCEDURE IF EXISTS pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER);
DROP PROCEDURE IF EXISTS pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER, TEXT, BOOLEAN);
CREATE PROCEDURE pr_update_tournament(
    IN p_actor_id INTEGER,
    IN p_tournament_id INTEGER,
    IN p_name TEXT,
    IN p_max_teams INTEGER,
    IN p_status TEXT,
    IN p_poster_image TEXT,
    IN p_clear_poster BOOLEAN,
    IN p_match_format TEXT,
    IN p_participant_type TEXT,
    IN p_team_size INTEGER,
    IN p_description TEXT,
    IN p_has_description BOOLEAN,
    OUT id INTEGER,
    OUT name VARCHAR,
    OUT status VARCHAR,
    OUT total_slots INTEGER,
    OUT available_slots INTEGER,
    OUT poster_image TEXT,
    OUT created_by INTEGER,
    OUT match_format VARCHAR,
    OUT participant_type VARCHAR,
    OUT team_size INTEGER,
    OUT description TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_created_by INTEGER;
    v_current_format VARCHAR(32);
    v_current_ptype VARCHAR(16);
    v_current_tsize INTEGER;
    v_registered_count INTEGER;
    v_match_count INTEGER;
    v_clean_status TEXT;
    v_new_format TEXT;
    v_new_ptype TEXT;
    v_new_tsize INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE users.id = p_actor_id AND users.role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola turnamen'
            USING ERRCODE = '42501';
    END IF;

    SELECT tournaments.created_by, tournaments.match_format, tournaments.participant_type, tournaments.team_size
    INTO v_created_by, v_current_format, v_current_ptype, v_current_tsize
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
        RAISE EXCEPTION 'Jumlah maksimal slot peserta harus lebih dari 0'
            USING ERRCODE = '22023';
    END IF;

    v_clean_status := LOWER(BTRIM(COALESCE(p_status, 'open')));
    IF v_clean_status NOT IN ('open', 'ongoing', 'completed', 'closed', 'cancelled') THEN
        RAISE EXCEPTION 'Status turnamen tidak valid'
            USING ERRCODE = '22023';
    END IF;

    SELECT COUNT(*)::INTEGER INTO v_registered_count
    FROM tournament_registrations
    WHERE tournament_id = p_tournament_id;

    SELECT COUNT(*)::INTEGER INTO v_match_count
    FROM matches
    WHERE tournament_id = p_tournament_id;

    IF p_max_teams < v_registered_count THEN
        RAISE EXCEPTION 'Kuota maksimal (%) tidak boleh kurang dari jumlah peserta terdaftar (%)',
            p_max_teams, v_registered_count
            USING ERRCODE = '22023';
    END IF;

    v_new_format := LOWER(BTRIM(COALESCE(NULLIF(p_match_format, ''), v_current_format)));
    IF v_new_format NOT IN ('squad_vs_squad', 'single_player', 'battle_royale') THEN
        RAISE EXCEPTION 'Format pertandingan tidak valid'
            USING ERRCODE = '22023';
    END IF;

    v_new_ptype := LOWER(BTRIM(COALESCE(NULLIF(p_participant_type, ''), v_current_ptype)));
    IF v_new_format = 'squad_vs_squad' THEN
        v_new_ptype := 'team';
    ELSIF v_new_format = 'single_player' THEN
        v_new_ptype := 'solo';
    ELSIF v_new_ptype NOT IN ('team', 'solo') THEN
        v_new_ptype := 'team';
    END IF;

    IF v_new_ptype <> v_current_ptype AND v_registered_count > 0 THEN
        RAISE EXCEPTION 'Tipe peserta (Tim/Solo) tidak dapat diubah karena sudah ada peserta terdaftar'
            USING ERRCODE = '22023';
    END IF;

    IF v_new_format <> v_current_format AND v_match_count > 0 THEN
        RAISE EXCEPTION 'Format pertandingan tidak dapat diubah karena sudah ada jadwal pertandingan'
            USING ERRCODE = '22023';
    END IF;

    IF v_new_ptype = 'solo' THEN
        v_new_tsize := 1;
    ELSE
        v_new_tsize := GREATEST(2, LEAST(20, COALESCE(p_team_size, v_current_tsize)));
    END IF;

    UPDATE tournaments
    SET
        name = BTRIM(p_name),
        total_slots = p_max_teams,
        available_slots = p_max_teams - v_registered_count,
        status = v_clean_status,
        match_format = v_new_format,
        participant_type = v_new_ptype,
        team_size = v_new_tsize,
        poster_image = CASE
            WHEN COALESCE(p_clear_poster, FALSE) THEN NULL
            WHEN p_poster_image IS NOT NULL THEN p_poster_image
            ELSE tournaments.poster_image
        END,
        description = CASE
            WHEN COALESCE(p_has_description, FALSE) THEN NULLIF(BTRIM(COALESCE(p_description, '')), '')
            ELSE tournaments.description
        END
    WHERE tournaments.id = p_tournament_id
    RETURNING
        tournaments.id,
        tournaments.name,
        tournaments.status,
        tournaments.total_slots,
        tournaments.available_slots,
        tournaments.poster_image,
        tournaments.created_by,
        tournaments.match_format,
        tournaments.participant_type,
        tournaments.team_size,
        tournaments.description
    INTO id, name, status, total_slots, available_slots,
         poster_image, created_by, match_format, participant_type,
         team_size, description;

    COMMIT;
END;
$$;

-- Hak akses Zero-Trust untuk role aplikasi esport_app (jika ada)
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'esport_app') THEN
        GRANT SELECT ON vw_tournaments TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT, TEXT, TEXT, INTEGER, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournaments(REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_admin_tournaments(INTEGER, REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER, TEXT, BOOLEAN) TO esport_app;
    END IF;
END
$$;
