//! `POST /v1/projects/{id}/exec` — argv direct, sans shell, plafonné.

use std::process::Stdio;
use std::sync::Arc;
use std::time::Duration;

use axum::extract::rejection::JsonRejection;
use axum::extract::{Path as UrlPath, State};
use axum::Json;
use serde::Deserialize;
use serde_json::{json, Value};
use tokio::io::AsyncReadExt;
use tokio::process::Command;
use tokio::task::JoinHandle;

use crate::error::{map_json_rejection, ApiError, ApiResult};
use crate::state::AppState;

const DEFAULT_TIMEOUT_MS: u64 = 15_000;
const MIN_TIMEOUT_MS: u64 = 100;
const MAX_TIMEOUT_MS: u64 = 120_000;
/// 128 Kio conservés par flux ; le reste est consommé puis jeté.
const MAX_STREAM_BYTES: usize = 128 * 1024;
const KILL_GRACE: Duration = Duration::from_secs(2);

#[derive(Debug, Deserialize)]
pub struct ExecBody {
    #[serde(default)]
    pub argv: Vec<String>,
    pub timeout_ms: Option<u64>,
}

pub async fn exec(
    State(state): State<Arc<AppState>>,
    UrlPath(id): UrlPath<String>,
    body: Result<Json<ExecBody>, JsonRejection>,
) -> ApiResult<Json<Value>> {
    let Json(body) = body.map_err(map_json_rejection)?;
    let project = state.project(&id)?;
    if !project.exec {
        return Err(ApiError::forbidden("exécution désactivée pour ce projet"));
    }
    let program = body
        .argv
        .first()
        .ok_or_else(|| ApiError::bad_request("argv ne peut pas être vide"))?
        .clone();
    if !project.allow.iter().any(|allowed| allowed == &program) {
        return Err(ApiError::binary_not_allowed(&program));
    }
    let timeout_ms = body.timeout_ms.unwrap_or(DEFAULT_TIMEOUT_MS);
    if !(MIN_TIMEOUT_MS..=MAX_TIMEOUT_MS).contains(&timeout_ms) {
        return Err(ApiError::bad_request(
            "timeout_ms doit être compris entre 100 et 120000",
        ));
    }

    let mut child = Command::new(&program)
        .args(&body.argv[1..])
        .current_dir(&project.root)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true)
        .spawn()
        .map_err(|err| match err.kind() {
            std::io::ErrorKind::NotFound => {
                ApiError::bad_request(format!("commande « {program} » introuvable"))
            }
            std::io::ErrorKind::PermissionDenied => {
                ApiError::forbidden(format!("commande « {program} » non exécutable"))
            }
            _ => ApiError::internal(),
        })?;

    let stdout = child.stdout.take().ok_or_else(ApiError::internal)?;
    let stderr = child.stderr.take().ok_or_else(ApiError::internal)?;
    let stdout_task = tokio::spawn(read_capped(stdout));
    let stderr_task = tokio::spawn(read_capped(stderr));

    let (code, timed_out) =
        match tokio::time::timeout(Duration::from_millis(timeout_ms), child.wait()).await {
            Ok(Ok(status)) => (status.code().unwrap_or(-1), false),
            Ok(Err(_)) => {
                let _ = child.kill().await;
                (-1, false)
            }
            Err(_) => {
                let _ = child.kill().await;
                let _ = child.wait().await;
                (-1, true)
            }
        };

    let (stdout, stdout_truncated) = join_capped(stdout_task).await;
    let (stderr, stderr_truncated) = join_capped(stderr_task).await;

    Ok(Json(json!({
        "code": code,
        "stdout": stdout,
        "stderr": stderr,
        "truncated": stdout_truncated || stderr_truncated,
        "timed_out": timed_out,
    })))
}

/// Lit un flux jusqu'à EOF en ne gardant que les 128 premiers Kio.
async fn read_capped<R: tokio::io::AsyncRead + Unpin>(mut reader: R) -> (String, bool) {
    let mut buffer = [0u8; 8192];
    let mut kept: Vec<u8> = Vec::new();
    let mut truncated = false;
    loop {
        match reader.read(&mut buffer).await {
            Ok(0) => break,
            Ok(read) => {
                let room = MAX_STREAM_BYTES.saturating_sub(kept.len());
                if room == 0 {
                    truncated = true;
                    continue;
                }
                let take = room.min(read);
                kept.extend_from_slice(&buffer[..take]);
                if take < read {
                    truncated = true;
                }
            }
            Err(_) => break,
        }
    }
    (String::from_utf8_lossy(&kept).into_owned(), truncated)
}

/// Attend la fin de la lecture sans bloquer indéfiniment si un petit-fils
/// garde le tube ouvert.
async fn join_capped(mut task: JoinHandle<(String, bool)>) -> (String, bool) {
    match tokio::time::timeout(KILL_GRACE, &mut task).await {
        Ok(Ok(value)) => value,
        _ => {
            task.abort();
            (String::new(), false)
        }
    }
}
