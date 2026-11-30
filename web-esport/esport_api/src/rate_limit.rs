use axum::{
    body::Body,
    extract::{ConnectInfo, State},
    http::{HeaderValue, Request, StatusCode, header::RETRY_AFTER},
    middleware::Next,
    response::{IntoResponse, Response},
};
use std::collections::{HashMap, VecDeque};
use std::net::{IpAddr, SocketAddr};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

#[derive(Clone)]
pub struct RateLimiter {
    buckets: Arc<Mutex<HashMap<String, VecDeque<Instant>>>>,
    max_requests: usize,
    window: Duration,
}

impl RateLimiter {
    pub fn new(max_requests: usize, window: Duration) -> Self {
        Self {
            buckets: Arc::new(Mutex::new(HashMap::new())),
            max_requests,
            window,
        }
    }

    /// Returns Ok(()) if allowed, or Err(retry_after_seconds >= 1) if limited.
    pub fn check_at(&self, key: &str, now: Instant) -> Result<(), u64> {
        let mut buckets = self.buckets.lock().unwrap_or_else(|e| e.into_inner());

        if buckets.len() > 1000 {
            let window = self.window;
            buckets.retain(|_, hits| {
                hits.back()
                    .is_some_and(|last| now.saturating_duration_since(*last) < window)
            });
        }

        let hits = buckets.entry(key.to_owned()).or_default();
        while hits
            .front()
            .is_some_and(|first| now.saturating_duration_since(*first) >= self.window)
        {
            hits.pop_front();
        }

        if hits.len() >= self.max_requests {
            let oldest = hits.front().copied().unwrap_or(now);
            let elapsed = now.saturating_duration_since(oldest);
            let remaining = self.window.saturating_sub(elapsed);
            let secs = remaining.as_secs() + u64::from(remaining.subsec_nanos() > 0);
            return Err(secs.max(1));
        }

        hits.push_back(now);
        Ok(())
    }

    pub fn check(&self, key: &str) -> Result<(), u64> {
        self.check_at(key, Instant::now())
    }
}

fn header_ip(request: &Request<Body>, name: &str) -> Option<IpAddr> {
    let value = request.headers().get(name)?.to_str().ok()?;
    value.split(',').next()?.trim().parse::<IpAddr>().ok()
}

pub fn client_key(request: &Request<Body>, peer: Option<SocketAddr>) -> String {
    header_ip(request, "x-forwarded-for")
        .or_else(|| header_ip(request, "x-real-ip"))
        .or_else(|| peer.map(|addr| addr.ip()))
        .map(|ip| ip.to_string())
        .unwrap_or_else(|| "unknown".to_owned())
}

pub async fn enforce(
    State(limiter): State<RateLimiter>,
    connect_info: Option<ConnectInfo<SocketAddr>>,
    request: Request<Body>,
    next: Next,
) -> Response {
    let key = client_key(&request, connect_info.map(|ConnectInfo(addr)| addr));
    match limiter.check(&key) {
        Ok(()) => next.run(request).await,
        Err(retry_after) => {
            let mut response = (
                StatusCode::TOO_MANY_REQUESTS,
                axum::Json(serde_json::json!({
                    "error": "Terlalu banyak percobaan. Coba lagi beberapa saat lagi."
                })),
            )
                .into_response();
            if let Ok(value) = HeaderValue::from_str(&retry_after.to_string()) {
                response.headers_mut().insert(RETRY_AFTER, value);
            }
            response
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn allows_requests_within_limit() {
        let limiter = RateLimiter::new(3, Duration::from_secs(60));
        let now = Instant::now();
        assert!(limiter.check_at("a", now).is_ok());
        assert!(limiter.check_at("a", now).is_ok());
        assert!(limiter.check_at("a", now).is_ok());
    }

    #[test]
    fn blocks_requests_over_limit_with_retry_after() {
        let limiter = RateLimiter::new(2, Duration::from_secs(60));
        let now = Instant::now();
        limiter.check_at("a", now).unwrap();
        limiter.check_at("a", now).unwrap();
        let retry = limiter.check_at("a", now).unwrap_err();
        assert!(retry >= 1);
    }

    #[test]
    fn distinct_keys_are_independent() {
        let limiter = RateLimiter::new(1, Duration::from_secs(60));
        let now = Instant::now();
        assert!(limiter.check_at("a", now).is_ok());
        assert!(limiter.check_at("b", now).is_ok());
        assert!(limiter.check_at("a", now).is_err());
    }

    #[test]
    fn entries_expire_after_window() {
        let limiter = RateLimiter::new(1, Duration::from_secs(60));
        let now = Instant::now();
        assert!(limiter.check_at("a", now).is_ok());
        assert!(limiter.check_at("a", now + Duration::from_secs(10)).is_err());
        assert!(limiter.check_at("a", now + Duration::from_secs(61)).is_ok());
    }

    #[test]
    fn client_key_prefers_forwarded_header() {
        let request = Request::builder()
            .header("x-forwarded-for", "203.0.113.5, 10.0.0.1")
            .body(Body::empty())
            .unwrap();
        let peer: SocketAddr = "127.0.0.1:1234".parse().unwrap();
        assert_eq!(client_key(&request, Some(peer)), "203.0.113.5");

        let plain = Request::builder().body(Body::empty()).unwrap();
        assert_eq!(client_key(&plain, Some(peer)), "127.0.0.1");
        assert_eq!(client_key(&plain, None), "unknown");
    }
}
