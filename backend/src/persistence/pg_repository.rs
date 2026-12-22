use async_trait::async_trait;
use chrono::{DateTime, Utc};
use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::business::error::DomainError;
use crate::business::models::{truncate_to_micros, Lap, NewLap};
use crate::business::repository::{InsertLapOutcome, RaceRepository};

/// Implementación PostgreSQL de `RaceRepository`.
///
/// Toda consulta SQL vive aquí usando `sqlx::query` en tiempo de ejecución para que el
/// proyecto compile sin necesitar una instancia de PostgreSQL activa.
#[derive(Debug, Clone)]
pub struct PgRaceRepository {
    pool: PgPool,
}

impl PgRaceRepository {
    pub fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    /// Aplica las migraciones SQL incrustadas al arrancar la API.
    pub async fn migrate(&self) -> Result<(), sqlx::migrate::MigrateError> {
        sqlx::migrate!("./migrations").run(&self.pool).await
    }
}

#[async_trait]
impl RaceRepository for PgRaceRepository {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, DomainError> {
        let exists: bool =
            sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM drivers WHERE id = $1)")
                .bind(driver_id)
                .fetch_one(&self.pool)
                .await
                .map_err(|e| DomainError::Repository(e.to_string()))?;
        Ok(exists)
    }

    async fn track_exists(&self, track_id: &str) -> Result<bool, DomainError> {
        let exists: bool =
            sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM tracks WHERE id = $1)")
                .bind(track_id)
                .fetch_one(&self.pool)
                .await
                .map_err(|e| DomainError::Repository(e.to_string()))?;
        Ok(exists)
    }

    /// Garantiza atomicidad frente a reintentos concurrentes usando `ON CONFLICT (id) DO NOTHING`.
    ///
    /// La atomicidad de clave primaria vive en `persistence`, mientras que la decisión de si el
    /// registro existente es un duplicado idéntico o un conflicto de datos vive en `business`.
    async fn insert_lap_if_absent(
        &self,
        lap: &NewLap,
        received_at: DateTime<Utc>,
    ) -> Result<InsertLapOutcome, DomainError> {
        let recorded_at = truncate_to_micros(lap.recorded_at);
        let received_at = truncate_to_micros(received_at);

        let inserted = sqlx::query(
            r#"
            INSERT INTO laps (id, driver_id, track_id, lap_ms, recorded_at, received_at)
            VALUES ($1, $2, $3, $4, $5, $6)
            ON CONFLICT (id) DO NOTHING
            RETURNING id, driver_id, track_id, lap_ms, recorded_at, received_at
            "#,
        )
        .bind(lap.id)
        .bind(&lap.driver_id)
        .bind(&lap.track_id)
        .bind(lap.lap_ms)
        .bind(recorded_at)
        .bind(received_at)
        .fetch_optional(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;

        if let Some(row) = inserted {
            return Ok(InsertLapOutcome::Inserted(row_to_lap(&row)?));
        }

        let existing = sqlx::query(
            r#"
            SELECT id, driver_id, track_id, lap_ms, recorded_at, received_at
            FROM laps
            WHERE id = $1
            "#,
        )
        .bind(lap.id)
        .fetch_one(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;

        Ok(InsertLapOutcome::AlreadyExists(row_to_lap(&existing)?))
    }

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        since: DateTime<Utc>,
    ) -> Result<bool, DomainError> {
        let changed: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM laps WHERE track_id = $1 AND received_at > $2)",
        )
        .bind(track_id)
        .bind(since)
        .fetch_one(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;
        Ok(changed)
    }

    async fn list_laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, DomainError> {
        let rows = sqlx::query(
            r#"
            SELECT id, driver_id, track_id, lap_ms, recorded_at, received_at
            FROM laps
            WHERE track_id = $1
            "#,
        )
        .bind(track_id)
        .fetch_all(&self.pool)
        .await
        .map_err(|e| DomainError::Repository(e.to_string()))?;

        rows.iter().map(row_to_lap).collect()
    }
}

fn row_to_lap(row: &sqlx::postgres::PgRow) -> Result<Lap, DomainError> {
    let id: Uuid = row
        .try_get("id")
        .map_err(|e| DomainError::Repository(e.to_string()))?;
    let driver_id: String = row
        .try_get("driver_id")
        .map_err(|e| DomainError::Repository(e.to_string()))?;
    let track_id: String = row
        .try_get("track_id")
        .map_err(|e| DomainError::Repository(e.to_string()))?;
    let lap_ms: i64 = row
        .try_get("lap_ms")
        .map_err(|e| DomainError::Repository(e.to_string()))?;
    let recorded_at: DateTime<Utc> = row
        .try_get("recorded_at")
        .map_err(|e| DomainError::Repository(e.to_string()))?;
    let received_at: DateTime<Utc> = row
        .try_get("received_at")
        .map_err(|e| DomainError::Repository(e.to_string()))?;

    Ok(Lap {
        id,
        driver_id,
        track_id,
        lap_ms,
        recorded_at,
        received_at,
    })
}
