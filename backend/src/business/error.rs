use std::fmt;

use uuid::Uuid;

/// Errores propios del dominio.
///
/// Viven en `business` para que las reglas de negocio sean independientes del protocolo HTTP
/// y del motor de base de datos; la capa de presentación los traduce a códigos de estado.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DomainError {
    LapTooFast {
        lap_ms: i64,
        min_exclusive_ms: i64,
    },
    UnknownDriver(String),
    UnknownTrack(String),
    ConflictingLapId(Uuid),
    InvalidBatchSize {
        count: usize,
        min: usize,
        max: usize,
    },
    Repository(String),
}

impl DomainError {
    /// Código estable de error consumido tanto por la API HTTP como por el lote `/sync/batch`.
    pub fn code(&self) -> &'static str {
        match self {
            Self::LapTooFast { .. } => "lap_too_fast",
            Self::UnknownDriver(_) => "unknown_driver",
            Self::UnknownTrack(_) => "unknown_track",
            Self::ConflictingLapId(_) => "conflicting_lap_id",
            Self::InvalidBatchSize { .. } => "invalid_batch_size",
            Self::Repository(_) => "internal_error",
        }
    }
}

impl fmt::Display for DomainError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::LapTooFast {
                lap_ms,
                min_exclusive_ms,
            } => write!(
                f,
                "lap_ms ({lap_ms}) must be greater than {min_exclusive_ms} ms"
            ),
            Self::UnknownDriver(driver_id) => write!(f, "unknown driver_id: {driver_id}"),
            Self::UnknownTrack(track_id) => write!(f, "unknown track_id: {track_id}"),
            Self::ConflictingLapId(id) => {
                write!(f, "lap id {id} already exists with different payload")
            }
            Self::InvalidBatchSize { count, min, max } => {
                write!(f, "batch size {count} must be between {min} and {max}")
            }
            Self::Repository(msg) => write!(f, "repository failure: {msg}"),
        }
    }
}

impl std::error::Error for DomainError {}
