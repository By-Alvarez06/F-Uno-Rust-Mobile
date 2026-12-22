use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::extract::{FromRequest, FromRequestParts, Query, Request};
use axum::http::request::Parts;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::de::DeserializeOwned;
use serde::Serialize;

use crate::business::error::DomainError;

#[derive(Debug, Serialize)]
pub struct ErrorDetail {
    pub code: String,
    pub message: String,
}

#[derive(Debug, Serialize)]
pub struct ErrorEnvelope {
    pub error: ErrorDetail,
}

/// Traduce errores del dominio y fallos de parsing HTTP al formato uniforme
/// `{ "error": { "code": "...", "message": "..." } }`.
///
/// La traducción HTTP vive aquí para que `business` ignore códigos de estado como 409 o 422.
#[derive(Debug)]
pub struct ApiError {
    status: StatusCode,
    code: String,
    message: String,
}

impl ApiError {
    pub fn new(status: StatusCode, code: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            status,
            code: code.into(),
            message: message.into(),
        }
    }
}

impl From<DomainError> for ApiError {
    fn from(err: DomainError) -> Self {
        match &err {
            DomainError::ConflictingLapId(_) => {
                Self::new(StatusCode::CONFLICT, err.code(), err.to_string())
            }
            DomainError::LapTooFast { .. }
            | DomainError::UnknownDriver(_)
            | DomainError::UnknownTrack(_)
            | DomainError::InvalidBatchSize { .. } => {
                Self::new(StatusCode::UNPROCESSABLE_ENTITY, err.code(), err.to_string())
            }
            DomainError::Repository(detail) => {
                tracing::error!(error = %detail, "repository failure");
                Self::new(
                    StatusCode::INTERNAL_SERVER_ERROR,
                    err.code(),
                    "internal persistence error",
                )
            }
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = ErrorEnvelope {
            error: ErrorDetail {
                code: self.code,
                message: self.message,
            },
        };
        (self.status, Json(body)).into_response()
    }
}

/// Extractor JSON personalizado para asegurar que cualquier error de deserialización devuelva
/// nuestro sobre JSON estándar en lugar de texto plano.
pub struct ApiJson<T>(pub T);

impl<S, T> FromRequest<S> for ApiJson<T>
where
    T: DeserializeOwned,
    S: Send + Sync,
    Json<T>: FromRequest<S, Rejection = JsonRejection>,
{
    type Rejection = ApiError;

    async fn from_request(req: Request, state: &S) -> Result<Self, Self::Rejection> {
        match Json::<T>::from_request(req, state).await {
            Ok(Json(value)) => Ok(Self(value)),
            Err(rejection) => Err(ApiError::new(
                StatusCode::BAD_REQUEST,
                "invalid_request",
                rejection.body_text(),
            )),
        }
    }
}

/// Extractor Query personalizado para devolver errores JSON coherentes cuando falta `track_id`
/// o `updated_after` no tiene formato RFC 3339 válido.
pub struct ApiQuery<T>(pub T);

impl<S, T> FromRequestParts<S> for ApiQuery<T>
where
    T: DeserializeOwned,
    S: Send + Sync,
    Query<T>: FromRequestParts<S, Rejection = QueryRejection>,
{
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Self, Self::Rejection> {
        match Query::<T>::from_request_parts(parts, state).await {
            Ok(Query(value)) => Ok(Self(value)),
            Err(rejection) => Err(ApiError::new(
                StatusCode::BAD_REQUEST,
                "invalid_query",
                rejection.body_text(),
            )),
        }
    }
}
