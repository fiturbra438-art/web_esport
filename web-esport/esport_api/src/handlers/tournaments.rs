use axum::{
    Extension, Json,
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
};
use serde::{Deserialize, Serialize};
use sqlx::PgPool;
use sqlx::Row;

use crate::auth::Claims;

use super::response::{error_response, log_error, message};

fn valid_name(value: &str) -> bool {
    let value = value.trim();
    !value.is_empty() && value.chars().count() <= 100
}

fn valid_max_teams(max_teams: i32) -> bool {
    max_teams > 0
}

fn valid_match_format(format: &str) -> bool {
    matches!(
        format.trim().to_ascii_lowercase().as_str(),
        "squad_vs_squad" | "single_player" | "battle_royale"
    )
}

fn valid_participant_type(ptype: &str) -> bool {
    matches!(ptype.trim().to_ascii_lowercase().as_str(), "team" | "solo")
}

const MAX_POSTER_LENGTH: usize = 1_500_000;
const MAX_DESCRIPTION_LENGTH: usize = 2000;

fn valid_description(description: Option<&str>) -> bool {
    description.is_none_or(|value| value.chars().count() <= MAX_DESCRIPTION_LENGTH)
}

fn decode_base64(value: &str) -> Option<Vec<u8>> {
    if value.is_empty()
        || !value.len().is_multiple_of(4)
        || value.bytes().any(|byte| byte.is_ascii_whitespace())
    {
        return None;
    }
    let mut decoded = Vec::with_capacity(value.len() / 4 * 3);
    for (index, chunk) in value.as_bytes().as_chunks::<4>().0.iter().enumerate() {
        let mut bits = 0u32;
        let mut padding = 0;
        for &byte in chunk {
            bits <<= 6;
            match byte {
                b'A'..=b'Z' => bits |= u32::from(byte - b'A'),
                b'a'..=b'z' => bits |= u32::from(byte - b'a' + 26),
                b'0'..=b'9' => bits |= u32::from(byte - b'0' + 52),
                b'+' => bits |= 62,
                b'/' => bits |= 63,
                b'=' => padding += 1,
                _ => return None,
            }
        }
        if padding > 2
            || (padding > 0 && chunk[4 - padding..].iter().any(|&byte| byte != b'='))
            || (padding > 0 && index != value.len() / 4 - 1)
            || (padding == 1 && bits & 0xff != 0)
            || (padding == 2 && bits & 0xffff != 0)
        {
            return None;
        }
        decoded.extend([(bits >> 16) as u8, (bits >> 8) as u8, bits as u8]);
        decoded.truncate(decoded.len() - padding);
    }
    Some(decoded)
}

fn valid_poster(poster: Option<&str>) -> bool {
    let Some(value) = poster else { return true };
    if value.len() > MAX_POSTER_LENGTH {
        return false;
    }
    let Some((header, encoded)) = value.split_once(",") else {
        return false;
    };
    let mime = match header {
        "data:image/jpeg;base64" => "jpeg",
        "data:image/png;base64" => "png",
        "data:image/webp;base64" => "webp",
        _ => return false,
    };
    let Some(bytes) = decode_base64(encoded) else {
        return false;
    };
    match mime {
        "jpeg" => bytes.starts_with(&[0xff, 0xd8, 0xff]),
        "png" => bytes.starts_with(b"\x89PNG\r\n\x1a\n"),
        "webp" => bytes.len() >= 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP",
        _ => false,
    }
}

#[derive(Deserialize)]
pub struct CreateTournamentDto {
    pub name: String,
    pub max_teams: i32,
    pub poster_image: Option<String>,
    pub match_format: Option<String>,
    pub participant_type: Option<String>,
    pub team_size: Option<i32>,
    pub description: Option<String>,
}

#[derive(Deserialize)]
pub struct UpdateTournamentDto {
    pub name: String,
    pub max_teams: i32,
    pub status: Option<String>,
    pub poster_image: Option<String>,
    #[serde(default)]
    pub clear_poster: bool,
    pub match_format: Option<String>,
    pub participant_type: Option<String>,
    pub team_size: Option<i32>,
    pub description: Option<String>,
}

#[derive(Serialize, sqlx::FromRow)]
pub struct TournamentResponse {
    pub id: i32,
    pub name: String,
    pub status: Option<String>,
    pub total_slots: i32,
    pub available_slots: i32,
    pub poster_image: Option<String>,
    pub created_by: Option<i32>,
    pub match_format: String,
    pub participant_type: String,
    pub team_size: i32,
    pub description: Option<String>,
}

fn valid_status(status: &str) -> bool {
    matches!(
        status.trim().to_ascii_lowercase().as_str(),
        "open" | "ongoing" | "completed" | "closed" | "cancelled"
    )
}

pub async fn create_tournament(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Json(payload): Json<CreateTournamentDto>,
) -> impl IntoResponse {
    let actor_id = match claims.sub.parse::<i32>() {
        Ok(user_id) if user_id > 0 => user_id,
        _ => {
            return error_response(
                StatusCode::UNAUTHORIZED,
                "Identitas pengguna pada token tidak valid",
            );
        }
    };
    if !valid_name(&payload.name) || !valid_max_teams(payload.max_teams) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen wajib diisi (maksimal 100 karakter) dan kuota slot harus lebih dari 0",
        );
    }
    let match_format = payload
        .match_format
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or("squad_vs_squad")
        .to_ascii_lowercase();
    if !valid_match_format(&match_format) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Format turnamen harus squad_vs_squad, single_player, atau battle_royale",
        );
    }
    let participant_type = match match_format.as_str() {
        "squad_vs_squad" => "team".to_string(),
        "single_player" => "solo".to_string(),
        _ => {
            let raw = payload
                .participant_type
                .as_deref()
                .map(str::trim)
                .filter(|v| !v.is_empty())
                .unwrap_or("team")
                .to_ascii_lowercase();
            if !valid_participant_type(&raw) {
                return error_response(
                    StatusCode::BAD_REQUEST,
                    "Tipe peserta harus team atau solo",
                );
            }
            raw
        }
    };
    let team_size = if participant_type == "solo" {
        1
    } else {
        payload
            .team_size
            .unwrap_or(if match_format == "battle_royale" { 4 } else { 5 })
            .clamp(2, 20)
    };
    let poster_image = payload
        .poster_image
        .as_deref()
        .filter(|value| !value.trim().is_empty());
    if !valid_poster(poster_image) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Poster harus berupa gambar dan berukuran maksimal sekitar 1,5 MB",
        );
    }
    let description = payload
        .description
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty());
    if !valid_description(description) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Keterangan turnamen maksimal 2000 karakter",
        );
    }
    let tournament = match sqlx::query_as::<_, TournamentResponse>(
        "CALL pr_create_tournament($1, $2, $3, $4, $5, $6, $7, $8, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL)",
    )
    .bind(actor_id)
    .bind(payload.name.trim())
    .bind(payload.max_teams)
    .bind(poster_image)
    .bind(&match_format)
    .bind(&participant_type)
    .bind(team_size)
    .bind(description)
    .fetch_one(&pool)
    .await
    {
        Err(error) => {
            let duplicate = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .is_some_and(|code| code == "23505");
            let forbidden = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .is_some_and(|code| code == "42501");
            log_error("create_tournament", error);
            return if forbidden {
                error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin yang dapat mengelola turnamen",
                )
            } else if duplicate {
                error_response(StatusCode::CONFLICT, "Nama turnamen sudah digunakan")
            } else {
                error_response(StatusCode::BAD_REQUEST, "Gagal membuat turnamen")
            };
        }
        Ok(tournament) => tournament,
    };

    (
        StatusCode::CREATED,
        Json(serde_json::json!({"message": "Turnamen berhasil dibuat dan siap menerima pendaftaran!", "data": tournament})),
    )
        .into_response()
}

pub async fn get_tournaments(State(pool): State<PgPool>) -> impl IntoResponse {
    let mut tx = match pool.begin().await {
        Ok(tx) => tx,
        Err(error) => {
            log_error("get_tournaments_begin", error);
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil data turnamen",
            );
        }
    };

    if let Err(error) = sqlx::query("CALL pr_get_tournaments('tournaments_cursor')")
        .execute(&mut *tx)
        .await
    {
        log_error("get_tournaments_call", error);
        return error_response(
            StatusCode::INTERNAL_SERVER_ERROR,
            "Gagal mengambil data turnamen",
        );
    }

    let rows = match sqlx::query("FETCH ALL FROM tournaments_cursor")
        .fetch_all(&mut *tx)
        .await
    {
        Ok(rows) => rows,
        Err(error) => {
            log_error("get_tournaments_fetch", error);
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil data turnamen",
            );
        }
    };

    let _ = tx.commit().await;

    let tournaments: Vec<TournamentResponse> = rows
        .into_iter()
        .map(|row| TournamentResponse {
            id: row.get("id"),
            name: row.get("name"),
            status: row.get("status"),
            total_slots: row.get("total_slots"),
            available_slots: row.get("available_slots"),
            poster_image: row.get("poster_image"),
            created_by: row.get("created_by"),
            match_format: row.get("match_format"),
            participant_type: row.get("participant_type"),
            team_size: row.get("team_size"),
            description: row.get("description"),
        })
        .collect();

    (
        StatusCode::OK,
        Json(serde_json::json!({"message": "Berhasil mengambil daftar turnamen", "data": tournaments})),
    )
        .into_response()
}

pub async fn get_admin_tournaments(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
) -> impl IntoResponse {
    let actor_id = match claims.sub.parse::<i32>() {
        Ok(user_id) if user_id > 0 => user_id,
        _ => {
            return error_response(
                StatusCode::UNAUTHORIZED,
                "Identitas pengguna pada token tidak valid",
            );
        }
    };

    let mut tx = match pool.begin().await {
        Ok(tx) => tx,
        Err(error) => {
            log_error("get_admin_tournaments_begin", error);
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil data turnamen admin",
            );
        }
    };

    if let Err(error) =
        sqlx::query("CALL pr_get_admin_tournaments($1, 'admin_tournaments_cursor')")
            .bind(actor_id)
            .execute(&mut *tx)
            .await
    {
        let forbidden = error
            .as_database_error()
            .and_then(|database_error| database_error.code())
            .is_some_and(|code| code == "42501");
        log_error("get_admin_tournaments_call", error);
        let _ = tx.rollback().await;
        return if forbidden {
            error_response(
                StatusCode::FORBIDDEN,
                "Hanya admin yang dapat mengakses daftar turnamen admin",
            )
        } else {
            error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil data turnamen admin",
            )
        };
    }

    let rows = match sqlx::query("FETCH ALL FROM admin_tournaments_cursor")
        .fetch_all(&mut *tx)
        .await
    {
        Ok(rows) => rows,
        Err(error) => {
            log_error("get_admin_tournaments_fetch", error);
            let _ = tx.rollback().await;
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil data turnamen admin",
            );
        }
    };

    let _ = tx.commit().await;

    let tournaments: Vec<TournamentResponse> = rows
        .into_iter()
        .map(|row| TournamentResponse {
            id: row.get("id"),
            name: row.get("name"),
            status: row.get("status"),
            total_slots: row.get("total_slots"),
            available_slots: row.get("available_slots"),
            poster_image: row.get("poster_image"),
            created_by: row.get("created_by"),
            match_format: row.get("match_format"),
            participant_type: row.get("participant_type"),
            team_size: row.get("team_size"),
            description: row.get("description"),
        })
        .collect();

    (
        StatusCode::OK,
        Json(serde_json::json!({
            "message": "Berhasil mengambil daftar turnamen milik admin",
            "data": tournaments
        })),
    )
        .into_response()
}

pub async fn update_tournament(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(tournament_id): Path<i32>,
    Json(payload): Json<UpdateTournamentDto>,
) -> impl IntoResponse {
    let actor_id = match claims.sub.parse::<i32>() {
        Ok(user_id) if user_id > 0 => user_id,
        _ => {
            return error_response(
                StatusCode::UNAUTHORIZED,
                "Identitas pengguna pada token tidak valid",
            );
        }
    };
    if tournament_id <= 0 {
        return error_response(StatusCode::BAD_REQUEST, "ID turnamen harus positif");
    }
    if !valid_name(&payload.name) || !valid_max_teams(payload.max_teams) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen wajib diisi (maksimal 100 karakter) dan kuota harus lebih dari 0",
        );
    }
    let status = payload
        .status
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .unwrap_or("open");
    if !valid_status(status) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Status turnamen harus salah satu dari: open, ongoing, completed, atau closed",
        );
    }
    if let Some(ref fmt) = payload.match_format {
        if !fmt.trim().is_empty() && !valid_match_format(fmt) {
            return error_response(
                StatusCode::BAD_REQUEST,
                "Format turnamen harus squad_vs_squad, single_player, atau battle_royale",
            );
        }
    }
    if let Some(ref pt) = payload.participant_type {
        if !pt.trim().is_empty() && !valid_participant_type(pt) {
            return error_response(
                StatusCode::BAD_REQUEST,
                "Tipe peserta harus team atau solo",
            );
        }
    }
    let poster_image = if payload.clear_poster {
        None
    } else {
        payload
            .poster_image
            .as_deref()
            .filter(|value| !value.trim().is_empty())
    };
    if !valid_poster(poster_image) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Poster harus berupa gambar dan berukuran maksimal sekitar 1,5 MB",
        );
    }

    let has_description = payload.description.is_some();
    let description = payload
        .description
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty());
    if !valid_description(description) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Keterangan turnamen maksimal 2000 karakter",
        );
    }

    let tournament = match sqlx::query_as::<_, TournamentResponse>(
        "CALL pr_update_tournament($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL)",
    )
    .bind(actor_id)
    .bind(tournament_id)
    .bind(payload.name.trim())
    .bind(payload.max_teams)
    .bind(status.to_ascii_lowercase())
    .bind(poster_image)
    .bind(payload.clear_poster)
    .bind(payload.match_format.as_deref())
    .bind(payload.participant_type.as_deref())
    .bind(payload.team_size)
    .bind(description)
    .bind(has_description)
    .fetch_one(&pool)
    .await
    {
        Ok(tournament) => tournament,
        Err(error) => {
            let db_err = error.as_database_error();
            let code = db_err.and_then(|e| e.code()).map(|c| c.into_owned());
            let detail_msg = db_err.map(|e| e.message().to_owned());
            log_error("update_tournament", error);
            return match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mengubah turnamen ini",
                ),
                Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
                }
                Some("23505") => {
                    error_response(StatusCode::CONFLICT, "Nama turnamen sudah digunakan")
                }
                Some("22023") => error_response(
                    StatusCode::BAD_REQUEST,
                    detail_msg
                        .as_deref()
                        .unwrap_or("Data perubahan turnamen tidak valid"),
                ),
                _ => error_response(StatusCode::BAD_REQUEST, "Gagal memperbarui turnamen"),
            };
        }
    };

    (
        StatusCode::OK,
        Json(serde_json::json!({
            "message": "Turnamen berhasil diperbarui!",
            "data": tournament
        })),
    )
        .into_response()
}

#[derive(Serialize, sqlx::FromRow)]
pub struct TournamentTeamResponse {
    pub team_id: i32,
    pub team_name: String,
    pub captain_id: Option<i32>,
    pub captain_username: Option<String>,
    pub participant_type: String,
    pub mmr_point: Option<i32>,
    pub registered_at: String,
}

pub async fn get_tournament_teams(
    State(pool): State<PgPool>,
    Path(tournament_id): Path<i32>,
) -> impl IntoResponse {
    if tournament_id <= 0 {
        return error_response(StatusCode::BAD_REQUEST, "ID turnamen harus positif");
    }

    let mut tx = match pool.begin().await {
        Ok(tx) => tx,
        Err(error) => {
            log_error("get_tournament_teams_begin", error);
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil daftar peserta turnamen",
            );
        }
    };

    if let Err(error) =
        sqlx::query("CALL pr_get_tournament_teams($1, 'tournament_teams_cursor')")
            .bind(tournament_id)
            .execute(&mut *tx)
            .await
    {
        let not_found = error
            .as_database_error()
            .and_then(|e| e.code())
            .is_some_and(|code| code == "P0002");
        if !not_found {
            log_error("get_tournament_teams_call", error);
        }
        let _ = tx.rollback().await;
        return if not_found {
            error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
        } else {
            error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil daftar peserta turnamen",
            )
        };
    }

    let rows = match sqlx::query("FETCH ALL FROM tournament_teams_cursor")
        .fetch_all(&mut *tx)
        .await
    {
        Ok(rows) => rows,
        Err(error) => {
            log_error("get_tournament_teams_fetch", error);
            let _ = tx.rollback().await;
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil daftar peserta turnamen",
            );
        }
    };

    let _ = tx.commit().await;

    let teams: Vec<TournamentTeamResponse> = rows
        .into_iter()
        .map(|row| TournamentTeamResponse {
            team_id: row.get("team_id"),
            team_name: row.get("team_name"),
            captain_id: row.get("captain_id"),
            captain_username: row.get("captain_username"),
            participant_type: row.get("participant_type"),
            mmr_point: row.get("mmr_point"),
            registered_at: row.get("registered_at"),
        })
        .collect();

    (
        StatusCode::OK,
        Json(serde_json::json!({
            "message": "Berhasil mengambil daftar peserta turnamen",
            "data": teams
        })),
    )
        .into_response()
}

pub async fn get_tournament_teams_by_name(
    State(pool): State<PgPool>,
    Path(tournament_name): Path<String>,
) -> axum::response::Response {
    if !valid_name(&tournament_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen wajib diisi (maksimal 100 karakter)",
        );
    }

    match sqlx::query_as::<_, (i32,)>("CALL pr_get_tournament_id_by_name($1, NULL)")
        .bind(&tournament_name)
        .fetch_one(&pool)
        .await
    {
        Ok((tournament_id,)) => get_tournament_teams(State(pool), Path(tournament_id))
            .await
            .into_response(),
        Err(error) => {
            let not_found = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .is_some_and(|code| code == "P0001");
            log_error("get_tournament_id_for_teams", error);
            if not_found {
                error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
            } else {
                error_response(
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "Gagal mencari turnamen berdasarkan nama",
                )
            }
        }
    }
}

#[derive(Serialize)]
pub struct LeaderboardEntry {
    pub rank: i32,
    pub participant_id: i32,
    pub participant_name: String,
    pub matches_played: i32,
    pub wins: i32,
    pub total_kills: i32,
    pub placement_points: i32,
    pub kill_points: i32,
    pub total_points: i32,
}

pub async fn get_tournament_leaderboard(
    State(pool): State<PgPool>,
    Path(tournament_id): Path<i32>,
) -> impl IntoResponse {
    if tournament_id <= 0 {
        return error_response(StatusCode::BAD_REQUEST, "ID turnamen harus positif");
    }

    let mut tx = match pool.begin().await {
        Ok(tx) => tx,
        Err(error) => {
            log_error("get_leaderboard_begin", error);
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil klasemen turnamen",
            );
        }
    };

    if let Err(error) =
        sqlx::query("CALL pr_get_tournament_leaderboard($1, 'leaderboard_cursor')")
            .bind(tournament_id)
            .execute(&mut *tx)
            .await
    {
        let not_found = error
            .as_database_error()
            .and_then(|e| e.code())
            .is_some_and(|code| code == "P0002");
        if !not_found {
            log_error("get_leaderboard_call", error);
        }
        let _ = tx.rollback().await;
        return if not_found {
            error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
        } else {
            error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil klasemen turnamen",
            )
        };
    }

    let rows = match sqlx::query("FETCH ALL FROM leaderboard_cursor")
        .fetch_all(&mut *tx)
        .await
    {
        Ok(rows) => rows,
        Err(error) => {
            log_error("get_leaderboard_fetch", error);
            let _ = tx.rollback().await;
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil klasemen turnamen",
            );
        }
    };

    let _ = tx.commit().await;

    let entries: Vec<LeaderboardEntry> = rows
        .into_iter()
        .map(|row| LeaderboardEntry {
            rank: row.get("rank"),
            participant_id: row.get("participant_id"),
            participant_name: row.get("participant_name"),
            matches_played: row.get("matches_played"),
            wins: row.get("wins"),
            total_kills: row.get("total_kills"),
            placement_points: row.get("placement_points"),
            kill_points: row.get("kill_points"),
            total_points: row.get("total_points"),
        })
        .collect();

    (
        StatusCode::OK,
        Json(serde_json::json!({
            "message": "Berhasil mengambil klasemen turnamen",
            "data": entries
        })),
    )
        .into_response()
}

pub async fn get_tournament_leaderboard_by_name(
    State(pool): State<PgPool>,
    Path(tournament_name): Path<String>,
) -> axum::response::Response {
    if !valid_name(&tournament_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen wajib diisi (maksimal 100 karakter)",
        );
    }

    match sqlx::query_as::<_, (i32,)>("CALL pr_get_tournament_id_by_name($1, NULL)")
        .bind(&tournament_name)
        .fetch_one(&pool)
        .await
    {
        Ok((tournament_id,)) => get_tournament_leaderboard(State(pool), Path(tournament_id))
            .await
            .into_response(),
        Err(error) => {
            let not_found = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .is_some_and(|code| code == "P0001");
            log_error("get_tournament_id_for_leaderboard", error);
            if not_found {
                error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
            } else {
                error_response(
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "Gagal mencari turnamen berdasarkan nama",
                )
            }
        }
    }
}

#[derive(Deserialize)]
pub struct RegisterTournamentDto {
    pub tournament_name: String,
    pub team_name: String,
}

pub async fn register_tournament(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Json(payload): Json<RegisterTournamentDto>,
) -> impl IntoResponse {
    if !valid_name(&payload.tournament_name) || !valid_name(&payload.team_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen dan tim wajib diisi (maksimal 100 karakter)",
        );
    }
    let actor_id = match claims.sub.parse::<i32>() {
        Ok(user_id) if user_id > 0 => user_id,
        _ => {
            return error_response(
                StatusCode::UNAUTHORIZED,
                "Identitas pengguna pada token tidak valid",
            );
        }
    };

    let result = sqlx::query("CALL pr_register_team_to_tournament($1, $2, $3)")
        .bind(actor_id)
        .bind(&payload.tournament_name)
        .bind(&payload.team_name)
        .execute(&pool)
        .await;

    if let Err(error) = result {
        let db_err = error.as_database_error();
        let database_code = db_err.and_then(|e| e.code()).map(|code| code.into_owned());
        let detail_msg = db_err.map(|e| e.message().to_owned());
        log_error("register_tournament", error);
        return match database_code.as_deref() {
            Some("42501") => error_response(
                StatusCode::FORBIDDEN,
                "Hanya kapten tim yang dapat mendaftarkan tim ini",
            ),
            Some("P0002") => error_response(StatusCode::NOT_FOUND, "Tim tidak ditemukan"),
            Some("P0001") => error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan"),
            Some("23505") => error_response(
                StatusCode::CONFLICT,
                "Tim sudah terdaftar pada turnamen ini",
            ),
            Some("23514") => error_response(
                StatusCode::CONFLICT,
                "Kuota tim turnamen sudah penuh",
            ),
            Some("22023") => error_response(
                StatusCode::BAD_REQUEST,
                detail_msg
                    .as_deref()
                    .unwrap_or("Pendaftaran tim tidak valid untuk turnamen ini"),
            ),
            _ => error_response(
                StatusCode::BAD_REQUEST,
                "Gagal mendaftarkan tim ke turnamen",
            ),
        };
    }

    message(
        StatusCode::CREATED,
        "Tim berhasil didaftarkan ke turnamen dan siap bertanding!",
    )
}

#[derive(Deserialize)]
pub struct RegisterSoloTournamentDto {
    pub tournament_name: String,
}

pub async fn register_solo_tournament(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Json(payload): Json<RegisterSoloTournamentDto>,
) -> impl IntoResponse {
    if !valid_name(&payload.tournament_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen wajib diisi (maksimal 100 karakter)",
        );
    }
    let actor_id = match claims.sub.parse::<i32>() {
        Ok(user_id) if user_id > 0 => user_id,
        _ => {
            return error_response(
                StatusCode::UNAUTHORIZED,
                "Identitas pengguna pada token tidak valid",
            );
        }
    };

    let result = sqlx::query("CALL pr_register_solo_to_tournament($1, $2)")
        .bind(actor_id)
        .bind(payload.tournament_name.trim())
        .execute(&pool)
        .await;

    if let Err(error) = result {
        let db_err = error.as_database_error();
        let database_code = db_err.and_then(|e| e.code()).map(|code| code.into_owned());
        let detail_msg = db_err.map(|e| e.message().to_owned());
        log_error("register_solo_tournament", error);
        return match database_code.as_deref() {
            Some("P0001") | Some("P0002") => {
                error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
            }
            Some("23505") => error_response(
                StatusCode::CONFLICT,
                "Anda sudah terdaftar pada turnamen ini",
            ),
            Some("23514") => error_response(
                StatusCode::CONFLICT,
                "Kuota peserta turnamen sudah penuh",
            ),
            Some("22023") => error_response(
                StatusCode::BAD_REQUEST,
                detail_msg
                    .as_deref()
                    .unwrap_or("Pendaftaran solo tidak valid untuk turnamen ini"),
            ),
            _ => error_response(
                StatusCode::BAD_REQUEST,
                "Gagal mendaftar ke turnamen solo",
            ),
        };
    }

    message(
        StatusCode::CREATED,
        "Anda berhasil terdaftar sebagai peserta solo di turnamen ini!",
    )
}

pub async fn delete_tournament(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(tournament_name): Path<String>,
) -> impl IntoResponse {
    let actor_id = match claims.sub.parse::<i32>() {
        Ok(user_id) if user_id > 0 => user_id,
        _ => {
            return error_response(
                StatusCode::UNAUTHORIZED,
                "Identitas pengguna pada token tidak valid",
            );
        }
    };
    if !valid_name(&tournament_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen wajib diisi (maksimal 100 karakter)",
        );
    }
    match sqlx::query("CALL pr_delete_tournament($1, $2)")
        .bind(actor_id)
        .bind(tournament_name)
        .execute(&pool)
        .await
    {
        Ok(_) => message(
            StatusCode::OK,
            "Turnamen beserta seluruh data pendaftarannya berhasil dihapus!",
        ),
        Err(error) => {
            let database_code = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .map(|code| code.into_owned());
            log_error("delete_tournament", error);
            if database_code.as_deref() == Some("42501") {
                error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat menghapus turnamen ini",
                )
            } else {
                error_response(StatusCode::NOT_FOUND, "Gagal menghapus turnamen")
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::valid_max_teams;

    #[test]
    fn tournament_capacity_must_be_positive() {
        assert!(valid_max_teams(1));
        assert!(valid_max_teams(i32::MAX));
        assert!(!valid_max_teams(0));
        assert!(!valid_max_teams(-1));
    }

    #[test]
    fn poster_must_be_bounded_image_data_url() {
        assert!(super::valid_poster(None));
        assert!(super::valid_poster(Some("data:image/jpeg;base64,/9j/4AA=")));
        assert!(super::valid_poster(Some(
            "data:image/png;base64,iVBORw0KGgo="
        )));
        assert!(super::valid_poster(Some(
            "data:image/webp;base64,UklGRgAAAABXRUJQ"
        )));
        assert!(!super::valid_poster(Some(
            "https://example.com/poster.jpg"
        )));
        assert!(!super::valid_poster(Some(
            "data:image/svg+xml;base64,PHN2Zz4="
        )));
        assert!(!super::valid_poster(Some(
            "data:image/png;base64,not-base64"
        )));
        assert!(!super::valid_poster(Some("data:image/png;base64,a")));
        assert!(!super::valid_poster(Some("data:image/png;base64,AAAA")));
        let oversized = format!(
            "data:image/png;base64,{}",
            "A".repeat(super::MAX_POSTER_LENGTH)
        );
        assert!(!super::valid_poster(Some(&oversized)));
    }
}
