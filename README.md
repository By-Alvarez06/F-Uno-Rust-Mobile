# Fórmula Uno — Telemetría y Tiempos de Vuelta (Offline-First)

Proyecto didáctico completo con **backend en Rust** en arquitectura de 3 capas (`axum` + `sqlx` + PostgreSQL) y **app móvil en Flutter** con soporte **offline-first** (`sqflite` + sincronización incremental por lotes + visor 3D `.glb` generado en Blender).

<img width="1078" height="604" alt="image" src="https://github.com/user-attachments/assets/682551e5-9f7d-4ce2-ac55-7eb0f4cb0e0f" />


---

## Arquitectura de la solución

### Backend (`backend/`): `presentation → business ← persistence`

```text
+--------------------+         +-------------------------------+         +--------------------+
|   presentation/    | ------> |           business/           | <------ |    persistence/    |
|  (Axum, DTOs JSON, |         | (RaceService, RaceRepository, |         | (PgRaceRepository, |
|  códigos HTTP)     |         |  reglas F1, DomainError)      |         |  sqlx, PostgreSQL) |
+--------------------+         +-------------------------------+         +--------------------+
          ^                                                                         ^
          |                                                                         |
          +------------------------------- main.rs ---------------------------------+
                             (solo carga configuración y cablea capas)
```

**Por qué cada regla vive en su capa:**
- **`business/`** (sin importar `axum` ni `sqlx`):
  - `MIN_LAP_MS = 40_000`: invariante deportiva/anti-trampas (`lap_ms > 40000`).
  - Idempotencia semántica (`Lap::matches_payload`): distingue entre reintento seguro (mismo `id` y mismos datos) y conflicto (`ConflictingLapId`).
  - Tolerancia parcial en lotes (`MAX_BATCH_SIZE = 500`): un rechazo individual no aborta las demás vueltas válidas.
  - Clasificación F1: solo cuenta la mejor vuelta de cada piloto en el circuito (`lap_ms ASC`, desempate `recorded_at ASC`, `id ASC`) y asigna puntos `25, 18, 15, 12, 10, 8, 6, 4, 2, 1` (11.º en adelante = `0`).
  - `server_time` con 5 s de margen tomado **antes** de consultar, para no perder vueltas concurrentes en la siguiente petición con `updated_after`.
- **`persistence/`**:
  - Atomicidad física por clave primaria (`INSERT INTO laps ... ON CONFLICT (id) DO NOTHING`), evitando duplicados ante peticiones simultáneas.
  - Consultas en tiempo de ejecución (`sqlx::query` / `sqlx::query_scalar`) para compilar sin PostgreSQL activo; migraciones aplicadas al arrancar.
- **`presentation/`**:
  - Traduce peticiones HTTP/JSON a tipos del dominio y convierte `DomainError` en códigos HTTP (`201`, `200`, `409`, `422`, `400`) bajo el formato uniforme `{ "error": { "code": "...", "message": "..." } }`.

### App móvil (`mobile/`): `ui → logic → data`

```text
+--------------------+         +------------------------+         +----------------------+
|        ui/         | ------> |         logic/         | ------> |        data/         |
| (SimulationScreen, |         | (RaceController,       |         | (SqfliteRaceStore,   |
|  LeaderboardScreen,|         |  SyncService,          |         |  HttpRaceApiClient,  |
|  CarViewerCard)    |         |  mergeLeaderboard)     |         |  catálogo fijo)      |
+--------------------+         +------------------------+         +----------------------+
```

- Los widgets nunca ejecutan SQL ni HTTP directamente.
- Cada vuelta simulada se guarda al instante en SQLite (`sync_status = 'pending'`) con UUID v4.
- El Leaderboard lee siempre de SQLite y combina la última clasificación remota descargada con las vueltas locales pendientes (marcadas como **Provisional**).
- Al sincronizar: envía pendientes en lotes de hasta `500` a `POST /sync/batch`, marca `accepted`/`duplicate` como `synced` y `rejected` como `rejected` (con motivo), y luego actualiza cada circuito con `GET /leaderboard?updated_after=<server_time>` guardando clasificación y cursor dentro de la misma transacción SQLite.

---

## Árbol de carpetas

```text
.
├── Cargo.toml                                  # Workspace Rust
├── docker-compose.yml                          # Orquestación API + PostgreSQL 16
├── README.md
├── assets/                                     # Fuentes Blender del monoplaza
│   ├── f1_car.blend
│   ├── f1_car_mobile.glb
│   └── f1_car_mobile_render.png
├── backend/
│   ├── Cargo.toml
│   ├── Dockerfile
│   ├── migrations/
│   │   └── 20260101000000_initial_schema.sql   # Tablas + catálogo (12 pilotos, 3 circuitos)
│   └── src/
│       ├── lib.rs
│       ├── main.rs                             # Cableado de dependencias y arranque
│       ├── business/
│       │   ├── mod.rs
│       │   ├── error.rs
│       │   ├── models.rs
│       │   ├── repository.rs
│       │   ├── service.rs
│       │   └── tests.rs                        # Pruebas unitarias en memoria (sin Postgres)
│       ├── persistence/
│       │   ├── mod.rs
│       │   └── pg_repository.rs
│       └── presentation/
│           ├── mod.rs
│           ├── dto.rs
│           ├── error.rs
│           ├── handlers.rs
│           └── routes.rs
└── mobile/
    ├── pubspec.yaml
    ├── assets/
    │   ├── images/car_fallback.png             # Imagen fija de respaldo offline
    │   └── models/car.glb                      # Modelo 3D Blender embebido en la app
    ├── android/app/src/
    │   ├── main/AndroidManifest.xml
    │   └── debug/AndroidManifest.xml           # HTTP sin cifrar solo en debug/desarrollo
    ├── ios/Runner/Info.plist                   # NSAllowsLocalNetworking para dev local
    ├── lib/
    │   ├── main.dart
    │   ├── config/app_config.dart              # --dart-define=API_URL=...
    │   ├── data/
    │   │   ├── catalog.dart
    │   │   ├── local_race_store.dart
    │   │   ├── models.dart
    │   │   └── race_api_client.dart
    │   ├── logic/
    │   │   ├── leaderboard_merger.dart
    │   │   ├── race_controller.dart
    │   │   └── sync_service.dart
    │   └── ui/
    │       ├── screens/
    │       │   ├── home_screen.dart
    │       │   ├── leaderboard_screen.dart
    │       │   └── simulation_screen.dart
    │       └── widgets/car_viewer_card.dart
    └── test/
        └── sync_service_test.dart              # Pruebas con MockClient e InMemoryRaceStore
```

---

## Decisiones de diseño simples adoptadas

1. **Precisión de microsegundos en `recorded_at`**: PostgreSQL `TIMESTAMPTZ` almacena microsegundos, mientras que los clientes pueden enviar nanosegundos. `business/models.rs` trunca a microsegundos al guardar y comparar en `matches_payload` para evitar falsos `409 Conflict` al reenviar la misma vuelta.
2. **Consultas dinámicas (`sqlx::query`)**: evita requerir `DATABASE_URL` o `.sqlx/` offline durante `cargo build` / `cargo test` y en el build multi-stage de Docker.
3. **Catálogo ficticio fijo idéntico en backend y móvil**: 12 pilotos (`drv-01`..`drv-12`) y 3 circuitos (`trk-costa`, `trk-andes`, `trk-puerto`).
4. **HTTP sin cifrar solo en desarrollo**: habilitado únicamente en `mobile/android/app/src/debug/AndroidManifest.xml` (`usesCleartextTraffic="true"`) y `NSAllowsLocalNetworking` en iOS; las builds de release Android mantienen el tráfico en texto claro bloqueado.
5. **UI Flutter 3.50+ (`material_ui`)**: se importa `package:material_ui/material_ui.dart` según las guías de deprecación vigentes en el SDK instalado.

---

## Cómo arrancar y probar

### 1. Backend con Docker Compose (API en `http://localhost:8080`)

```bash
docker compose up --build
```

Para detener y limpiar los volúmenes:

```bash
docker compose down -v
```

### 2. Pruebas y linter del Backend (sin PostgreSQL)

```bash
cargo test
cargo clippy --all-targets -- -D warnings
```

### 3. App móvil Flutter (`mobile/`)

Instalar dependencias, analizar y ejecutar pruebas unitarias de sincronización:

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
```

Ejecutar la app apuntando al backend local según el entorno:

- **Emulador Android** (valor por defecto):
  ```bash
  flutter run
  # equivalente a: flutter run --dart-define=API_URL=http://10.0.2.2:8080
  ```
- **Simulador iOS**:
  ```bash
  flutter run --dart-define=API_URL=http://127.0.0.1:8080
  ```
- **Teléfono físico Android por USB** (recomendado, evita aislamiento de Wi-Fi o firewall):
  ```bash
  adb reverse tcp:8080 tcp:8080
  flutter run --dart-define=API_URL=http://127.0.0.1:8080
  ```
- **Teléfono físico en la misma red Wi-Fi** (reemplaza por la IP LAN de tu PC y permite el puerto `8080` en el firewall si aplica):
  ```bash
  flutter run --dart-define=API_URL=http://192.168.1.50:8080
  ```

---
## Capturas de funcionamiento en Dispositivo Movil

### Pantalla principal con el auto realizado en Blender, corredores y pistas a seleccionar
<img width="468" height="1040" alt="image" src="https://github.com/user-attachments/assets/d674fb6b-2172-46d5-93fe-6ee09a2dc97b" />

### Registro de vueltas realizadas por los pilotos, según las pistas guardadas de forma local
<img width="468" height="1040" alt="image" src="https://github.com/user-attachments/assets/09bd5a8e-df4b-4ab1-ac7a-2bb0e5fdd2de" />

### Tabla de Posiciones filtrado por pista, y botón para sincronizar a la BD en línea
<img width="468" height="1040" alt="image" src="https://github.com/user-attachments/assets/b0081fc7-23ab-40da-b6cd-4ad178e86750" />


---

## Ejemplos de `curl` para cada endpoint

### Healthcheck

```bash
curl -i http://localhost:8080/health
```

### `POST /laps` (nueva `201`, reintento idéntico `200`, conflicto `409`, regla `422`)

```bash
LAP_ID="11111111-1111-4111-8111-111111111111"

# 1) Registro nuevo -> 201 Created
curl -i -X POST http://localhost:8080/laps \
  -H "Content-Type: application/json" \
  -d "{
    \"id\": \"$LAP_ID\",
    \"driver_id\": \"drv-01\",
    \"track_id\": \"trk-costa\",
    \"lap_ms\": 71234,
    \"recorded_at\": \"2026-01-01T12:00:00Z\"
  }"

# 2) Reenvío idéntico -> 200 OK (sin duplicar)
curl -i -X POST http://localhost:8080/laps \
  -H "Content-Type: application/json" \
  -d "{
    \"id\": \"$LAP_ID\",
    \"driver_id\": \"drv-01\",
    \"track_id\": \"trk-costa\",
    \"lap_ms\": 71234,
    \"recorded_at\": \"2026-01-01T12:00:00Z\"
  }"

# 3) Mismo UUID con datos distintos -> 409 Conflict
curl -i -X POST http://localhost:8080/laps \
  -H "Content-Type: application/json" \
  -d "{
    \"id\": \"$LAP_ID\",
    \"driver_id\": \"drv-01\",
    \"track_id\": \"trk-costa\",
    \"lap_ms\": 70999,
    \"recorded_at\": \"2026-01-01T12:00:00Z\"
  }"

# 4) Vuelta demasiado rápida (<= 40000 ms) -> 422 Unprocessable Entity
curl -i -X POST http://localhost:8080/laps \
  -H "Content-Type: application/json" \
  -d '{
    "id": "22222222-2222-4222-8222-222222222222",
    "driver_id": "drv-02",
    "track_id": "trk-costa",
    "lap_ms": 40000,
    "recorded_at": "2026-01-01T12:01:00Z"
  }'
```

### `POST /sync/batch`

```bash
curl -i -X POST http://localhost:8080/sync/batch \
  -H "Content-Type: application/json" \
  -d '{
    "laps": [
      {
        "id": "11111111-1111-4111-8111-111111111111",
        "driver_id": "drv-01",
        "track_id": "trk-costa",
        "lap_ms": 71234,
        "recorded_at": "2026-01-01T12:00:00Z"
      },
      {
        "id": "33333333-3333-4333-8333-333333333333",
        "driver_id": "drv-03",
        "track_id": "trk-costa",
        "lap_ms": 72500,
        "recorded_at": "2026-01-01T12:02:00Z"
      },
      {
        "id": "44444444-4444-4444-8444-444444444444",
        "driver_id": "drv-04",
        "track_id": "trk-costa",
        "lap_ms": 39000,
        "recorded_at": "2026-01-01T12:03:00Z"
      }
    ]
  }'
```

### `GET /leaderboard`

```bash
# Clasificación completa inicial
curl -i "http://localhost:8080/leaderboard?track_id=trk-costa"

# Consulta incremental usando el server_time devuelto anteriormente
curl -i "http://localhost:8080/leaderboard?track_id=trk-costa&updated_after=2026-01-01T12:05:00Z"
```
