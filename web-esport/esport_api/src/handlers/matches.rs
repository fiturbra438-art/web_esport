use axum::{
    Extension, Json,
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
};
use serde::{Deserialize, Serialize};
use sqlx::PgPool;
use sqlx::Row;
use time::PrimitiveDateTime;

use crate::auth::Claims;

use super::response::{error_response, log_error, message};

fn valid_name(value: &str) -> bool {
    let value = value.trim();
    !value.is_empty() && value.chars().count() <= 100
}

fn parse_schedule_time(raw: &str) -> Result<PrimitiveDateTime, ()> {
    let trimmed = raw.trim();
    let normalized = if trimmed.len() == 16 && trimmed.as_bytes().get(10) == Some(&b'T') {
        format!("{}:00", trimmed.replacen('T', " ", 1))
    } else if trimmed.len() == 19 && trimmed.as_bytes().get(10) == Some(&b'T') {
        trimmed.replacen('T', " ", 1)
    } else if trimmed.len() == 16 && trimmed.as_bytes().get(10) == Some(&b' ') {
        format!("{trimmed}:00")
    } else {
        trimmed.to_string()
    };

    PrimitiveDateTime::parse(
        &normalized,
        &time::macros::format_description!("[year]-[month]-[day] [hour]:[minute]:[second]"),
    )
    .map_err(|_| ())
}

#[derive(Deserialize)]
pub struct CreateMatchDto {
    pub tournament_name: String,
    pub team1_name: Option<String>,
    pub team2_name: Option<String>,
    pub round_number: i32,
}

pub async fn create_match(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Json(payload): Json<CreateMatchDto>,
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
    if !valid_name(&payload.tournament_name)
        || payload
            .team1_name
            .as_deref()
            .is_some_and(|name| !valid_name(name))
        || payload
            .team2_name
            .as_deref()
            .is_some_and(|name| !valid_name(name))
        || payload.round_number <= 0
    {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Turnamen wajib diisi, nama tim maksimal 100 karakter, dan round_number harus positif",
        );
    }
    if let Err(error) = sqlx::query("CALL pr_create_match($1, $2, $3, $4, $5)")
        .bind(actor_id)
        .bind(payload.tournament_name)
        .bind(payload.team1_name)
        .bind(payload.team2_name)
        .bind(payload.round_number)
        .execute(&pool)
        .await
    {
        let forbidden = error
            .as_database_error()
            .and_then(|database_error| database_error.code())
            .is_some_and(|code| code == "42501");
        log_error("create_match", error);
        return if forbidden {
            error_response(
                StatusCode::FORBIDDEN,
                "Hanya admin pembuat turnamen yang dapat mengelola pertandingan",
            )
        } else {
            error_response(StatusCode::BAD_REQUEST, "Gagal membuat pertandingan")
        };
    }
    message(
        StatusCode::CREATED,
        "Jadwal pertandingan/breket berhasil ditambahkan!",
    )
}

#[derive(Deserialize)]
pub struct CreateMatchV2Dto {
    pub participant_a_name: Option<String>,
    pub participant_b_name: Option<String>,
    pub round_number: i32,
    pub best_of: Option<i32>,
    pub schedule_time: Option<String>,
    pub lobby_name: Option<String>,
}

pub async fn create_match_v2(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(tournament_id): Path<i32>,
    Json(payload): Json<CreateMatchV2Dto>,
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
    if tournament_id <= 0 || payload.round_number <= 0 {
        return error_response(
            StatusCode::BAD_REQUEST,
            "ID turnamen dan nomor ronde harus positif",
        );
    }
    let best_of = payload.best_of.unwrap_or(1);
    if !matches!(best_of, 1 | 3 | 5 | 7) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Format Best-of harus 1, 3, 5, atau 7",
        );
    }
    let parsed_schedule = match payload
        .schedule_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => match parse_schedule_time(raw) {
            Ok(dt) => Some(dt),
            Err(_) => {
                return error_response(
                    StatusCode::BAD_REQUEST,
                    "Format waktu tidak valid (gunakan YYYY-MM-DD HH:MM atau YYYY-MM-DDTHH:MM)",
                );
            }
        },
        None => None,
    };

    match sqlx::query_as::<_, (i32,)>(
        "CALL pr_create_match_v2($1, $2, $3, $4, $5, $6, $7, $8, NULL)",
    )
    .bind(actor_id)
    .bind(tournament_id)
    .bind(payload.participant_a_name.as_deref())
    .bind(payload.participant_b_name.as_deref())
    .bind(payload.round_number)
    .bind(best_of)
    .bind(parsed_schedule)
    .bind(payload.lobby_name.as_deref())
    .fetch_one(&pool)
    .await
    {
        Ok((match_id,)) => (
            StatusCode::CREATED,
            Json(serde_json::json!({
                "message": "Pertandingan berhasil dibuat!",
                "data": { "id": match_id }
            })),
        )
            .into_response(),
        Err(error) => {
            let db_err = error.as_database_error();
            let code = db_err.and_then(|e| e.code()).map(|c| c.into_owned());
            let detail_msg = db_err.map(|e| e.message().to_owned());
            log_error("create_match_v2", error);
            match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mengelola pertandingan",
                ),
                Some("P0002") => error_response(
                    StatusCode::NOT_FOUND,
                    detail_msg.as_deref().unwrap_or("Data tidak ditemukan"),
                ),
                Some("22023") | Some("23503") | Some("P0001") => error_response(
                    StatusCode::BAD_REQUEST,
                    detail_msg
                        .as_deref()
                        .unwrap_or("Data pertandingan tidak valid"),
                ),
                _ => error_response(StatusCode::BAD_REQUEST, "Gagal membuat pertandingan"),
            }
        }
    }
}

#[derive(Deserialize)]
pub struct GenerateBracketDto {
    pub round_number: Option<i32>,
    pub best_of: Option<i32>,
}

pub async fn generate_bracket(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(tournament_id): Path<i32>,
    Json(payload): Json<GenerateBracketDto>,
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
    let round_number = payload.round_number.unwrap_or(1);
    let best_of = payload.best_of.unwrap_or(1);
    if round_number <= 0 || !matches!(best_of, 1 | 3 | 5 | 7) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Ronde harus positif dan format Best-of harus 1, 3, 5, atau 7",
        );
    }

    match sqlx::query_as::<_, (i32,)>(
        "CALL pr_generate_bracket($1, $2, $3, $4, NULL)",
    )
    .bind(actor_id)
    .bind(tournament_id)
    .bind(round_number)
    .bind(best_of)
    .fetch_one(&pool)
    .await
    {
        Ok((created_count,)) => (
            StatusCode::CREATED,
            Json(serde_json::json!({
                "message": format!("{created_count} pertandingan berhasil digenerate otomatis untuk Ronde {round_number}!"),
                "data": { "created_count": created_count }
            })),
        )
            .into_response(),
        Err(error) => {
            let db_err = error.as_database_error();
            let code = db_err.and_then(|e| e.code()).map(|c| c.into_owned());
            let detail_msg = db_err.map(|e| e.message().to_owned());
            log_error("generate_bracket", error);
            match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat membuat bracket turnamen ini",
                ),
                Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Turnamen tidak ditemukan")
                }
                Some("22023") => error_response(
                    StatusCode::BAD_REQUEST,
                    detail_msg
                        .as_deref()
                        .unwrap_or("Tidak dapat membuat bracket otomatis"),
                ),
                _ => error_response(
                    StatusCode::BAD_REQUEST,
                    "Gagal membuat bracket otomatis",
                ),
            }
        }
    }
}

#[derive(Deserialize)]
pub struct SetH2hMatchResultDto {
    pub winner_name: String,
    #[serde(default)]
    pub score_a: i32,
    #[serde(default)]
    pub score_b: i32,
}

pub async fn set_h2h_match_result(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(match_id): Path<i32>,
    Json(payload): Json<SetH2hMatchResultDto>,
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
    if match_id <= 0 || !valid_name(&payload.winner_name) || payload.score_a < 0 || payload.score_b < 0
    {
        return error_response(
            StatusCode::BAD_REQUEST,
            "ID match, nama pemenang, dan skor (>= 0) harus valid",
        );
    }

    match sqlx::query("CALL pr_set_h2h_match_result($1, $2, $3, $4, $5)")
        .bind(actor_id)
        .bind(match_id)
        .bind(payload.winner_name.trim())
        .bind(payload.score_a)
        .bind(payload.score_b)
        .execute(&pool)
        .await
    {
        Ok(_) => message(StatusCode::OK, "Skor & pemenang pertandingan berhasil disimpan!"),
        Err(error) => {
            let db_err = error.as_database_error();
            let code = db_err.and_then(|e| e.code()).map(|c| c.into_owned());
            let detail_msg = db_err.map(|e| e.message().to_owned());
            log_error("set_h2h_match_result", error);
            match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mencatat hasil pertandingan ini",
                ),
                Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Pertandingan tidak ditemukan")
                }
                Some("22023") | Some("P0001") => error_response(
                    StatusCode::BAD_REQUEST,
                    detail_msg
                        .as_deref()
                        .unwrap_or("Data pemenang atau skor tidak valid"),
                ),
                _ => error_response(
                    StatusCode::BAD_REQUEST,
                    "Gagal menyimpan hasil pertandingan",
                ),
            }
        }
    }
}

#[derive(Deserialize, Serialize)]
pub struct BrParticipantResultInput {
    pub participant_id: i32,
    pub placement: Option<i32>,
    #[serde(default)]
    pub kills: i32,
}

#[derive(Deserialize)]
pub struct SaveBrResultsDto {
    pub results: Vec<BrParticipantResultInput>,
}

pub async fn save_br_match_results(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(match_id): Path<i32>,
    Json(payload): Json<SaveBrResultsDto>,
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
    if match_id <= 0 || payload.results.is_empty() {
        return error_response(
            StatusCode::BAD_REQUEST,
            "ID match dan minimal 1 hasil peserta wajib diisi",
        );
    }
    if payload
        .results
        .iter()
        .any(|r| r.participant_id <= 0 || r.kills < 0 || r.placement.is_some_and(|p| p <= 0))
    {
        return error_response(
            StatusCode::BAD_REQUEST,
            "ID peserta, peringkat placement (>= 1), dan jumlah kill (>= 0) harus valid",
        );
    }
    let results_json = match serde_json::to_string(&payload.results) {
        Ok(s) => s,
        Err(_) => {
            return error_response(
                StatusCode::BAD_REQUEST,
                "Gagal memproses format hasil Battle Royale",
            );
        }
    };

    match sqlx::query("CALL pr_save_br_match_results($1, $2, $3::jsonb)")
        .bind(actor_id)
        .bind(match_id)
        .bind(results_json)
        .execute(&pool)
        .await
    {
        Ok(_) => message(
            StatusCode::OK,
            "Hasil lobby Battle Royale & klasemen poin berhasil diperbarui!",
        ),
        Err(error) => {
            let db_err = error.as_database_error();
            let code = db_err.and_then(|e| e.code()).map(|c| c.into_owned());
            let detail_msg = db_err.map(|e| e.message().to_owned());
            log_error("save_br_match_results", error);
            match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mencatat hasil lobby ini",
                ),
                Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Pertandingan tidak ditemukan")
                }
                Some("22023") | Some("23503") => error_response(
                    StatusCode::BAD_REQUEST,
                    detail_msg
                        .as_deref()
                        .unwrap_or("Data hasil Battle Royale tidak valid"),
                ),
                _ => error_response(
                    StatusCode::BAD_REQUEST,
                    "Gagal menyimpan hasil Battle Royale",
                ),
            }
        }
    }
}

pub async fn delete_match(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(match_id): Path<i32>,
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
    if match_id <= 0 {
        return error_response(StatusCode::BAD_REQUEST, "ID pertandingan harus positif");
    }

    match sqlx::query("CALL pr_delete_match($1, $2)")
        .bind(actor_id)
        .bind(match_id)
        .execute(&pool)
        .await
    {
        Ok(_) => message(StatusCode::OK, "Pertandingan berhasil dihapus!"),
        Err(error) => {
            let code = error
                .as_database_error()
                .and_then(|e| e.code())
                .map(|c| c.into_owned());
            log_error("delete_match", error);
            match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat menghapus pertandingan ini",
                ),
                Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Pertandingan tidak ditemukan")
                }
                _ => error_response(StatusCode::BAD_REQUEST, "Gagal menghapus pertandingan"),
            }
        }
    }
}

#[derive(Serialize, Deserialize)]
pub struct LobbyResultEntry {
    pub participant_id: i32,
    pub name: String,
    pub placement: Option<i32>,
    pub kills: i32,
    pub placement_points: i32,
    pub kill_points: i32,
    pub total_points: i32,
}

#[derive(Serialize)]
pub struct MatchResponse {
    pub id: i32,
    pub round_number: Option<i32>,
    pub match_format: String,
    pub participant_type: String,
    pub team1_name: Option<String>,
    pub team2_name: Option<String>,
    pub score_a: i32,
    pub score_b: i32,
    pub best_of: i32,
    pub lobby_name: Option<String>,
    pub schedule_time: Option<String>,
    pub status: Option<String>,
    pub winner_name: Option<String>,
    pub lobby_results: Vec<LobbyResultEntry>,
}

pub async fn get_tournament_matches(
    State(pool): State<PgPool>,
    Path(tournament_id): Path<i32>,
) -> impl IntoResponse {
    if tournament_id <= 0 {
        return error_response(StatusCode::BAD_REQUEST, "ID turnamen harus positif");
    }

    let mut tx = match pool.begin().await {
        Ok(tx) => tx,
        Err(error) => {
            log_error("get_tournament_matches_begin", error);
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil jadwal pertandingan",
            );
        }
    };

    if let Err(error) = sqlx::query("CALL pr_get_tournament_matches($1, 'matches_cursor')")
        .bind(tournament_id)
        .execute(&mut *tx)
        .await
    {
        log_error("get_tournament_matches_call", error);
        let _ = tx.rollback().await;
        return error_response(
            StatusCode::INTERNAL_SERVER_ERROR,
            "Gagal mengambil jadwal pertandingan",
        );
    }

    let rows = match sqlx::query("FETCH ALL FROM matches_cursor")
        .fetch_all(&mut *tx)
        .await
    {
        Ok(rows) => rows,
        Err(error) => {
            log_error("get_tournament_matches_fetch", error);
            let _ = tx.rollback().await;
            return error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Gagal mengambil jadwal pertandingan",
            );
        }
    };

    let _ = tx.commit().await;

    let matches: Vec<MatchResponse> = rows
        .into_iter()
        .map(|row| {
            let lobby_json: String = row.get("lobby_results_json");
            let lobby_results: Vec<LobbyResultEntry> =
                serde_json::from_str(&lobby_json).unwrap_or_default();
            MatchResponse {
                id: row.get("id"),
                round_number: row.get("round_number"),
                match_format: row.get("match_format"),
                participant_type: row.get("participant_type"),
                team1_name: row.get("team1_name"),
                team2_name: row.get("team2_name"),
                score_a: row.get("score_a"),
                score_b: row.get("score_b"),
                best_of: row.get("best_of"),
                lobby_name: row.get("lobby_name"),
                schedule_time: row.get("schedule_time"),
                status: row.get("status"),
                winner_name: row.get("winner_name"),
                lobby_results,
            }
        })
        .collect();

    (
        StatusCode::OK,
        Json(serde_json::json!({"message": "Berhasil mengambil jadwal pertandingan", "data": matches})),
    )
        .into_response()
}

pub async fn get_tournament_matches_by_name(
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
        Ok((tournament_id,)) => get_tournament_matches(State(pool), Path(tournament_id))
            .await
            .into_response(),
        Err(error) => {
            let not_found = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .is_some_and(|code| code == "P0001");
            log_error("get_tournament_id_for_matches", error);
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
pub struct SetMatchResultDto {
    pub winner_team_name: String,
}

#[derive(Deserialize)]
pub struct SetMatchResultByNamesDto {
    pub tournament_name: String,
    pub team_name: String,
    pub winner_team_name: String,
}

#[derive(Deserialize)]
pub struct UpdateScheduleByNamesDto {
    pub tournament_name: String,
    pub team_name: String,
    pub schedule_time: String,
}

async fn find_match_id_by_tournament_and_team(
    pool: &PgPool,
    actor_id: i32,
    tournament_name: &str,
    team_name: &str,
) -> Result<i32, axum::response::Response> {
    match sqlx::query_as::<_, (i32,)>(
        "CALL pr_get_match_id_by_tournament_and_team($1, $2, $3, NULL)",
    )
    .bind(actor_id)
    .bind(tournament_name)
    .bind(team_name)
    .fetch_one(pool)
    .await
    {
        Ok((match_id,)) => Ok(match_id),
        Err(error) => {
            let code = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .map(|code| code.into_owned());
            log_error("find_match_id_by_tournament_and_team", error);
            Err(match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mengelola pertandingan",
                ),
                Some("P0001") | Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Pertandingan tidak ditemukan")
                }
                Some("P0003") | Some("21000") => error_response(
                    StatusCode::CONFLICT,
                    "Tim memiliki lebih dari satu pertandingan di turnamen ini; gunakan ID pertandingan",
                ),
                _ => error_response(
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "Gagal mencari pertandingan berdasarkan nama",
                ),
            })
        }
    }
}

pub async fn set_match_result_by_names(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Json(payload): Json<SetMatchResultByNamesDto>,
) -> axum::response::Response {
    if !valid_name(&payload.tournament_name)
        || !valid_name(&payload.team_name)
        || !valid_name(&payload.winner_team_name)
    {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen, tim yang bertanding, dan pemenang wajib diisi",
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
    let match_id = match find_match_id_by_tournament_and_team(
        &pool,
        actor_id,
        &payload.tournament_name,
        &payload.team_name,
    )
    .await
    {
        Ok(match_id) => match_id,
        Err(response) => return response,
    };

    set_match_result(
        State(pool),
        Extension(claims),
        Path(match_id),
        Json(SetMatchResultDto {
            winner_team_name: payload.winner_team_name,
        }),
    )
    .await
    .into_response()
}

pub async fn set_match_result(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(match_id): Path<i32>,
    Json(payload): Json<SetMatchResultDto>,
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
    if match_id <= 0 || !valid_name(&payload.winner_team_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "ID pertandingan harus positif dan nama tim pemenang wajib diisi",
        );
    }

    let result = sqlx::query("CALL pr_set_match_result($1, $2, $3)")
        .bind(actor_id)
        .bind(match_id)
        .bind(payload.winner_team_name)
        .execute(&pool)
        .await;

    match result {
        Ok(_) => message(StatusCode::OK, "Hasil pertandingan berhasil disimpan"),
        Err(error) => {
            let code = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .map(|code| code.into_owned());
            log_error("set_match_result", error);
            match code.as_deref() {
                Some("42501") => error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mengelola pertandingan",
                ),
                Some("P0002") => {
                    error_response(StatusCode::NOT_FOUND, "Pertandingan tidak ditemukan")
                }
                Some("22023") | Some("P0001") => error_response(
                    StatusCode::BAD_REQUEST,
                    "Tim pemenang harus merupakan tim yang bertanding",
                ),
                _ => error_response(
                    StatusCode::BAD_REQUEST,
                    "Gagal menyimpan hasil pertandingan",
                ),
            }
        }
    }
}

#[derive(Deserialize)]
pub struct UpdateScheduleDto {
    pub schedule_time: String,
}

pub async fn update_match_schedule_by_names(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Json(payload): Json<UpdateScheduleByNamesDto>,
) -> axum::response::Response {
    if !valid_name(&payload.tournament_name) || !valid_name(&payload.team_name) {
        return error_response(
            StatusCode::BAD_REQUEST,
            "Nama turnamen dan tim yang bertanding wajib diisi",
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
    let match_id = match find_match_id_by_tournament_and_team(
        &pool,
        actor_id,
        &payload.tournament_name,
        &payload.team_name,
    )
    .await
    {
        Ok(match_id) => match_id,
        Err(response) => return response,
    };

    update_match_schedule(
        State(pool),
        Extension(claims),
        Path(match_id),
        Json(UpdateScheduleDto {
            schedule_time: payload.schedule_time,
        }),
    )
    .await
    .into_response()
}

pub async fn update_match_schedule(
    State(pool): State<PgPool>,
    Extension(claims): Extension<Claims>,
    Path(match_id): Path<i32>,
    Json(payload): Json<UpdateScheduleDto>,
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
    if match_id <= 0 {
        return error_response(StatusCode::BAD_REQUEST, "ID pertandingan harus positif");
    }
    let schedule_time = match parse_schedule_time(&payload.schedule_time) {
        Ok(schedule_time) => schedule_time,
        Err(_) => {
            return error_response(
                StatusCode::BAD_REQUEST,
                "Format waktu harus YYYY-MM-DD HH:MM:SS atau YYYY-MM-DDTHH:MM",
            );
        }
    };

    let result = sqlx::query("CALL pr_update_match_schedule($1, $2, $3)")
        .bind(actor_id)
        .bind(match_id)
        .bind(schedule_time)
        .execute(&pool)
        .await;

    match result {
        Ok(_) => message(
            StatusCode::OK,
            "Jadwal pertandingan berhasil ditentukan/diperbarui!",
        ),
        Err(error) => {
            let forbidden = error
                .as_database_error()
                .and_then(|database_error| database_error.code())
                .is_some_and(|code| code == "42501");
            log_error("update_match_schedule", error);
            if forbidden {
                error_response(
                    StatusCode::FORBIDDEN,
                    "Hanya admin pembuat turnamen yang dapat mengelola pertandingan",
                )
            } else {
                error_response(
                    StatusCode::BAD_REQUEST,
                    "Gagal memperbarui jadwal pertandingan",
                )
            }
        }
    }
}
