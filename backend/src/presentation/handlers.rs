use std::sync::Arc;

use axum::extract::State;
use axum::http::StatusCode;
use axum::Json;
use serde::Serialize;

use crate::business::models::{NewLap, RecordLapOutcome};
use crate::business::repository::RaceRepository;
use crate::business::service::RaceService;
use crate::presentation::dto::{
    BatchItemResponse, CreateLapRequest, LapResponse, LeaderboardQuery, LeaderboardResponse,
    SyncBatchRequest, SyncBatchResponse,
};
use crate::presentation::error::{ApiError, ApiJson, ApiQuery};

#[derive(Debug, Serialize)]
pub struct HealthResponse {
    pub status: &'static str,
}

pub async fn health() -> Json<HealthResponse> {
    Json(HealthResponse { status: "ok" })
}

/// Registra una vuelta individual traduciendo el resultado del dominio a 201, 200, 409 o 422.
pub async fn post_lap<R: RaceRepository>(
    State(service): State<Arc<RaceService<R>>>,
    ApiJson(payload): ApiJson<CreateLapRequest>,
) -> Result<(StatusCode, Json<LapResponse>), ApiError> {
    let outcome = service.record_lap(NewLap::from(payload)).await?;
    match outcome {
        RecordLapOutcome::Created(lap) => Ok((StatusCode::CREATED, Json(LapResponse::from(lap)))),
        RecordLapOutcome::Duplicate(lap) => Ok((StatusCode::OK, Json(LapResponse::from(lap)))),
    }
}

/// Recibe un lote de 1 a 500 vueltas offline y devuelve el estado individual de cada una.
pub async fn post_sync_batch<R: RaceRepository>(
    State(service): State<Arc<RaceService<R>>>,
    ApiJson(payload): ApiJson<SyncBatchRequest>,
) -> Result<Json<SyncBatchResponse>, ApiError> {
    let laps: Vec<NewLap> = payload.laps.into_iter().map(NewLap::from).collect();
    let results = service.sync_batch(laps).await?;
    Ok(Json(SyncBatchResponse {
        results: results.into_iter().map(BatchItemResponse::from).collect(),
    }))
}

/// Devuelve el leaderboard completo si hubo novedades tras `updated_after`, o `changed: false`.
pub async fn get_leaderboard<R: RaceRepository>(
    State(service): State<Arc<RaceService<R>>>,
    ApiQuery(query): ApiQuery<LeaderboardQuery>,
) -> Result<Json<LeaderboardResponse>, ApiError> {
    let board = service
        .get_leaderboard(&query.track_id, query.updated_after)
        .await?;
    Ok(Json(LeaderboardResponse::from(board)))
}

pub async fn not_found() -> ApiError {
    ApiError::new(StatusCode::NOT_FOUND, "not_found", "endpoint not found")
}
