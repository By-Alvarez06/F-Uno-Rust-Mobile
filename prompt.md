# Fórmula Uno: telemetría y tiempos de vuelta, offline-first

## Rol y objetivo

Actúa como arquitecto de software senior en Rust y desarrollo móvil. Construye un proyecto base **que compile y funcione**, con dos partes:

- `backend/`: API en Rust con **arquitectura de 3 capas**.
- `mobile/`: app Flutter **offline-first** (solo frontend) que registra vueltas sin conexión y las sincroniza después.

El dominio es un juego de tiempos de carrera estilo Fórmula 1. Usa pilotos, equipos y circuitos **ficticios**. Es un proyecto didáctico: prefiere código claro a abstracciones que no se usen.

## Stack

- **Backend:** Rust, `axum`, `tokio`, `serde`, `sqlx` (PostgreSQL, con migraciones), `uuid`, `chrono`.
- **Infraestructura:** Docker Compose con la API y PostgreSQL.
- **Móvil:** Flutter, `sqflite`, `uuid`, `http`.
- **3D:** modelo creado en Blender, exportado a `.glb` y mostrado con `model_viewer_plus`. Blender solo produce el archivo; no se ejecuta dentro de la app.

## Modelo de datos

**Vuelta (`Lap`)**

| Campo | Tipo | Notas |
|---|---|---|
| `id` | UUID v4 | Lo genera el móvil. Es la clave de idempotencia. |
| `driver_id` | texto | Debe existir en el catálogo. |
| `track_id` | texto | Debe existir en el catálogo. |
| `lap_ms` | entero | Tiempo en milisegundos. |
| `recorded_at` | fecha UTC (RFC 3339) | Reloj del móvil. |
| `received_at` | fecha UTC | La asigna el servidor. El móvil no la envía. |

**Catálogo:** 12 pilotos y 3 circuitos con identificadores fijos (p. ej. `trk-costa`), iguales en la migración del backend y en los datos iniciales de la app. Con 12 pilotos se puede comprobar que el 11.º recibe 0 puntos.

## Backend (`backend/`)

Las dependencias van en un solo sentido: `presentation → business ← persistence`. `main.rs` solo las conecta.

### 1. `src/presentation/`

Traduce entre HTTP y el dominio. No contiene reglas de negocio.

**`POST /laps`** registra una vuelta:

| Caso | Respuesta |
|---|---|
| Vuelta nueva | `201` |
| Mismo `id` y mismos datos | `200`, sin duplicar |
| Mismo `id` y datos distintos | `409` |
| Datos que incumplen una regla | `422` |

**`POST /sync/batch`** recibe entre 1 y 500 vueltas. Una vuelta inválida no cancela el resto: responde `200` con un resultado por vuelta.

```json
{ "results": [
  { "id": "…", "status": "accepted" },
  { "id": "…", "status": "duplicate" },
  { "id": "…", "status": "rejected", "reason": "lap_too_fast" }
] }
```

**`GET /leaderboard?track_id=...&updated_after=...`** devuelve la clasificación de un circuito:

- `track_id` es obligatorio y `updated_after` es opcional.
- Si hay vueltas con `received_at` posterior a `updated_after`, o si no se envía ese parámetro, devuelve la clasificación **completa**. Una sola vuelta puede cambiar la posición y los puntos de todos, así que no basta con enviar las filas modificadas.
- Si no hay cambios, devuelve `"changed": false` y `entries` vacío.
- `server_time` es la hora del servidor tomada **antes** de consultar, menos 5 segundos de margen. El móvil la guarda y la envía como el siguiente `updated_after`; así no depende de su propio reloj.

```json
{ "track_id": "trk-costa", "changed": true, "server_time": "2026-01-01T12:00:00Z",
  "entries": [ { "position": 1, "driver_id": "drv-01", "best_lap_ms": 71234, "points": 25 } ] }
```

Todos los errores usan el formato `{ "error": { "code": "...", "message": "..." } }`.

### 2. `src/business/`

- `RaceService` y el trait `RaceRepository`.
- Reglas:
  - `lap_ms` debe ser mayor que `40000`, definido como constante con nombre.
  - No se guardan dos vueltas con el mismo `id`.
  - El piloto y el circuito deben existir.
- Clasificación: cuenta solo la **mejor vuelta de cada piloto** en ese circuito, de menor a mayor. Los empates se resuelven por `recorded_at` más antiguo y después por `id`.
- Puntos según la posición: 25, 18, 15, 12, 10, 8, 6, 4, 2, 1. Desde el 11.º, 0.
- Errores propios del dominio, que `presentation` convierte en códigos HTTP.
- **Prohibido importar `axum` o `sqlx`.**

### 3. `src/persistence/`

- `PgRaceRepository` implementa `RaceRepository` con PostgreSQL.
- `id` es clave primaria y la inserción es atómica (`ON CONFLICT DO NOTHING`), para que dos envíos simultáneos no dupliquen la vuelta.
- Las migraciones se aplican al arrancar.
- El proyecto debe compilar sin una base de datos activa: usa `sqlx::query` en lugar de las macros `query!`.

### 4. Pruebas

Pruebas unitarias en `business/` con un repositorio en memoria; `cargo test` debe pasar **sin PostgreSQL**. Cubre al menos:

- límite de `lap_ms`: 40000 se rechaza y 40001 se acepta;
- reenvío idéntico y reenvío con datos distintos;
- lote con vueltas válidas, duplicadas e inválidas;
- mejor vuelta por piloto, empates y puntos, incluido el 11.º puesto.

## App móvil (`mobile/`)

Separa la interfaz, la lógica y el acceso a datos. Los widgets no ejecutan SQL ni HTTP.

### 1. Simulación

- Selector de piloto y circuito, y visor 3D del monoplaza.
- Botón **"Iniciar / Registrar vuelta"**: al iniciar, corre una vuelta simulada de unos 8 segundos con el cronómetro acelerado; al terminar, guarda un tiempo aleatorio de entre 60 000 y 95 000 ms.
- El modelo va incluido en la app (`mobile/assets/models/car.glb`), para que también funcione en modo avión. Si el archivo falta o no carga, muestra una imagen fija y permite seguir registrando vueltas.

### 2. Guardado local

- Cada vuelta se guarda al instante en SQLite con un `UUID` y `sync_status = 'pending'`, haya o no conexión.
- Estados: `pending`, `synced` y `rejected` (con su motivo).

### 3. Leaderboard

- Lee **siempre** de SQLite; nunca espera a la red para mostrarse.
- Combina la última clasificación descargada con las vueltas locales pendientes y marca estas últimas como provisionales.
- Muestra la fecha de la última sincronización y cuántas vueltas quedan pendientes.

### 4. Botón "Sincronizar"

1. Envía las vueltas `pending` a `POST /sync/batch`, en grupos de hasta 500.
2. Marca `accepted` y `duplicate` como `synced`, y `rejected` como `rejected`.
3. Descarga `GET /leaderboard` de cada circuito con su último `server_time` como `updated_after`.
4. Guarda la clasificación y el nuevo `server_time` en una misma transacción.

Si falla la red, las vueltas siguen `pending`, se muestra un mensaje claro y se puede reintentar sin crear duplicados. El botón se desactiva mientras sincroniza.

La URL del backend es configurable con `--dart-define=API_URL=...`. Por defecto es `http://10.0.2.2:8080` (emulador de Android); documenta el valor para el simulador de iOS y para un teléfono físico, y permite HTTP sin cifrar solo en desarrollo.

### 5. Pruebas

Prueba la lógica de sincronización con un cliente HTTP simulado: éxito, rechazo parcial y fallo de red.

## Fuera de alcance

Autenticación, sincronización en segundo plano, telemetría en tiempo real, controles de conducción y despliegue en la nube.

## Entregables

1. Árbol de carpetas de `backend/` y `mobile/`, y `docker-compose.yml` en la raíz.
2. Código completo, sin `TODO` ni fragmentos omitidos. Los comentarios explican **por qué** cada regla vive en su capa, no lo que hace cada línea.
3. `README.md` con los comandos para arrancar, probar y usar la app, y ejemplos de `curl` para cada endpoint.
4. Arquitectura de la solución

El repositorio ya contiene un proyecto de `cargo new` sin código útil en la raíz. Convierte su `Cargo.toml` en un workspace con `backend` como miembro y elimina el `src/` de la raíz.

## Orden de trabajo

Avanza por etapas y verifica cada una antes de seguir:

1. `business/` y sus pruebas.
2. `persistence/`, `presentation/` y Docker Compose.
3. App: base de datos local, simulación y leaderboard.
4. Sincronización de extremo a extremo.

Si una decisión no está definida aquí, elige la opción más simple y anótala en el `README.md`.

## Criterios de aceptación

- [ ] `cargo test` pasa sin PostgreSQL y `cargo clippy --all-targets -- -D warnings` no da avisos.
- [ ] No hay referencias a `axum` ni `sqlx` en `backend/src/business/`.
- [ ] `docker compose up --build` deja la API respondiendo en el puerto 8080.
- [ ] Enviar dos veces el mismo lote no crea duplicados.
- [ ] `flutter analyze` y `flutter test` pasan sin errores.
- [ ] En modo avión se pueden registrar 3 vueltas, cerrar la app, volver a abrirla y verlas en el leaderboard.
- [ ] Al recuperar la conexión y pulsar "Sincronizar", esas 3 vueltas quedan como `synced` y aparecen en `GET /leaderboard`.

Al terminar, indica qué criterios comprobaste ejecutándolos y cuáles no pudiste comprobar.
