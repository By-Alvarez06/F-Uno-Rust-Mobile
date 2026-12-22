use std::collections::{HashMap, HashSet};
use std::sync::Mutex;

use async_trait::async_trait;
use chrono::{DateTime, Duration, Utc};
use uuid::Uuid;

use crate::business::error::DomainError;
use crate::business::models::{
    truncate_to_micros, BatchItemStatus, Lap, NewLap, RecordLapOutcome, MAX_BATCH_SIZE, MIN_LAP_MS,
};
use crate::business::repository::{InsertLapOutcome, RaceRepository};
use crate::business::service::RaceService;

/// Repositorio en memoria para probar las reglas del dominio sin base de datos externa.
struct InMemoryRaceRepository {
    drivers: HashSet<String>,
    tracks: HashSet<String>,
    laps: Mutex<HashMap<Uuid, Lap>>,
}

impl InMemoryRaceRepository {
    fn seeded() -> Self {
        let drivers = (1..=12)
            .map(|i| format!("drv-{i:02}"))
            .collect::<HashSet<_>>();
        let tracks = ["trk-costa", "trk-andes", "trk-puerto"]
            .into_iter()
            .map(String::from)
            .collect::<HashSet<_>>();

        Self {
            drivers,
            tracks,
            laps: Mutex::new(HashMap::new()),
        }
    }

    fn seed_lap_with_received_at(&self, lap: Lap) {
        self.laps.lock().expect("mutex").insert(lap.id, lap);
    }

    fn len(&self) -> usize {
        self.laps.lock().expect("mutex").len()
    }
}

#[async_trait]
impl RaceRepository for InMemoryRaceRepository {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, DomainError> {
        Ok(self.drivers.contains(driver_id))
    }

    async fn track_exists(&self, track_id: &str) -> Result<bool, DomainError> {
        Ok(self.tracks.contains(track_id))
    }

    async fn insert_lap_if_absent(
        &self,
        lap: &NewLap,
        received_at: DateTime<Utc>,
    ) -> Result<InsertLapOutcome, DomainError> {
        let mut guard = self.laps.lock().expect("mutex");
        if let Some(existing) = guard.get(&lap.id) {
            return Ok(InsertLapOutcome::AlreadyExists(existing.clone()));
        }
        let stored = Lap {
            id: lap.id,
            driver_id: lap.driver_id.clone(),
            track_id: lap.track_id.clone(),
            lap_ms: lap.lap_ms,
            recorded_at: truncate_to_micros(lap.recorded_at),
            received_at: truncate_to_micros(received_at),
        };
        guard.insert(stored.id, stored.clone());
        Ok(InsertLapOutcome::Inserted(stored))
    }

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        since: DateTime<Utc>,
    ) -> Result<bool, DomainError> {
        let guard = self.laps.lock().expect("mutex");
        Ok(guard
            .values()
            .any(|lap| lap.track_id == track_id && lap.received_at > since))
    }

    async fn list_laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, DomainError> {
        let guard = self.laps.lock().expect("mutex");
        Ok(guard
            .values()
            .filter(|lap| lap.track_id == track_id)
            .cloned()
            .collect())
    }
}

fn sample_lap(id: Uuid, driver_id: &str, track_id: &str, lap_ms: i64) -> NewLap {
    NewLap {
        id,
        driver_id: driver_id.to_string(),
        track_id: track_id.to_string(),
        lap_ms,
        recorded_at: truncate_to_micros(Utc::now()),
    }
}

#[tokio::test]
async fn lap_ms_boundary_40000_rejected_and_40001_accepted() {
    let service = RaceService::new(InMemoryRaceRepository::seeded());

    let too_fast = sample_lap(Uuid::new_v4(), "drv-01", "trk-costa", MIN_LAP_MS);
    let err = service
        .record_lap(too_fast)
        .await
        .expect_err("40000 must fail");
    assert_eq!(
        err,
        DomainError::LapTooFast {
            lap_ms: 40_000,
            min_exclusive_ms: 40_000,
        }
    );

    let valid = sample_lap(Uuid::new_v4(), "drv-01", "trk-costa", MIN_LAP_MS + 1);
    let outcome = service
        .record_lap(valid.clone())
        .await
        .expect("40001 must succeed");
    assert!(matches!(outcome, RecordLapOutcome::Created(l) if l.id == valid.id && l.lap_ms == 40_001));
}

#[tokio::test]
async fn unknown_driver_and_track_are_rejected() {
    let service = RaceService::new(InMemoryRaceRepository::seeded());

    let bad_driver = sample_lap(Uuid::new_v4(), "drv-99", "trk-costa", 72_000);
    assert_eq!(
        service.record_lap(bad_driver).await.unwrap_err(),
        DomainError::UnknownDriver("drv-99".to_string())
    );

    let bad_track = sample_lap(Uuid::new_v4(), "drv-01", "trk-desconocido", 72_000);
    assert_eq!(
        service.record_lap(bad_track).await.unwrap_err(),
        DomainError::UnknownTrack("trk-desconocido".to_string())
    );
}

#[tokio::test]
async fn identical_resend_is_duplicate_and_different_payload_is_conflict() {
    let repo = InMemoryRaceRepository::seeded();
    let service = RaceService::new(repo);
    let id = Uuid::new_v4();
    let lap = sample_lap(id, "drv-02", "trk-andes", 68_500);

    assert!(matches!(
        service.record_lap(lap.clone()).await.unwrap(),
        RecordLapOutcome::Created(_)
    ));

    // Reenvío exacto -> idempotente (Duplicate) sin duplicar
    assert!(matches!(
        service.record_lap(lap.clone()).await.unwrap(),
        RecordLapOutcome::Duplicate(_)
    ));

    // Reenvío con mismo UUID pero tiempo distinto -> ConflictingLapId
    let mut modified = lap;
    modified.lap_ms = 68_501;
    assert_eq!(
        service.record_lap(modified).await.unwrap_err(),
        DomainError::ConflictingLapId(id)
    );
}

#[tokio::test]
async fn batch_handles_valid_duplicate_and_invalid_without_aborting() {
    let service = RaceService::new(InMemoryRaceRepository::seeded());

    let existing_id = Uuid::new_v4();
    let existing = sample_lap(existing_id, "drv-01", "trk-costa", 71_000);
    service.record_lap(existing.clone()).await.unwrap();

    let new_valid_id = Uuid::new_v4();
    let invalid_fast_id = Uuid::new_v4();
    let invalid_driver_id = Uuid::new_v4();
    let conflict_id = existing_id;

    let mut conflict = existing.clone();
    conflict.lap_ms = 70_000;

    let batch = vec![
        existing,
        sample_lap(new_valid_id, "drv-03", "trk-costa", 69_200),
        sample_lap(invalid_fast_id, "drv-04", "trk-costa", 39_999),
        sample_lap(invalid_driver_id, "drv-missing", "trk-costa", 75_000),
        conflict,
    ];

    let results = service.sync_batch(batch).await.unwrap();
    assert_eq!(results.len(), 5);
    assert_eq!(results[0].status, BatchItemStatus::Duplicate);
    assert_eq!(results[1].id, new_valid_id);
    assert_eq!(results[1].status, BatchItemStatus::Accepted);
    assert_eq!(
        results[2].status,
        BatchItemStatus::Rejected {
            reason: "lap_too_fast".to_string()
        }
    );
    assert_eq!(
        results[3].status,
        BatchItemStatus::Rejected {
            reason: "unknown_driver".to_string()
        }
    );
    assert_eq!(results[4].id, conflict_id);
    assert_eq!(
        results[4].status,
        BatchItemStatus::Rejected {
            reason: "conflicting_lap_id".to_string()
        }
    );
}

#[tokio::test]
async fn batch_enforces_size_limits_1_to_500() {
    let service = RaceService::new(InMemoryRaceRepository::seeded());

    let empty_err = service.sync_batch(vec![]).await.unwrap_err();
    assert_eq!(
        empty_err,
        DomainError::InvalidBatchSize {
            count: 0,
            min: 1,
            max: MAX_BATCH_SIZE,
        }
    );

    let too_many: Vec<NewLap> = (0..=MAX_BATCH_SIZE)
        .map(|_| sample_lap(Uuid::new_v4(), "drv-01", "trk-costa", 70_000))
        .collect();
    let over_err = service.sync_batch(too_many).await.unwrap_err();
    assert_eq!(
        over_err,
        DomainError::InvalidBatchSize {
            count: MAX_BATCH_SIZE + 1,
            min: 1,
            max: MAX_BATCH_SIZE,
        }
    );
}

#[tokio::test]
async fn leaderboard_best_lap_ties_and_f1_points_including_11th_and_12th() {
    let repo = InMemoryRaceRepository::seeded();
    let base_time = truncate_to_micros(Utc::now());

    // Dos vueltas para drv-01: solo cuenta la más rápida (61_000 ms).
    repo.seed_lap_with_received_at(Lap {
        id: Uuid::new_v4(),
        driver_id: "drv-01".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms: 65_000,
        recorded_at: base_time,
        received_at: base_time,
    });
    repo.seed_lap_with_received_at(Lap {
        id: Uuid::new_v4(),
        driver_id: "drv-01".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms: 61_000,
        recorded_at: base_time + Duration::seconds(10),
        received_at: base_time,
    });

    // Empate en tiempo entre drv-02 y drv-03 a 62_000 ms: gana drv-02 por recorded_at más antiguo.
    repo.seed_lap_with_received_at(Lap {
        id: Uuid::new_v4(),
        driver_id: "drv-03".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms: 62_000,
        recorded_at: base_time + Duration::seconds(5),
        received_at: base_time,
    });
    repo.seed_lap_with_received_at(Lap {
        id: Uuid::new_v4(),
        driver_id: "drv-02".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms: 62_000,
        recorded_at: base_time + Duration::seconds(1),
        received_at: base_time,
    });

    // Empate exacto de tiempo y recorded_at entre drv-04 y drv-05: desempata UUID menor.
    let id_small = Uuid::parse_str("00000000-0000-4000-8000-000000000001").unwrap();
    let id_large = Uuid::parse_str("00000000-0000-4000-8000-000000000002").unwrap();
    repo.seed_lap_with_received_at(Lap {
        id: id_large,
        driver_id: "drv-05".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms: 63_000,
        recorded_at: base_time,
        received_at: base_time,
    });
    repo.seed_lap_with_received_at(Lap {
        id: id_small,
        driver_id: "drv-04".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms: 63_000,
        recorded_at: base_time,
        received_at: base_time,
    });

    // Pilotos 6..=12 con tiempos crecientes.
    for i in 6..=12 {
        repo.seed_lap_with_received_at(Lap {
            id: Uuid::new_v4(),
            driver_id: format!("drv-{i:02}"),
            track_id: "trk-costa".to_string(),
            lap_ms: 63_000 + (i as i64 * 100),
            recorded_at: base_time,
            received_at: base_time,
        });
    }

    assert_eq!(repo.len(), 13);
    let service = RaceService::new(repo);
    let board = service.get_leaderboard("trk-costa", None).await.unwrap();

    assert!(board.changed);
    assert_eq!(board.entries.len(), 12);

    let expected_order_and_points = [
        ("drv-01", 61_000, 25),
        ("drv-02", 62_000, 18),
        ("drv-03", 62_000, 15),
        ("drv-04", 63_000, 12),
        ("drv-05", 63_000, 10),
        ("drv-06", 63_600, 8),
        ("drv-07", 63_700, 6),
        ("drv-08", 63_800, 4),
        ("drv-09", 63_900, 2),
        ("drv-10", 64_000, 1),
        ("drv-11", 64_100, 0),
        ("drv-12", 64_200, 0),
    ];

    for (idx, (drv, lap_ms, pts)) in expected_order_and_points.iter().enumerate() {
        let entry = &board.entries[idx];
        assert_eq!(entry.position, idx + 1);
        assert_eq!(entry.driver_id, *drv);
        assert_eq!(entry.best_lap_ms, *lap_ms);
        assert_eq!(entry.points, *pts);
    }
}

#[tokio::test]
async fn leaderboard_updated_after_returns_unchanged_or_full_standings() {
    let repo = InMemoryRaceRepository::seeded();
    let t0 = truncate_to_micros(Utc::now() - Duration::minutes(5));
    repo.seed_lap_with_received_at(Lap {
        id: Uuid::new_v4(),
        driver_id: "drv-01".to_string(),
        track_id: "trk-puerto".to_string(),
        lap_ms: 70_000,
        recorded_at: t0,
        received_at: t0,
    });

    let service = RaceService::new(repo);
    let unchanged = service
        .get_leaderboard("trk-puerto", Some(t0 + Duration::seconds(1)))
        .await
        .unwrap();
    assert!(!unchanged.changed);
    assert!(unchanged.entries.is_empty());

    let changed = service
        .get_leaderboard("trk-puerto", Some(t0 - Duration::seconds(1)))
        .await
        .unwrap();
    assert!(changed.changed);
    assert_eq!(changed.entries.len(), 1);
}
