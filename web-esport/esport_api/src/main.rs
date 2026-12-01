use axum::{
    Extension, Json, Router,
    body::Body,
    extract::State,
    http::{HeaderName, HeaderValue, Method, Request, StatusCode, header},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{delete, get, post, put},
};
use dotenvy::dotenv;
use sqlx::{PgPool, postgres::PgPoolOptions};
use std::env;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::time::Duration;
use tower_http::cors::{AllowOrigin, CorsLayer};
use tower_http::services::{ServeDir, ServeFile};
use tracing_subscriber::EnvFilter;

mod auth;
mod handlers;
mod rate_limit;

async fn bootstrap_admin(pool: &PgPool) {
    let Some(username) = env::var("BOOTSTRAP_ADMIN_USERNAME")
        .ok()
        .map(|value| value.trim().to_owned())
        .filter(|value| !value.is_empty())
    else {
        return;
    };

    if let Err(reason) = handlers::validate_username(&username) {
        panic!("❌ BOOTSTRAP_ADMIN_USERNAME tidak valid: {reason}");
    }

    let password = env::var("BOOTSTRAP_ADMIN_PASSWORD")
        .ok()
        .filter(|value| !value.is_empty());

    let existing_role: Option<String> =
        sqlx::query_scalar("SELECT role FROM users WHERE username = $1")
            .bind(&username)
            .fetch_optional(pool)
            .await
            .expect("❌ Gagal memeriksa akun BOOTSTRAP_ADMIN_USERNAME");

    match existing_role.as_deref() {
        Some("admin") => {}
        Some(_) => {
            sqlx::query("UPDATE users SET role = 'admin' WHERE username = $1")
                .bind(&username)
                .execute(pool)
                .await
                .expect("❌ Gagal mempromosikan akun BOOTSTRAP_ADMIN_USERNAME menjadi admin");
            tracing::info!(username = %username, "Akun bootstrap dipromosikan menjadi admin");
        }
        None => {
            let Some(raw_password) = password else {
                tracing::warn!(
                    username = %username,
                    "BOOTSTRAP_ADMIN_USERNAME belum terdaftar dan BOOTSTRAP_ADMIN_PASSWORD tidak diatur"
                );
                return;
            };
            if let Err(reason) = handlers::validate_password(&raw_password) {
                panic!("❌ BOOTSTRAP_ADMIN_PASSWORD tidak valid: {reason}");
            }
            let password_hash =
                tokio::task::spawn_blocking(move || handlers::hash_password(&raw_password))
                    .await
                    .expect("❌ Task hash password bootstrap admin gagal")
                    .expect("❌ Gagal meng-hash BOOTSTRAP_ADMIN_PASSWORD");

            sqlx::query(
                "INSERT INTO users (username, password, mmr_point, role) \
                 VALUES ($1, $2, 1000, 'admin') \
                 ON CONFLICT (username) DO UPDATE SET role = 'admin'",
            )
            .bind(&username)
            .bind(&password_hash)
            .execute(pool)
            .await
            .expect("❌ Gagal membuat akun BOOTSTRAP_ADMIN_USERNAME");
            tracing::info!(username = %username, "Akun bootstrap admin berhasil disiapkan");
        }
    }
}

fn build_cors_layer() -> CorsLayer {
    let raw = env::var("ALLOWED_ORIGIN").unwrap_or_default();
    let trimmed = raw.trim();
    let allow_origin = if trimmed == "*" {
        AllowOrigin::any()
    } else if trimmed.is_empty() {
        AllowOrigin::list(Vec::<HeaderValue>::new())
    } else {
        let origins: Vec<HeaderValue> = trimmed
            .split(',')
            .map(str::trim)
            .filter(|origin| !origin.is_empty())
            .map(|origin| {
                HeaderValue::from_str(origin)
                    .unwrap_or_else(|_| panic!("❌ Nilai ALLOWED_ORIGIN tidak valid: {origin}"))
            })
            .collect();
        AllowOrigin::list(origins)
    };

    CorsLayer::new()
        .allow_origin(allow_origin)
        .allow_methods([
            Method::GET,
            Method::POST,
            Method::PUT,
            Method::DELETE,
            Method::OPTIONS,
        ])
        .allow_headers([header::AUTHORIZATION, header::CONTENT_TYPE])
}

async fn security_headers(request: Request<Body>, next: Next) -> Response {
    let mut response = next.run(request).await;
    let headers = response.headers_mut();
    headers
        .entry(HeaderName::from_static("x-content-type-options"))
        .or_insert_with(|| HeaderValue::from_static("nosniff"));
    headers
        .entry(HeaderName::from_static("x-frame-options"))
        .or_insert_with(|| HeaderValue::from_static("DENY"));
    headers
        .entry(HeaderName::from_static("referrer-policy"))
        .or_insert_with(|| HeaderValue::from_static("strict-origin-when-cross-origin"));
    headers
        .entry(HeaderName::from_static("permissions-policy"))
        .or_insert_with(|| {
            HeaderValue::from_static("camera=(), microphone=(), geolocation=()")
        });
    response
}

async fn health_check(State(pool): State<PgPool>) -> impl IntoResponse {
    match sqlx::query_scalar::<_, i32>("SELECT 1")
        .fetch_one(&pool)
        .await
    {
        Ok(_) => (
            StatusCode::OK,
            Json(serde_json::json!({ "status": "ok" })),
        ),
        Err(error) => {
            tracing::error!(%error, "Database health check failed");
            (
                StatusCode::SERVICE_UNAVAILABLE,
                Json(serde_json::json!({ "status": "degraded" })),
            )
        }
    }
}

#[tokio::main]
async fn main() {
    dotenv().ok();
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        .init();
    let database_url = env::var("DATABASE_URL")
        .expect("❌ DATABASE_URL tidak ditemukan di environment atau file .env");
    let migration_database_url = env::var("DATABASE_MIGRATOR_URL").expect(
        "❌ DATABASE_MIGRATOR_URL wajib diatur ke koneksi pemilik database untuk menjalankan migrasi",
    );
    let jwt_secret = env::var("JWT_SECRET")
        .expect("❌ JWT_SECRET wajib diatur melalui environment atau file .env");
    if jwt_secret.len() < 32 {
        panic!("❌ JWT_SECRET harus memiliki panjang minimal 32 byte");
    }
    let jwt_config = auth::JwtConfig::new(jwt_secret);

    let migration_pool = PgPoolOptions::new()
        .max_connections(1)
        .connect(&migration_database_url)
        .await
        .expect("❌ Gagal terhubung ke database dengan akun migrasi");

    sqlx::migrate!()
        .run(&migration_pool)
        .await
        .expect("❌ Gagal menjalankan migrasi database dengan akun migrasi!");

    bootstrap_admin(&migration_pool).await;
    migration_pool.close().await;

    let pool: sqlx::Pool<sqlx::Postgres> = PgPoolOptions::new()
        .max_connections(5)
        .connect(&database_url)
        .await
        .expect("❌ Gagal terhubung ke database! Pastikan Docker menyala.");

    println!("✅ Berhasil terhubung ke database TOURNAMEN_ESPORT!");

    let protected_routes = Router::new()
        .route(
            "/api/users/me",
            put(handlers::update_username).delete(handlers::delete_account),
        )
        .route("/api/teams", post(handlers::create_team))
        .route("/api/teams/delete", delete(handlers::delete_team))
        .route("/api/teams/join", post(handlers::join_team))
        .route("/api/teams/leave", post(handlers::leave_team))
        .route("/api/teams/members", delete(handlers::remove_team_member))
        .route("/api/teams/captain", put(handlers::transfer_captain))
        .route("/api/admin/tournaments", get(handlers::get_admin_tournaments))
        .route("/api/admin/tournaments/:id", put(handlers::update_tournament))
        .route(
            "/api/admin/tournaments/:id/matches",
            post(handlers::create_match_v2),
        )
        .route(
            "/api/admin/tournaments/:id/matches/generate",
            post(handlers::generate_bracket),
        )
        .route(
            "/api/admin/matches/:id/h2h-result",
            put(handlers::set_h2h_match_result),
        )
        .route(
            "/api/admin/matches/:id/br-results",
            put(handlers::save_br_match_results),
        )
        .route("/api/admin/matches/:id", delete(handlers::delete_match))
        .route("/api/tournaments", post(handlers::create_tournament))
        .route(
            "/api/tournaments/:name",
            delete(handlers::delete_tournament),
        )
        .route(
            "/api/tournaments/register",
            post(handlers::register_tournament),
        )
        .route(
            "/api/tournaments/register-solo",
            post(handlers::register_solo_tournament),
        )
        .route("/api/matches", post(handlers::create_match))
        .route(
            "/api/matches/by-name/result",
            put(handlers::set_match_result_by_names),
        )
        .route(
            "/api/matches/by-name/schedule",
            put(handlers::update_match_schedule_by_names),
        )
        .route("/api/matches/:id/result", put(handlers::set_match_result))
        .route(
            "/api/matches/:id/schedule",
            put(handlers::update_match_schedule),
        )
        .route_layer(middleware::from_fn(auth::require_auth));

    let register_limiter = rate_limit::RateLimiter::new(10, Duration::from_secs(60));
    let login_limiter = rate_limit::RateLimiter::new(15, Duration::from_secs(60));

    let register_route = Router::new()
        .route("/api/users", post(handlers::register_user))
        .route_layer(middleware::from_fn_with_state(
            register_limiter,
            rate_limit::enforce,
        ));
    let login_route = Router::new()
        .route("/api/auth/login", post(handlers::login))
        .route_layer(middleware::from_fn_with_state(
            login_limiter,
            rate_limit::enforce,
        ));

    let cors = build_cors_layer();

    let dist_path = PathBuf::from(env::var("DIST_DIR").unwrap_or_else(|_| "../dist".to_string()));
    let index_file = dist_path.join("index.html");
    let serve_dir = ServeDir::new(&dist_path).fallback(ServeFile::new(index_file));

    let app = Router::new()
        .route("/api", get(|| async { "API Turnamen E-Sport Berjalan" }))
        .route("/api/health", get(health_check))
        .merge(register_route)
        .merge(login_route)
        .route(
            "/api/users/by-username/:username",
            get(handlers::get_user_profile_by_username),
        )
        .route("/api/users/:id", get(handlers::get_user_profile))
        .route("/api/teams/list", get(handlers::get_teams))
        .route(
            "/api/teams/by-name/:team_name",
            get(handlers::get_team_profile_by_name),
        )
        .route("/api/teams/:id", get(handlers::get_team_profile))
        .route("/api/tournaments", get(handlers::get_tournaments))
        .route(
            "/api/tournaments/by-name/:tournament_name/teams",
            get(handlers::get_tournament_teams_by_name),
        )
        .route(
            "/api/tournaments/by-name/:tournament_name/matches",
            get(handlers::get_tournament_matches_by_name),
        )
        .route(
            "/api/tournaments/by-name/:tournament_name/leaderboard",
            get(handlers::get_tournament_leaderboard_by_name),
        )
        .route(
            "/api/tournaments/:id/teams",
            get(handlers::get_tournament_teams),
        )
        .route(
            "/api/tournaments/:id/matches",
            get(handlers::get_tournament_matches),
        )
        .route(
            "/api/tournaments/:id/leaderboard",
            get(handlers::get_tournament_leaderboard),
        )
        .merge(protected_routes)
        .layer(middleware::from_fn(security_headers))
        .layer(cors)
        .layer(Extension(jwt_config))
        .with_state(pool)
        .fallback_service(serve_dir);

    let bind_addr = env::var("BIND_ADDR").unwrap_or_else(|_| {
        env::var("PORT")
            .map(|port| format!("0.0.0.0:{port}"))
            .unwrap_or_else(|_| "127.0.0.1:8080".to_string())
    });
    let listener = tokio::net::TcpListener::bind(&bind_addr)
        .await
        .unwrap_or_else(|error| panic!("❌ Gagal bind ke {bind_addr}: {error}"));
    println!("🚀 Server siap menerima request di http://{bind_addr}");

    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<SocketAddr>(),
    )
    .await
    .unwrap();
}
