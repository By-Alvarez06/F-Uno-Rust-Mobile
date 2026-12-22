use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::business::models::{
    BatchItemResult, BatchItemStatus, Lap, Leaderboard, LeaderboardEntry, NewLap,
};

#[derive(Debug, Deserialize)]
pub struct CreateLapRequest {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

impl From<CreateLapRequest> for NewLap {
    fn from(req: CreateLapRequest) -> Self {
        Self {
            id: req.id,
            driver_id: req.driver_id,
            track_id: req.track_id,
            lap_ms: req.lap_ms,
            recorded_at: req.recorded_at,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LapResponse {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub received_at: DateTime<Utc>,
}

impl From<Lap> for LapResponse {
    fn from(lap: Lap) -> Self {
        Self {
            id: lap.id,
            driver_id: lap.driver_id,
            track_id: lap.track_id,
            lap_ms: lap.lap_ms,
            recorded_at: lap.recorded_at,
            received_at: lap.received_at,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct SyncBatchRequest {
    pub laps: Vec<CreateLapRequest>,
}

#[derive(Debug, Serialize)]
pub struct BatchItemResponse {
    pub id: Uuid,
    pub status: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
}

impl From<BatchItemResult> for BatchItemResponse {
    fn from(item: BatchItemResult) -> Self {
        match item.status {
            BatchItemStatus::Accepted => Self {
                id: item.id,
                status: "accepted",
                reason: None,
            },
            BatchItemStatus::Duplicate => Self {
                id: item.id,
                status: "duplicate",
                reason: None,
            },
            BatchItemStatus::Rejected { reason } => Self {
                id: item.id,
                status: "rejected",
                reason: Some(reason),
            },
        }
    }
}

#[derive(Debug, Serialize)]
pub struct SyncBatchResponse {
    pub results: Vec<BatchItemResponse>,
}

#[derive(Debug, Deserialize)]
pub struct LeaderboardQuery {
    pub track_id: String,
    pub updated_after: Option<DateTime<Utc>>,
}

#[derive(Debug, Serialize)]
pub struct LeaderboardEntryResponse {
    pub position: usize,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

impl From<LeaderboardEntry> for LeaderboardEntryResponse {
    fn from(entry: LeaderboardEntry) -> Self {
        Self {
            position: entry.position,
            driver_id: entry.driver_id,
            best_lap_ms: entry.best_lap_ms,
            points: entry.points,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LeaderboardResponse {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntryResponse>,
}

impl From<Leaderboard> for LeaderboardResponse {
    fn from(board: Leaderboard) -> Self {
        Self {
            track_id: board.track_id,
            changed: board.changed,
            server_time: board.server_time,
            entries: board
                .entries
                .into_iter()
                .map(LeaderboardEntryResponse::from)
                .collect(),
        }
    }
}
