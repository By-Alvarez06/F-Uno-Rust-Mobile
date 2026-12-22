use std::sync::Arc;

use axum::routing::{get, post};
use axum::Router;
use tower_http::cors::CorsLayer;
use tower_http::trace::TraceLayer;

use crate::business::repository::RaceRepository;
use crate::business::service::RaceService;
use crate::presentation::handlers;

/// Construye el router HTTP conectando únicamente handlers de presentación con `RaceService`.
pub fn build_router<R>(service: Arc<RaceService<R>>) -> Router
where
    R: RaceRepository + 'static,
{
    Router::new()
        .route("/health", get(handlers::health))
        .route("/laps", post(handlers::post_lap::<R>))
        .route("/sync/batch", post(handlers::post_sync_batch::<R>))
        .route("/leaderboard", get(handlers::get_leaderboard::<R>))
        .fallback(handlers::not_found)
        .layer(TraceLayer::new_for_http())
        .layer(CorsLayer::permissive())
        .with_state(service)
}
