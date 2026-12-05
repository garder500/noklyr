//! Routage HTTP, authentification Bearer, `/health` et `/v1/projects`.

use std::sync::Arc;

use axum::extract::{Request, State};
use axum::http::header;
use axum::middleware::{self, Next};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use axum::extract::DefaultBodyLimit;
use serde_json::Value;

use crate::error::{ApiError, ApiResult};
use crate::state::AppState;
use crate::{exec, files, token, tree};

/// Corps maximal accepté (couvre un PUT de 1 Mio encodé en base64).
const MAX_BODY_BYTES: usize = 4 * 1024 * 1024;

pub fn router(state: Arc<AppState>) -> Router {
    let v1 = Router::new()
        .route("/projects", get(projects))
        .route("/projects/{id}/tree", get(tree::tree))
        .route("/projects/{id}/file", get(files::get_file).put(files::put_file))
        .route("/projects/{id}/exec", post(exec::exec))
        .layer(middleware::from_fn_with_state(state.clone(), authorize));

    Router::new()
        .route("/health", get(health))
        .nest("/v1", v1)
        .fallback(not_found)
        .method_not_allowed_fallback(method_not_allowed)
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
        .with_state(state)
}

/// Le seul point qui décide qu'une requête `/v1/*` est authentifiée.
async fn authorize(
    State(state): State<Arc<AppState>>,
    request: Request,
    next: Next,
) -> Response {
    let presented = request
        .headers()
        .get(header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(bearer);
    match presented {
        Some(candidate) if token::constant_time_eq(candidate, &state.token) => {
            next.run(request).await
        }
        _ => ApiError::unauthorized().into_response(),
    }
}

fn bearer(value: &str) -> Option<&str> {
    let (scheme, rest) = value.split_once(' ')?;
    if scheme.eq_ignore_ascii_case("bearer") {
        Some(rest.trim())
    } else {
        None
    }
}

async fn health(State(state): State<Arc<AppState>>) -> Json<Value> {
    Json(state.health())
}

async fn projects(State(state): State<Arc<AppState>>) -> ApiResult<Json<Value>> {
    Ok(Json(state.projects_json()))
}

async fn not_found() -> ApiError {
    ApiError::not_found("route inconnue")
}

async fn method_not_allowed() -> ApiError {
    ApiError::method_not_allowed()
}
