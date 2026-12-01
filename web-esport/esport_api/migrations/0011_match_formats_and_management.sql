-- ============================================================================
-- Migration 0011: Multi-Format Tournament & Match Management System
-- Mendukung 3 mode permainan:
--   1. squad_vs_squad  (Team Head-to-Head: BO1/BO3/BO5, skor, bracket)
--   2. single_player   (Solo 1v1: daftar langsung tanpa tim, BO1/BO3/BO5, bracket)
--   3. battle_royale   (Multi-participant Lobby Solo/Squad: placement + kills -> leaderboard)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- [1] Perbarui tabel tournaments: format pertandingan, tipe peserta, ukuran tim, aturan poin
-- ----------------------------------------------------------------------------
ALTER TABLE tournaments
    ADD COLUMN IF NOT EXISTS match_format VARCHAR(32) NOT NULL DEFAULT 'squad_vs_squad',
    ADD COLUMN IF NOT EXISTS participant_type VARCHAR(16) NOT NULL DEFAULT 'team',
    ADD COLUMN IF NOT EXISTS team_size INTEGER NOT NULL DEFAULT 5,
    ADD COLUMN IF NOT EXISTS scoring_rules JSONB NOT NULL DEFAULT '{"kill_points": 1, "placement_points": [10, 6, 5, 4, 3, 2, 1, 1]}'::jsonb;

ALTER TABLE tournaments DROP CONSTRAINT IF EXISTS chk_tournaments_status;
ALTER TABLE tournaments
    ADD CONSTRAINT chk_tournaments_status
        CHECK (status IN ('open', 'ongoing', 'completed', 'closed', 'cancelled'));

ALTER TABLE tournaments DROP CONSTRAINT IF EXISTS chk_tournaments_match_format;
ALTER TABLE tournaments
    ADD CONSTRAINT chk_tournaments_match_format
        CHECK (match_format IN ('squad_vs_squad', 'single_player', 'battle_royale'));

ALTER TABLE tournaments DROP CONSTRAINT IF EXISTS chk_tournaments_participant_type;
ALTER TABLE tournaments
    ADD CONSTRAINT chk_tournaments_participant_type
        CHECK (participant_type IN ('team', 'solo'));

ALTER TABLE tournaments DROP CONSTRAINT IF EXISTS chk_tournaments_format_participant;
ALTER TABLE tournaments
    ADD CONSTRAINT chk_tournaments_format_participant
        CHECK (
            (match_format = 'squad_vs_squad' AND participant_type = 'team')
            OR (match_format = 'single_player' AND participant_type = 'solo')
            OR (match_format = 'battle_royale' AND participant_type IN ('team', 'solo'))
        );

ALTER TABLE tournaments DROP CONSTRAINT IF EXISTS chk_tournaments_team_size;
ALTER TABLE tournaments
    ADD CONSTRAINT chk_tournaments_team_size
        CHECK (team_size >= 1 AND team_size <= 20);

-- ----------------------------------------------------------------------------
-- [2] Perbarui tabel tournament_registrations: dukung pendaftaran solo (user_id)
-- ----------------------------------------------------------------------------
ALTER TABLE tournament_registrations
    ADD COLUMN IF NOT EXISTS user_id INTEGER REFERENCES users(id) ON DELETE CASCADE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_tournament_registrations_solo
    ON tournament_registrations (tournament_id, user_id)
    WHERE user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_tournament_registrations_user_id
    ON tournament_registrations (user_id);

ALTER TABLE tournament_registrations DROP CONSTRAINT IF EXISTS chk_tournament_registration_participant;
ALTER TABLE tournament_registrations
    ADD CONSTRAINT chk_tournament_registration_participant
        CHECK (
            (team_id IS NOT NULL AND user_id IS NULL)
            OR (team_id IS NULL AND user_id IS NOT NULL)
        );

-- ----------------------------------------------------------------------------
-- [3] Perbarui tabel matches: dukung solo 1v1, skor, Best-of, dan nama lobby BR
-- ----------------------------------------------------------------------------
ALTER TABLE matches
    ADD COLUMN IF NOT EXISTS player_a_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS player_b_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS winner_user_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS score_a INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS score_b INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS best_of INTEGER NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS lobby_name VARCHAR(120);

ALTER TABLE matches DROP CONSTRAINT IF EXISTS chk_matches_distinct_players;
ALTER TABLE matches
    ADD CONSTRAINT chk_matches_distinct_players
        CHECK (player_a_id IS NULL OR player_b_id IS NULL OR player_a_id <> player_b_id);

ALTER TABLE matches DROP CONSTRAINT IF EXISTS chk_matches_scores_non_negative;
ALTER TABLE matches
    ADD CONSTRAINT chk_matches_scores_non_negative
        CHECK (score_a >= 0 AND score_b >= 0);

ALTER TABLE matches DROP CONSTRAINT IF EXISTS chk_matches_best_of;
ALTER TABLE matches
    ADD CONSTRAINT chk_matches_best_of
        CHECK (best_of IN (1, 3, 5, 7));

CREATE INDEX IF NOT EXISTS idx_matches_player_a_id ON matches (player_a_id);
CREATE INDEX IF NOT EXISTS idx_matches_player_b_id ON matches (player_b_id);
CREATE INDEX IF NOT EXISTS idx_matches_winner_user_id ON matches (winner_user_id);

-- ----------------------------------------------------------------------------
-- [4] Tabel baru match_participants: hasil lobby Battle Royale (placement + kills)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS match_participants (
    id SERIAL PRIMARY KEY,
    match_id INTEGER NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
    team_id INTEGER REFERENCES teams(id) ON DELETE SET NULL,
    user_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
    placement INTEGER CHECK (placement IS NULL OR placement > 0),
    kills INTEGER NOT NULL DEFAULT 0 CHECK (kills >= 0),
    placement_points INTEGER NOT NULL DEFAULT 0,
    kill_points INTEGER NOT NULL DEFAULT 0,
    total_points INTEGER NOT NULL DEFAULT 0,
    CHECK (
        (team_id IS NOT NULL AND user_id IS NULL)
        OR (team_id IS NULL AND user_id IS NOT NULL)
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_match_participants_team
    ON match_participants (match_id, team_id)
    WHERE team_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_match_participants_user
    ON match_participants (match_id, user_id)
    WHERE user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_match_participants_match_rank
    ON match_participants (match_id, placement ASC NULLS LAST, total_points DESC);

-- ----------------------------------------------------------------------------
-- [5] Perbarui Views
-- ----------------------------------------------------------------------------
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
    t.scoring_rules
FROM tournaments AS t;

DROP VIEW IF EXISTS vw_tournament_participants;
CREATE VIEW vw_tournament_participants AS
SELECT
    tr.tournament_id,
    COALESCE(tr.team_id, tr.user_id) AS participant_id,
    CASE WHEN tr.team_id IS NOT NULL THEN 'team' ELSE 'solo' END AS participant_type,
    COALESCE(tm.name, u.username) AS name,
    tm.captain_id,
    cap.username AS captain_username,
    u.mmr_point,
    tr.registered_at
FROM tournament_registrations tr
LEFT JOIN teams tm ON tm.id = tr.team_id
LEFT JOIN users cap ON cap.id = tm.captain_id
LEFT JOIN users u ON u.id = tr.user_id;

DROP VIEW IF EXISTS vw_match_schedule;
CREATE VIEW vw_match_schedule AS
SELECT
    m.id,
    m.tournament_id,
    t.match_format,
    t.participant_type,
    m.round_number,
    COALESCE(ta.name, ua.username) AS team1_name,
    COALESCE(tb.name, ub.username) AS team2_name,
    m.score_a,
    m.score_b,
    m.best_of,
    m.lobby_name,
    m.schedule_time,
    m.status,
    COALESCE(tw.name, uw.username) AS winner_name
FROM matches m
JOIN tournaments t ON t.id = m.tournament_id
LEFT JOIN teams ta ON ta.id = m.team_a_id
LEFT JOIN teams tb ON tb.id = m.team_b_id
LEFT JOIN teams tw ON tw.id = m.winner_id
LEFT JOIN users ua ON ua.id = m.player_a_id
LEFT JOIN users ub ON ub.id = m.player_b_id
LEFT JOIN users uw ON uw.id = m.winner_user_id;

-- ----------------------------------------------------------------------------
-- [6] Perbarui fn_create_tournament, pr_create_tournament, pr_update_tournament
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT);
DROP PROCEDURE IF EXISTS pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT, TEXT, TEXT, INTEGER);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, TEXT, INTEGER);
DROP FUNCTION IF EXISTS fn_create_tournament(TEXT, INTEGER, TEXT, INTEGER, TEXT, TEXT, INTEGER);

CREATE FUNCTION fn_create_tournament(
    p_name TEXT,
    p_max_teams INTEGER,
    p_poster_image TEXT DEFAULT NULL,
    p_created_by INTEGER DEFAULT NULL,
    p_match_format TEXT DEFAULT 'squad_vs_squad',
    p_participant_type TEXT DEFAULT 'team',
    p_team_size INTEGER DEFAULT 5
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
    team_size INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_format TEXT;
    v_ptype TEXT;
    v_tsize INTEGER;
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

    RETURN QUERY
    INSERT INTO tournaments (
        name, total_slots, available_slots, status, poster_image, created_by,
        match_format, participant_type, team_size
    )
    VALUES (
        BTRIM(p_name), p_max_teams, p_max_teams, 'open', p_poster_image, p_created_by,
        v_format, v_ptype, v_tsize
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
        tournaments.team_size;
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
    OUT id INTEGER,
    OUT name VARCHAR,
    OUT status VARCHAR,
    OUT total_slots INTEGER,
    OUT available_slots INTEGER,
    OUT poster_image TEXT,
    OUT created_by INTEGER,
    OUT match_format VARCHAR,
    OUT participant_type VARCHAR,
    OUT team_size INTEGER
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
        ct.poster_image, ct.created_by, ct.match_format, ct.participant_type, ct.team_size
    INTO id, name, status, total_slots, available_slots,
         poster_image, created_by, match_format, participant_type, team_size
    FROM fn_create_tournament(
        p_name, p_max_teams, p_poster_image, p_actor_id,
        p_match_format, p_participant_type, p_team_size
    ) AS ct;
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
        SELECT id, name, status, total_slots, available_slots, poster_image, created_by,
               match_format, participant_type, team_size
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
               match_format, participant_type, team_size
        FROM vw_tournaments
        WHERE created_by = p_actor_id
        ORDER BY created_at DESC, id DESC;
END;
$$;

DROP PROCEDURE IF EXISTS pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN);
DROP PROCEDURE IF EXISTS pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER);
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
    OUT id INTEGER,
    OUT name VARCHAR,
    OUT status VARCHAR,
    OUT total_slots INTEGER,
    OUT available_slots INTEGER,
    OUT poster_image TEXT,
    OUT created_by INTEGER,
    OUT match_format VARCHAR,
    OUT participant_type VARCHAR,
    OUT team_size INTEGER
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
        tournaments.team_size
    INTO id, name, status, total_slots, available_slots,
         poster_image, created_by, match_format, participant_type, team_size;

    COMMIT;
END;
$$;

-- ----------------------------------------------------------------------------
-- [7] Pendaftaran Tim & Solo Player ke Turnamen + Daftar Peserta Terpadu
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pr_register_team_to_tournament(
    IN p_actor_id INTEGER,
    IN p_tournament_name TEXT,
    IN p_team_name TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tournament_id INTEGER;
    v_ptype VARCHAR(16);
    v_status VARCHAR(50);
    v_team_id INTEGER;
    v_captain_id INTEGER;
BEGIN
    v_tournament_id := fn_tournament_id_by_name(p_tournament_name);

    SELECT participant_type, status
    INTO v_ptype, v_status
    FROM tournaments
    WHERE id = v_tournament_id;

    IF v_ptype <> 'team' THEN
        RAISE EXCEPTION 'Turnamen ini khusus mode Solo Player; daftar langsung tanpa tim'
            USING ERRCODE = '22023';
    END IF;

    IF v_status <> 'open' THEN
        RAISE EXCEPTION 'Pendaftaran untuk turnamen ini sudah ditutup'
            USING ERRCODE = '22023';
    END IF;

    SELECT id, captain_id
    INTO v_team_id, v_captain_id
    FROM teams
    WHERE name = p_team_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tim tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_captain_id IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya kapten tim yang dapat mendaftarkan tim ini'
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO tournament_registrations (tournament_id, team_id)
    VALUES (v_tournament_id, v_team_id);

    COMMIT;
END;
$$;

DROP PROCEDURE IF EXISTS pr_register_solo_to_tournament(INTEGER, TEXT);
CREATE PROCEDURE pr_register_solo_to_tournament(
    IN p_actor_id INTEGER,
    IN p_tournament_name TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tournament_id INTEGER;
    v_ptype VARCHAR(16);
    v_status VARCHAR(50);
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id = p_actor_id) THEN
        RAISE EXCEPTION 'Akun pemain tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    v_tournament_id := fn_tournament_id_by_name(p_tournament_name);

    SELECT participant_type, status
    INTO v_ptype, v_status
    FROM tournaments
    WHERE id = v_tournament_id;

    IF v_ptype <> 'solo' THEN
        RAISE EXCEPTION 'Turnamen ini khusus mode Tim/Squad; daftarkan melalui kapten tim'
            USING ERRCODE = '22023';
    END IF;

    IF v_status <> 'open' THEN
        RAISE EXCEPTION 'Pendaftaran untuk turnamen ini sudah ditutup'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO tournament_registrations (tournament_id, user_id)
    VALUES (v_tournament_id, p_actor_id);

    COMMIT;
END;
$$;

-- pr_get_tournament_teams tetap kompatibel: kembalikan tim ATAU pemain solo
DROP PROCEDURE IF EXISTS pr_get_tournament_teams(INTEGER, REFCURSOR);
CREATE PROCEDURE pr_get_tournament_teams(
    IN  p_tournament_id INTEGER,
    IN  p_cursor        REFCURSOR DEFAULT 'tournament_teams_cursor'
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM tournaments WHERE id = p_tournament_id) THEN
        RAISE EXCEPTION 'Turnamen tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    OPEN p_cursor FOR
        SELECT
            participant_id AS team_id,
            name AS team_name,
            COALESCE(captain_id, participant_id) AS captain_id,
            COALESCE(captain_username, name) AS captain_username,
            participant_type,
            mmr_point,
            registered_at::TEXT AS registered_at
        FROM vw_tournament_participants
        WHERE tournament_id = p_tournament_id
        ORDER BY registered_at ASC, participant_id ASC;
END;
$$;

-- ----------------------------------------------------------------------------
-- [8] Manajemen Pertandingan 3 Mode (Create Match v2, Auto Bracket, H2H Result, BR Result, Delete)
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS pr_create_match_v2(INTEGER, INTEGER, TEXT, TEXT, INTEGER, INTEGER, TIMESTAMP, TEXT);
CREATE PROCEDURE pr_create_match_v2(
    IN p_actor_id INTEGER,
    IN p_tournament_id INTEGER,
    IN p_participant_a_name TEXT,
    IN p_participant_b_name TEXT,
    IN p_round_number INTEGER,
    IN p_best_of INTEGER,
    IN p_schedule_time TIMESTAMP,
    IN p_lobby_name TEXT,
    OUT match_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_created_by INTEGER;
    v_format VARCHAR(32);
    v_ptype VARCHAR(16);
    v_team_a_id INTEGER;
    v_team_b_id INTEGER;
    v_player_a_id INTEGER;
    v_player_b_id INTEGER;
    v_clean_bo INTEGER;
    v_clean_round INTEGER;
    v_lobby_label VARCHAR(120);
    v_existing_lobbies INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE id = p_actor_id AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT created_by, match_format, participant_type
    INTO v_created_by, v_format, v_ptype
    FROM tournaments
    WHERE id = p_tournament_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Turnamen tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat membuat pertandingan pada turnamen ini'
            USING ERRCODE = '42501';
    END IF;

    v_clean_round := GREATEST(1, COALESCE(p_round_number, 1));
    v_clean_bo := CASE WHEN COALESCE(p_best_of, 1) IN (1, 3, 5, 7) THEN COALESCE(p_best_of, 1) ELSE 1 END;

    IF v_format = 'squad_vs_squad' THEN
        IF p_participant_a_name IS NULL OR BTRIM(p_participant_a_name) = ''
           OR p_participant_b_name IS NULL OR BTRIM(p_participant_b_name) = '' THEN
            RAISE EXCEPTION 'Tim 1 dan Tim 2 wajib dipilih'
                USING ERRCODE = '22023';
        END IF;

        v_team_a_id := fn_team_id_by_name(BTRIM(p_participant_a_name));
        v_team_b_id := fn_team_id_by_name(BTRIM(p_participant_b_name));

        IF v_team_a_id = v_team_b_id THEN
            RAISE EXCEPTION 'Tim 1 dan Tim 2 tidak boleh sama'
                USING ERRCODE = '22023';
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM tournament_registrations
            WHERE tournament_id = p_tournament_id AND team_id = v_team_a_id
        ) THEN
            RAISE EXCEPTION 'Tim 1 belum terdaftar pada turnamen ini'
                USING ERRCODE = '23503';
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM tournament_registrations
            WHERE tournament_id = p_tournament_id AND team_id = v_team_b_id
        ) THEN
            RAISE EXCEPTION 'Tim 2 belum terdaftar pada turnamen ini'
                USING ERRCODE = '23503';
        END IF;

        INSERT INTO matches (
            tournament_id, team_a_id, team_b_id, round_number, best_of, schedule_time, lobby_name, status
        )
        VALUES (
            p_tournament_id, v_team_a_id, v_team_b_id, v_clean_round, v_clean_bo,
            p_schedule_time, NULLIF(BTRIM(COALESCE(p_lobby_name, '')), ''), 'scheduled'
        )
        RETURNING matches.id INTO match_id;

    ELSIF v_format = 'single_player' THEN
        IF p_participant_a_name IS NULL OR BTRIM(p_participant_a_name) = ''
           OR p_participant_b_name IS NULL OR BTRIM(p_participant_b_name) = '' THEN
            RAISE EXCEPTION 'Pemain 1 dan Pemain 2 wajib dipilih'
                USING ERRCODE = '22023';
        END IF;

        SELECT id INTO v_player_a_id FROM users WHERE username = BTRIM(p_participant_a_name);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Pemain 1 tidak ditemukan' USING ERRCODE = 'P0002';
        END IF;

        SELECT id INTO v_player_b_id FROM users WHERE username = BTRIM(p_participant_b_name);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Pemain 2 tidak ditemukan' USING ERRCODE = 'P0002';
        END IF;

        IF v_player_a_id = v_player_b_id THEN
            RAISE EXCEPTION 'Pemain 1 dan Pemain 2 tidak boleh sama'
                USING ERRCODE = '22023';
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM tournament_registrations
            WHERE tournament_id = p_tournament_id AND user_id = v_player_a_id
        ) THEN
            RAISE EXCEPTION 'Pemain 1 belum terdaftar pada turnamen ini'
                USING ERRCODE = '23503';
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM tournament_registrations
            WHERE tournament_id = p_tournament_id AND user_id = v_player_b_id
        ) THEN
            RAISE EXCEPTION 'Pemain 2 belum terdaftar pada turnamen ini'
                USING ERRCODE = '23503';
        END IF;

        INSERT INTO matches (
            tournament_id, player_a_id, player_b_id, round_number, best_of, schedule_time, lobby_name, status
        )
        VALUES (
            p_tournament_id, v_player_a_id, v_player_b_id, v_clean_round, v_clean_bo,
            p_schedule_time, NULLIF(BTRIM(COALESCE(p_lobby_name, '')), ''), 'scheduled'
        )
        RETURNING matches.id INTO match_id;

    ELSE
        -- battle_royale: buat Lobby Match + masukkan seluruh peserta terdaftar
        SELECT COUNT(*)::INTEGER INTO v_existing_lobbies
        FROM matches
        WHERE tournament_id = p_tournament_id;

        v_lobby_label := COALESCE(
            NULLIF(BTRIM(COALESCE(p_lobby_name, '')), ''),
            'Match Lobby #' || (v_existing_lobbies + 1)
        );

        INSERT INTO matches (
            tournament_id, round_number, best_of, schedule_time, lobby_name, status
        )
        VALUES (
            p_tournament_id, v_clean_round, 1, p_schedule_time, v_lobby_label, 'scheduled'
        )
        RETURNING matches.id INTO match_id;

        IF v_ptype = 'team' THEN
            INSERT INTO match_participants (match_id, team_id)
            SELECT match_id, tr.team_id
            FROM tournament_registrations tr
            WHERE tr.tournament_id = p_tournament_id
              AND tr.team_id IS NOT NULL
            ORDER BY tr.registered_at ASC, tr.id ASC;
        ELSE
            INSERT INTO match_participants (match_id, user_id)
            SELECT match_id, tr.user_id
            FROM tournament_registrations tr
            WHERE tr.tournament_id = p_tournament_id
              AND tr.user_id IS NOT NULL
            ORDER BY tr.registered_at ASC, tr.id ASC;
        END IF;
    END IF;

    COMMIT;
END;
$$;

-- Auto-Generate Bracket (H2H Ronde 1 dari peserta terdaftar, Ronde N>1 dari pemenang Ronde N-1)
-- Untuk Battle Royale: buat 1 Lobby baru yang otomatis berisi semua peserta terdaftar
DROP PROCEDURE IF EXISTS pr_generate_bracket(INTEGER, INTEGER, INTEGER, INTEGER);
CREATE PROCEDURE pr_generate_bracket(
    IN p_actor_id INTEGER,
    IN p_tournament_id INTEGER,
    IN p_round_number INTEGER,
    IN p_best_of INTEGER,
    OUT created_count INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_created_by INTEGER;
    v_format VARCHAR(32);
    v_ptype VARCHAR(16);
    v_clean_round INTEGER;
    v_clean_bo INTEGER;
    v_ids INTEGER[];
    v_len INTEGER;
    v_idx INTEGER;
    v_new_match_id INTEGER;
    v_existing_lobbies INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE id = p_actor_id AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT created_by, match_format, participant_type
    INTO v_created_by, v_format, v_ptype
    FROM tournaments
    WHERE id = p_tournament_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Turnamen tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat membuat bracket turnamen ini'
            USING ERRCODE = '42501';
    END IF;

    v_clean_round := GREATEST(1, COALESCE(p_round_number, 1));
    v_clean_bo := CASE WHEN COALESCE(p_best_of, 1) IN (1, 3, 5, 7) THEN COALESCE(p_best_of, 1) ELSE 1 END;
    created_count := 0;

    IF v_format = 'battle_royale' THEN
        SELECT COUNT(*)::INTEGER INTO v_len
        FROM tournament_registrations
        WHERE tournament_id = p_tournament_id;

        IF v_len < 2 THEN
            RAISE EXCEPTION 'Minimal 2 peserta terdaftar untuk membuat lobby Battle Royale'
                USING ERRCODE = '22023';
        END IF;

        SELECT COUNT(*)::INTEGER INTO v_existing_lobbies
        FROM matches
        WHERE tournament_id = p_tournament_id;

        INSERT INTO matches (tournament_id, round_number, best_of, lobby_name, status)
        VALUES (p_tournament_id, v_clean_round, 1, 'Match Lobby #' || (v_existing_lobbies + 1), 'scheduled')
        RETURNING id INTO v_new_match_id;

        IF v_ptype = 'team' THEN
            INSERT INTO match_participants (match_id, team_id)
            SELECT v_new_match_id, tr.team_id
            FROM tournament_registrations tr
            WHERE tr.tournament_id = p_tournament_id AND tr.team_id IS NOT NULL
            ORDER BY tr.registered_at ASC, tr.id ASC;
        ELSE
            INSERT INTO match_participants (match_id, user_id)
            SELECT v_new_match_id, tr.user_id
            FROM tournament_registrations tr
            WHERE tr.tournament_id = p_tournament_id AND tr.user_id IS NOT NULL
            ORDER BY tr.registered_at ASC, tr.id ASC;
        END IF;

        created_count := 1;
        COMMIT;
        RETURN;
    END IF;

    -- Cegah duplikasi jika ronde ini sudah punya match
    IF EXISTS (
        SELECT 1 FROM matches
        WHERE tournament_id = p_tournament_id AND round_number = v_clean_round
    ) THEN
        RAISE EXCEPTION 'Ronde % sudah memiliki pertandingan. Hapus dulu atau pilih ronde berikutnya.', v_clean_round
            USING ERRCODE = '22023';
    END IF;

    IF v_clean_round = 1 THEN
        IF v_format = 'squad_vs_squad' THEN
            SELECT ARRAY_AGG(tr.team_id ORDER BY tr.registered_at ASC, tr.id ASC)
            INTO v_ids
            FROM tournament_registrations tr
            WHERE tr.tournament_id = p_tournament_id AND tr.team_id IS NOT NULL;
        ELSE
            SELECT ARRAY_AGG(tr.user_id ORDER BY tr.registered_at ASC, tr.id ASC)
            INTO v_ids
            FROM tournament_registrations tr
            WHERE tr.tournament_id = p_tournament_id AND tr.user_id IS NOT NULL;
        END IF;
    ELSE
        IF v_format = 'squad_vs_squad' THEN
            SELECT ARRAY_AGG(m.winner_id ORDER BY m.id ASC)
            INTO v_ids
            FROM matches m
            WHERE m.tournament_id = p_tournament_id
              AND m.round_number = v_clean_round - 1
              AND m.winner_id IS NOT NULL;
        ELSE
            SELECT ARRAY_AGG(m.winner_user_id ORDER BY m.id ASC)
            INTO v_ids
            FROM matches m
            WHERE m.tournament_id = p_tournament_id
              AND m.round_number = v_clean_round - 1
              AND m.winner_user_id IS NOT NULL;
        END IF;
    END IF;

    v_len := COALESCE(array_length(v_ids, 1), 0);
    IF v_len < 2 THEN
        IF v_clean_round = 1 THEN
            RAISE EXCEPTION 'Minimal 2 peserta terdaftar untuk membuat bracket otomatis'
                USING ERRCODE = '22023';
        ELSE
            RAISE EXCEPTION 'Minimal 2 pemenang dari Ronde % diperlukan untuk membuat Ronde %', v_clean_round - 1, v_clean_round
                USING ERRCODE = '22023';
        END IF;
    END IF;

    v_idx := 1;
    WHILE v_idx + 1 <= v_len LOOP
        IF v_format = 'squad_vs_squad' THEN
            INSERT INTO matches (tournament_id, team_a_id, team_b_id, round_number, best_of, status)
            VALUES (p_tournament_id, v_ids[v_idx], v_ids[v_idx + 1], v_clean_round, v_clean_bo, 'scheduled');
        ELSE
            INSERT INTO matches (tournament_id, player_a_id, player_b_id, round_number, best_of, status)
            VALUES (p_tournament_id, v_ids[v_idx], v_ids[v_idx + 1], v_clean_round, v_clean_bo, 'scheduled');
        END IF;
        created_count := created_count + 1;
        v_idx := v_idx + 2;
    END LOOP;

    COMMIT;
END;
$$;

-- Catat Hasil H2H (mendukung Squad vs Squad maupun Single Player 1v1 + skor)
DROP PROCEDURE IF EXISTS pr_set_h2h_match_result(INTEGER, INTEGER, TEXT, INTEGER, INTEGER);
CREATE PROCEDURE pr_set_h2h_match_result(
    IN p_actor_id INTEGER,
    IN p_match_id INTEGER,
    IN p_winner_name TEXT,
    IN p_score_a INTEGER,
    IN p_score_b INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_format VARCHAR(32);
    v_created_by INTEGER;
    v_team_a_id INTEGER;
    v_team_b_id INTEGER;
    v_player_a_id INTEGER;
    v_player_b_id INTEGER;
    v_winner_team_id INTEGER;
    v_winner_user_id INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE id = p_actor_id AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT t.match_format, t.created_by, m.team_a_id, m.team_b_id, m.player_a_id, m.player_b_id
    INTO v_format, v_created_by, v_team_a_id, v_team_b_id, v_player_a_id, v_player_b_id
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

    IF v_format = 'battle_royale' THEN
        RAISE EXCEPTION 'Gunakan input hasil Battle Royale (placement & kills) untuk turnamen ini'
            USING ERRCODE = '22023';
    END IF;

    IF COALESCE(p_score_a, 0) < 0 OR COALESCE(p_score_b, 0) < 0 THEN
        RAISE EXCEPTION 'Skor tidak boleh bernilai negatif'
            USING ERRCODE = '22023';
    END IF;

    IF v_format = 'squad_vs_squad' THEN
        v_winner_team_id := fn_team_id_by_name(BTRIM(p_winner_name));
        IF v_winner_team_id IS DISTINCT FROM v_team_a_id
           AND v_winner_team_id IS DISTINCT FROM v_team_b_id THEN
            RAISE EXCEPTION 'Pemenang harus merupakan salah satu tim yang bertanding'
                USING ERRCODE = '22023';
        END IF;

        UPDATE matches
        SET winner_id = v_winner_team_id,
            score_a = COALESCE(p_score_a, 0),
            score_b = COALESCE(p_score_b, 0),
            status = 'completed'
        WHERE id = p_match_id;
    ELSE
        SELECT id INTO v_winner_user_id FROM users WHERE username = BTRIM(p_winner_name);
        IF NOT FOUND OR (
            v_winner_user_id IS DISTINCT FROM v_player_a_id
            AND v_winner_user_id IS DISTINCT FROM v_player_b_id
        ) THEN
            RAISE EXCEPTION 'Pemenang harus merupakan salah satu pemain yang bertanding'
                USING ERRCODE = '22023';
        END IF;

        UPDATE matches
        SET winner_user_id = v_winner_user_id,
            score_a = COALESCE(p_score_a, 0),
            score_b = COALESCE(p_score_b, 0),
            status = 'completed'
        WHERE id = p_match_id;
    END IF;

    COMMIT;
END;
$$;

-- Catat Hasil Battle Royale Lobby (placement + kills per peserta -> hitung poin otomatis)
DROP PROCEDURE IF EXISTS pr_save_br_match_results(INTEGER, INTEGER, JSONB);
CREATE PROCEDURE pr_save_br_match_results(
    IN p_actor_id INTEGER,
    IN p_match_id INTEGER,
    IN p_results JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tournament_id INTEGER;
    v_format VARCHAR(32);
    v_ptype VARCHAR(16);
    v_created_by INTEGER;
    v_rules JSONB;
    v_kill_mul INTEGER;
    v_place_arr JSONB;
    v_item JSONB;
    v_pid INTEGER;
    v_place INTEGER;
    v_kills INTEGER;
    v_place_pts INTEGER;
    v_kill_pts INTEGER;
    v_total_pts INTEGER;
    v_top_team_id INTEGER;
    v_top_user_id INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE id = p_actor_id AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT m.tournament_id, t.match_format, t.participant_type, t.created_by, t.scoring_rules
    INTO v_tournament_id, v_format, v_ptype, v_created_by, v_rules
    FROM matches m
    JOIN tournaments t ON t.id = m.tournament_id
    WHERE m.id = p_match_id
    FOR UPDATE OF m;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pertandingan tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat mencatat hasil lobby ini'
            USING ERRCODE = '42501';
    END IF;

    IF v_format <> 'battle_royale' THEN
        RAISE EXCEPTION 'Prosedur ini khusus untuk turnamen format Battle Royale'
            USING ERRCODE = '22023';
    END IF;

    IF p_results IS NULL OR jsonb_typeof(p_results) <> 'array' OR jsonb_array_length(p_results) = 0 THEN
        RAISE EXCEPTION 'Data hasil peserta Battle Royale tidak boleh kosong'
            USING ERRCODE = '22023';
    END IF;

    v_kill_mul := COALESCE((v_rules->>'kill_points')::INTEGER, 1);
    v_place_arr := COALESCE(v_rules->'placement_points', '[10, 6, 5, 4, 3, 2, 1, 1]'::jsonb);

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_results) LOOP
        v_pid := (v_item->>'participant_id')::INTEGER;
        v_place := NULLIF(v_item->>'placement', '')::INTEGER;
        v_kills := GREATEST(0, COALESCE((v_item->>'kills')::INTEGER, 0));

        IF v_pid IS NULL OR v_pid <= 0 THEN
            RAISE EXCEPTION 'ID peserta tidak valid' USING ERRCODE = '22023';
        END IF;

        IF v_place IS NOT NULL AND v_place <= 0 THEN
            RAISE EXCEPTION 'Peringkat placement harus bernilai positif (>= 1)' USING ERRCODE = '22023';
        END IF;

        IF v_place IS NOT NULL AND v_place <= jsonb_array_length(v_place_arr) THEN
            v_place_pts := COALESCE((v_place_arr->>(v_place - 1))::INTEGER, 0);
        ELSE
            v_place_pts := 0;
        END IF;

        v_kill_pts := v_kills * v_kill_mul;
        v_total_pts := v_place_pts + v_kill_pts;

        IF v_ptype = 'team' THEN
            IF NOT EXISTS (
                SELECT 1 FROM tournament_registrations
                WHERE tournament_id = v_tournament_id AND team_id = v_pid
            ) THEN
                RAISE EXCEPTION 'Tim ID % belum terdaftar pada turnamen ini', v_pid USING ERRCODE = '23503';
            END IF;

            INSERT INTO match_participants (
                match_id, team_id, placement, kills, placement_points, kill_points, total_points
            )
            VALUES (p_match_id, v_pid, v_place, v_kills, v_place_pts, v_kill_pts, v_total_pts)
            ON CONFLICT (match_id, team_id) WHERE team_id IS NOT NULL
            DO UPDATE SET
                placement = EXCLUDED.placement,
                kills = EXCLUDED.kills,
                placement_points = EXCLUDED.placement_points,
                kill_points = EXCLUDED.kill_points,
                total_points = EXCLUDED.total_points;
        ELSE
            IF NOT EXISTS (
                SELECT 1 FROM tournament_registrations
                WHERE tournament_id = v_tournament_id AND user_id = v_pid
            ) THEN
                RAISE EXCEPTION 'Player ID % belum terdaftar pada turnamen ini', v_pid USING ERRCODE = '23503';
            END IF;

            INSERT INTO match_participants (
                match_id, user_id, placement, kills, placement_points, kill_points, total_points
            )
            VALUES (p_match_id, v_pid, v_place, v_kills, v_place_pts, v_kill_pts, v_total_pts)
            ON CONFLICT (match_id, user_id) WHERE user_id IS NOT NULL
            DO UPDATE SET
                placement = EXCLUDED.placement,
                kills = EXCLUDED.kills,
                placement_points = EXCLUDED.placement_points,
                kill_points = EXCLUDED.kill_points,
                total_points = EXCLUDED.total_points;
        END IF;
    END LOOP;

    -- Tetapkan juara lobby (placement #1 atau poin tertinggi) sebagai winner match
    SELECT team_id, user_id
    INTO v_top_team_id, v_top_user_id
    FROM match_participants
    WHERE match_id = p_match_id
    ORDER BY placement ASC NULLS LAST, total_points DESC, kills DESC
    LIMIT 1;

    UPDATE matches
    SET winner_id = v_top_team_id,
        winner_user_id = v_top_user_id,
        status = 'completed'
    WHERE id = p_match_id;

    COMMIT;
END;
$$;

-- Hapus match (khusus admin pembuat turnamen)
DROP PROCEDURE IF EXISTS pr_delete_match(INTEGER, INTEGER);
CREATE PROCEDURE pr_delete_match(
    IN p_actor_id INTEGER,
    IN p_match_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_created_by INTEGER;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE id = p_actor_id AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'Hanya admin yang dapat mengelola pertandingan'
            USING ERRCODE = '42501';
    END IF;

    SELECT t.created_by
    INTO v_created_by
    FROM matches m
    JOIN tournaments t ON t.id = m.tournament_id
    WHERE m.id = p_match_id
    FOR UPDATE OF m;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pertandingan tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_created_by IS DISTINCT FROM p_actor_id THEN
        RAISE EXCEPTION 'Hanya admin pembuat turnamen yang dapat menghapus pertandingan ini'
            USING ERRCODE = '42501';
    END IF;

    DELETE FROM matches WHERE id = p_match_id;
    COMMIT;
END;
$$;

-- ----------------------------------------------------------------------------
-- [9] Read Procedures: Jadwal Pertandingan (termasuk skor, BO, lobby BR) & Leaderboard
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS pr_get_tournament_matches(INTEGER, REFCURSOR);
CREATE PROCEDURE pr_get_tournament_matches(
    IN  p_tournament_id INTEGER,
    IN  p_cursor        REFCURSOR DEFAULT 'matches_cursor'
)
LANGUAGE plpgsql
AS $$
BEGIN
    OPEN p_cursor FOR
        SELECT
            ms.id,
            ms.round_number,
            ms.match_format,
            ms.participant_type,
            ms.team1_name,
            ms.team2_name,
            ms.score_a,
            ms.score_b,
            ms.best_of,
            ms.lobby_name,
            ms.schedule_time::TEXT AS schedule_time,
            ms.status,
            ms.winner_name,
            COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'participant_id', COALESCE(mp.team_id, mp.user_id),
                            'name', COALESCE(tm.name, u.username),
                            'placement', mp.placement,
                            'kills', mp.kills,
                            'placement_points', mp.placement_points,
                            'kill_points', mp.kill_points,
                            'total_points', mp.total_points
                        )
                        ORDER BY mp.placement ASC NULLS LAST, mp.total_points DESC, mp.kills DESC, mp.id ASC
                    )::TEXT
                    FROM match_participants mp
                    LEFT JOIN teams tm ON tm.id = mp.team_id
                    LEFT JOIN users u ON u.id = mp.user_id
                    WHERE mp.match_id = ms.id
                ),
                '[]'
            ) AS lobby_results_json
        FROM vw_match_schedule ms
        WHERE ms.tournament_id = p_tournament_id
        ORDER BY ms.round_number ASC, ms.id ASC;
END;
$$;

DROP PROCEDURE IF EXISTS pr_get_tournament_leaderboard(INTEGER, REFCURSOR);
CREATE PROCEDURE pr_get_tournament_leaderboard(
    IN p_tournament_id INTEGER,
    IN p_cursor REFCURSOR DEFAULT 'leaderboard_cursor'
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_format VARCHAR(32);
    v_ptype VARCHAR(16);
BEGIN
    SELECT match_format, participant_type
    INTO v_format, v_ptype
    FROM tournaments
    WHERE id = p_tournament_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Turnamen tidak ditemukan'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_format = 'battle_royale' THEN
        OPEN p_cursor FOR
            WITH registered AS (
                SELECT
                    COALESCE(tr.team_id, tr.user_id) AS participant_id,
                    COALESCE(tm.name, u.username) AS participant_name
                FROM tournament_registrations tr
                LEFT JOIN teams tm ON tm.id = tr.team_id
                LEFT JOIN users u ON u.id = tr.user_id
                WHERE tr.tournament_id = p_tournament_id
            ),
            agg AS (
                SELECT
                    COALESCE(mp.team_id, mp.user_id) AS participant_id,
                    COUNT(DISTINCT mp.match_id) FILTER (WHERE m.status = 'completed')::INTEGER AS matches_played,
                    COUNT(*) FILTER (WHERE m.status = 'completed' AND mp.placement = 1)::INTEGER AS wins,
                    COALESCE(SUM(mp.kills) FILTER (WHERE m.status = 'completed'), 0)::INTEGER AS total_kills,
                    COALESCE(SUM(mp.placement_points) FILTER (WHERE m.status = 'completed'), 0)::INTEGER AS placement_points,
                    COALESCE(SUM(mp.kill_points) FILTER (WHERE m.status = 'completed'), 0)::INTEGER AS kill_points,
                    COALESCE(SUM(mp.total_points) FILTER (WHERE m.status = 'completed'), 0)::INTEGER AS total_points
                FROM match_participants mp
                JOIN matches m ON m.id = mp.match_id
                WHERE m.tournament_id = p_tournament_id
                GROUP BY COALESCE(mp.team_id, mp.user_id)
            )
            SELECT
                ROW_NUMBER() OVER (
                    ORDER BY COALESCE(a.total_points, 0) DESC,
                             COALESCE(a.wins, 0) DESC,
                             COALESCE(a.total_kills, 0) DESC,
                             r.participant_name ASC
                )::INTEGER AS rank,
                r.participant_id,
                r.participant_name,
                COALESCE(a.matches_played, 0)::INTEGER AS matches_played,
                COALESCE(a.wins, 0)::INTEGER AS wins,
                COALESCE(a.total_kills, 0)::INTEGER AS total_kills,
                COALESCE(a.placement_points, 0)::INTEGER AS placement_points,
                COALESCE(a.kill_points, 0)::INTEGER AS kill_points,
                COALESCE(a.total_points, 0)::INTEGER AS total_points
            FROM registered r
            LEFT JOIN agg a ON a.participant_id = r.participant_id
            ORDER BY rank ASC;
    ELSE
        -- Klasemen ringkas untuk Squad vs Squad / Single Player berdasarkan jumlah menang
        OPEN p_cursor FOR
            WITH registered AS (
                SELECT
                    COALESCE(tr.team_id, tr.user_id) AS participant_id,
                    COALESCE(tm.name, u.username) AS participant_name
                FROM tournament_registrations tr
                LEFT JOIN teams tm ON tm.id = tr.team_id
                LEFT JOIN users u ON u.id = tr.user_id
                WHERE tr.tournament_id = p_tournament_id
            ),
            agg AS (
                SELECT
                    r.participant_id,
                    COUNT(m.id) FILTER (
                        WHERE m.status = 'completed' AND (
                            (v_ptype = 'team' AND (m.team_a_id = r.participant_id OR m.team_b_id = r.participant_id))
                            OR (v_ptype = 'solo' AND (m.player_a_id = r.participant_id OR m.player_b_id = r.participant_id))
                        )
                    )::INTEGER AS matches_played,
                    COUNT(m.id) FILTER (
                        WHERE m.status = 'completed' AND (
                            (v_ptype = 'team' AND m.winner_id = r.participant_id)
                            OR (v_ptype = 'solo' AND m.winner_user_id = r.participant_id)
                        )
                    )::INTEGER AS wins
                FROM registered r
                LEFT JOIN matches m ON m.tournament_id = p_tournament_id
                GROUP BY r.participant_id
            )
            SELECT
                ROW_NUMBER() OVER (
                    ORDER BY COALESCE(a.wins, 0) DESC,
                             COALESCE(a.matches_played, 0) DESC,
                             r.participant_name ASC
                )::INTEGER AS rank,
                r.participant_id,
                r.participant_name,
                COALESCE(a.matches_played, 0)::INTEGER AS matches_played,
                COALESCE(a.wins, 0)::INTEGER AS wins,
                0::INTEGER AS total_kills,
                0::INTEGER AS placement_points,
                0::INTEGER AS kill_points,
                (COALESCE(a.wins, 0) * 3)::INTEGER AS total_points
            FROM registered r
            LEFT JOIN agg a ON a.participant_id = r.participant_id
            ORDER BY rank ASC;
    END IF;
END;
$$;

-- ----------------------------------------------------------------------------
-- [10] Hak Akses Zero-Trust untuk role aplikasi esport_app
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'esport_app') THEN
        REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public FROM esport_app;
        GRANT SELECT ON vw_tournaments TO esport_app;
        GRANT SELECT ON vw_tournament_participants TO esport_app;
        GRANT SELECT ON vw_match_schedule TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_create_tournament(INTEGER, TEXT, INTEGER, TEXT, TEXT, TEXT, INTEGER) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournaments(REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_admin_tournaments(INTEGER, REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_update_tournament(INTEGER, INTEGER, TEXT, INTEGER, TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_register_team_to_tournament(INTEGER, TEXT, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_register_solo_to_tournament(INTEGER, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournament_teams(INTEGER, REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_create_match_v2(INTEGER, INTEGER, TEXT, TEXT, INTEGER, INTEGER, TIMESTAMP, TEXT) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_generate_bracket(INTEGER, INTEGER, INTEGER, INTEGER) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_set_h2h_match_result(INTEGER, INTEGER, TEXT, INTEGER, INTEGER) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_save_br_match_results(INTEGER, INTEGER, JSONB) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_delete_match(INTEGER, INTEGER) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournament_matches(INTEGER, REFCURSOR) TO esport_app;
        GRANT EXECUTE ON PROCEDURE pr_get_tournament_leaderboard(INTEGER, REFCURSOR) TO esport_app;
    END IF;
END
$$;
