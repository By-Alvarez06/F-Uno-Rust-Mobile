use async_trait::async_trait;
use chrono::{DateTime, Utc};

use crate::business::error::DomainError;
use crate::business::models::{Lap, NewLap};

/// Resultado de intentar persistir una vuelta de manera atómica por su clave primaria `id`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum InsertLapOutcome {
    Inserted(Lap),
    AlreadyExists(Lap),
}

/// Puerto de persistencia definido por `business` (inversión de dependencias).
///
/// La capa de negocio declara qué operaciones necesita sin conocer detalles del motor
/// de almacenamiento; la implementación concreta vive en `persistence`.
#[async_trait]
pub trait RaceRepository: Send + Sync {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, DomainError>;

    async fn track_exists(&self, track_id: &str) -> Result<bool, DomainError>;

    async fn insert_lap_if_absent(
        &self,
        lap: &NewLap,
        received_at: DateTime<Utc>,
    ) -> Result<InsertLapOutcome, DomainError>;

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        since: DateTime<Utc>,
    ) -> Result<bool, DomainError>;

    async fn list_laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, DomainError>;
}
