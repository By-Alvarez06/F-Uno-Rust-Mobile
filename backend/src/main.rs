use std::env;
use std::net::SocketAddr;
use std::sync::Arc;
use std::time::Duration;

use sqlx::postgres::PgPoolOptions;
use tokio::net::TcpListener;
use tracing_subscriber::EnvFilter;

use backend::business::service::RaceService;
use backend::persistence::PgRaceRepository;
use backend::presentation::build_router;

/// Punto de entrada: solo conecta configuración, pool PostgreSQL, migraciones y router HTTP.
#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("backend=info")),
        )
        .init();

    let database_url = env::var("DATABASE_URL")
        .unwrap_or_else(|_| "postgres://funo:funo@localhost:5432/funo".to_string());
    let port: u16 = env::var("PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(8080);

    let pool = connect_with_retry(&database_url).await;
    let repository = PgRaceRepository::new(pool);

    repository
        .migrate()
        .await
        .expect("failed to apply database migrations");

    let service = Arc::new(RaceService::new(repository));
    let app = build_router(service);

    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    tracing::info!(%addr, "Formula Uno API listening");
    let listener = TcpListener::bind(addr)
        .await
        .expect("failed to bind TCP listener");
    axum::serve(listener, app)
        .await
        .expect("HTTP server failed");
}

async fn connect_with_retry(database_url: &str) -> sqlx::PgPool {
    let mut last_err = None;
    for attempt in 1..=15 {
        match PgPoolOptions::new()
            .max_connections(10)
            .acquire_timeout(Duration::from_secs(5))
            .connect(database_url)
            .await
        {
            Ok(pool) => return pool,
            Err(err) => {
                tracing::warn!(attempt, error = %err, "waiting for PostgreSQL");
                last_err = Some(err);
                tokio::time::sleep(Duration::from_secs(2)).await;
            }
        }
    }
    panic!("could not connect to PostgreSQL: {:?}", last_err);
}
