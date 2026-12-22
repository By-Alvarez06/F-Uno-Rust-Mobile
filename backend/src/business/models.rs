use chrono::{DateTime, Timelike, Utc};
use uuid::Uuid;

/// Tiempo mínimo exclusivo de una vuelta válida en milisegundos.
///
/// Vive en `business` porque es una invariante anti-trampas y de integridad deportiva:
/// cualquier vuelta con `lap_ms <= 40000` es físicamente imposible en nuestros circuitos.
pub const MIN_LAP_MS: i64 = 40_000;

/// Límite de vueltas por lote en `POST /sync/batch`.
///
/// Protege la memoria y el tiempo de transacción del servidor cuando un móvil acumula
/// muchas vueltas offline; el cliente divide en grupos de hasta 500.
pub const MAX_BATCH_SIZE: usize = 500;

/// Margen de seguridad (en segundos) restado al `server_time` del leaderboard.
///
/// Garantiza que vueltas insertadas concurrentemente justo alrededor de la consulta no se
/// pierdan en la siguiente sincronización incremental con `updated_after`.
pub const LEADERBOARD_CLOCK_MARGIN_SECS: i64 = 5;

/// Tabla oficial de puntos de Fórmula 1 para los 10 primeros puestos (11.º en adelante = 0).
pub const F1_POINTS: [u32; 10] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Calcula los puntos F1 correspondientes a una posición base-1.
pub fn points_for_position(position: usize) -> u32 {
    if position == 0 {
        return 0;
    }
    F1_POINTS.get(position - 1).copied().unwrap_or(0)
}

/// Normaliza timestamps a precisión de microsegundos.
///
/// Se normaliza en el dominio para que los relojes con nanosegundos (p. ej. clientes móviles)
/// no generen falsos conflictos de idempotencia al comparar contra timestamps almacenados
/// con resolución de microsegundos.
pub fn truncate_to_micros(dt: DateTime<Utc>) -> DateTime<Utc> {
    let micros = (dt.nanosecond() / 1_000) * 1_000;
    dt.with_nanosecond(micros).unwrap_or(dt)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewLap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Lap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub received_at: DateTime<Utc>,
}

impl Lap {
    /// Verifica si una vuelta entrante con el mismo UUID coincide exactamente con la existente.
    ///
    /// Esta comparación pertenece al dominio porque define la semántica de idempotencia:
    /// mismo `id` + mismos datos = reintento seguro; mismo `id` + datos distintos = conflicto.
    pub fn matches_payload(&self, incoming: &NewLap) -> bool {
        self.id == incoming.id
            && self.driver_id == incoming.driver_id
            && self.track_id == incoming.track_id
            && self.lap_ms == incoming.lap_ms
            && truncate_to_micros(self.recorded_at) == truncate_to_micros(incoming.recorded_at)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RecordLapOutcome {
    Created(Lap),
    Duplicate(Lap),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BatchItemStatus {
    Accepted,
    Duplicate,
    Rejected { reason: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BatchItemResult {
    pub id: Uuid,
    pub status: BatchItemStatus,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LeaderboardEntry {
    pub position: usize,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Leaderboard {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntry>,
}
