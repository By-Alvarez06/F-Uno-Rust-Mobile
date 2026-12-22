use std::cmp::Ordering;
use std::collections::HashMap;

use chrono::{DateTime, Duration, Utc};

use crate::business::error::DomainError;
use crate::business::models::{
    points_for_position, truncate_to_micros, BatchItemResult, BatchItemStatus, Lap, Leaderboard,
    LeaderboardEntry, NewLap, RecordLapOutcome, LEADERBOARD_CLOCK_MARGIN_SECS, MAX_BATCH_SIZE,
    MIN_LAP_MS,
};
use crate::business::repository::{InsertLapOutcome, RaceRepository};

/// Servicio principal de negocio para registro de vueltas, sincronización e historial.
///
/// Centraliza todas las invariantes del dominio para garantizar que tanto `POST /laps` como
/// `POST /sync/batch` apliquen exactamente las mismas reglas sin duplicación.
#[derive(Debug, Clone)]
pub struct RaceService<R: RaceRepository> {
    repo: R,
}

impl<R: RaceRepository> RaceService<R> {
    pub fn new(repo: R) -> Self {
        Self { repo }
    }

    /// Registra una vuelta validando invariantes y garantizando idempotencia por UUID.
    pub async fn record_lap(&self, mut incoming: NewLap) -> Result<RecordLapOutcome, DomainError> {
        if incoming.lap_ms <= MIN_LAP_MS {
            return Err(DomainError::LapTooFast {
                lap_ms: incoming.lap_ms,
                min_exclusive_ms: MIN_LAP_MS,
            });
        }

        if !self.repo.driver_exists(&incoming.driver_id).await? {
            return Err(DomainError::UnknownDriver(incoming.driver_id));
        }

        if !self.repo.track_exists(&incoming.track_id).await? {
            return Err(DomainError::UnknownTrack(incoming.track_id));
        }

        incoming.recorded_at = truncate_to_micros(incoming.recorded_at);
        let received_at = truncate_to_micros(Utc::now());

        match self.repo.insert_lap_if_absent(&incoming, received_at).await? {
            InsertLapOutcome::Inserted(lap) => Ok(RecordLapOutcome::Created(lap)),
            InsertLapOutcome::AlreadyExists(existing) => {
                if existing.matches_payload(&incoming) {
                    Ok(RecordLapOutcome::Duplicate(existing))
                } else {
                    Err(DomainError::ConflictingLapId(incoming.id))
                }
            }
        }
    }

    /// Sincroniza un lote offline de entre 1 y 500 vueltas sin abortar por rechazos individuales.
    ///
    /// Esta tolerancia parcial vive en `business` porque un cliente desconectado puede enviar
    /// vueltas acumuladas donde una entrada inválida o ya procesada no debe bloquear al resto.
    pub async fn sync_batch(&self, laps: Vec<NewLap>) -> Result<Vec<BatchItemResult>, DomainError> {
        let count = laps.len();
        if count == 0 || count > MAX_BATCH_SIZE {
            return Err(DomainError::InvalidBatchSize {
                count,
                min: 1,
                max: MAX_BATCH_SIZE,
            });
        }

        let mut results = Vec::with_capacity(count);
        for lap in laps {
            let id = lap.id;
            match self.record_lap(lap).await {
                Ok(RecordLapOutcome::Created(_)) => {
                    results.push(BatchItemResult {
                        id,
                        status: BatchItemStatus::Accepted,
                    });
                }
                Ok(RecordLapOutcome::Duplicate(_)) => {
                    results.push(BatchItemResult {
                        id,
                        status: BatchItemStatus::Duplicate,
                    });
                }
                Err(DomainError::Repository(msg)) => {
                    return Err(DomainError::Repository(msg));
                }
                Err(err) => {
                    results.push(BatchItemResult {
                        id,
                        status: BatchItemStatus::Rejected {
                            reason: err.code().to_string(),
                        },
                    });
                }
            }
        }

        Ok(results)
    }

    /// Calcula la clasificación completa de un circuito cuando hay novedades desde `updated_after`.
    ///
    /// La marca `server_time` se toma **antes** de consultar el repositorio (con 5 s de margen)
    /// para evitar perder vueltas escritas en paralelo entre la lectura y la respuesta.
    pub async fn get_leaderboard(
        &self,
        track_id: &str,
        updated_after: Option<DateTime<Utc>>,
    ) -> Result<Leaderboard, DomainError> {
        if !self.repo.track_exists(track_id).await? {
            return Err(DomainError::UnknownTrack(track_id.to_string()));
        }

        let server_time =
            truncate_to_micros(Utc::now() - Duration::seconds(LEADERBOARD_CLOCK_MARGIN_SECS));

        if let Some(since) = updated_after {
            if !self.repo.has_laps_received_after(track_id, since).await? {
                return Ok(Leaderboard {
                    track_id: track_id.to_string(),
                    changed: false,
                    server_time,
                    entries: Vec::new(),
                });
            }
        }

        let laps = self.repo.list_laps_for_track(track_id).await?;
        let mut best_by_driver: HashMap<String, Lap> = HashMap::new();

        for lap in laps {
            match best_by_driver.get(&lap.driver_id) {
                Some(current) if compare_laps(&lap, current) != Ordering::Less => {}
                _ => {
                    best_by_driver.insert(lap.driver_id.clone(), lap);
                }
            }
        }

        let mut ranked: Vec<Lap> = best_by_driver.into_values().collect();
        ranked.sort_by(compare_laps);

        let entries = ranked
            .into_iter()
            .enumerate()
            .map(|(idx, lap)| {
                let position = idx + 1;
                LeaderboardEntry {
                    position,
                    driver_id: lap.driver_id,
                    best_lap_ms: lap.lap_ms,
                    points: points_for_position(position),
                }
            })
            .collect();

        Ok(Leaderboard {
            track_id: track_id.to_string(),
            changed: true,
            server_time,
            entries,
        })
    }
}

fn compare_laps(a: &Lap, b: &Lap) -> Ordering {
    a.lap_ms
        .cmp(&b.lap_ms)
        .then_with(|| a.recorded_at.cmp(&b.recorded_at))
        .then_with(|| a.id.cmp(&b.id))
}
