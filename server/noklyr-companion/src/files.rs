//! `GET` / `PUT /v1/projects/{id}/file` — lecture et écriture atomique.

use std::io::Read;
use std::path::Path;
use std::sync::Arc;

use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::extract::{Path as UrlPath, Query, State};
use axum::Json;
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use serde::Deserialize;
use serde_json::{json, Value};

use crate::error::{map_json_rejection, map_query_rejection, ApiError, ApiResult};
use crate::paths;
use crate::state::AppState;
use crate::token;

pub const DEFAULT_MAX_BYTES: u64 = 65_536;
pub const MAX_MAX_BYTES: u64 = 1_048_576;

#[derive(Debug, Deserialize)]
pub struct FileQuery {
    pub path: Option<String>,
    pub max_bytes: Option<u64>,
}

#[derive(Debug, Deserialize)]
pub struct PutBody {
    pub content: String,
    pub encoding: Option<String>,
}

pub async fn get_file(
    State(state): State<Arc<AppState>>,
    UrlPath(id): UrlPath<String>,
    query: Result<Query<FileQuery>, QueryRejection>,
) -> ApiResult<Json<Value>> {
    let Query(query) = query.map_err(map_query_rejection)?;
    let project = state.project(&id)?;
    let max_bytes = query.max_bytes.unwrap_or(DEFAULT_MAX_BYTES);
    if !(1..=MAX_MAX_BYTES).contains(&max_bytes) {
        return Err(ApiError::bad_request(
            "max_bytes doit être compris entre 1 et 1048576",
        ));
    }
    let requested = query.path.unwrap_or_else(|| ".".to_string());
    let segments = paths::rel_segments(&requested)?;
    let target = paths::resolve_read(&project.root, &requested)?;

    let metadata = std::fs::metadata(&target).map_err(ApiError::from)?;
    if metadata.is_dir() {
        return Err(ApiError::bad_request("la cible est un dossier"));
    }
    if !metadata.is_file() {
        return Err(ApiError::bad_request("la cible n'est pas un fichier"));
    }

    let file = std::fs::File::open(&target).map_err(ApiError::from)?;
    let mut bytes = Vec::new();
    file.take(max_bytes.saturating_add(1))
        .read_to_end(&mut bytes)
        .map_err(ApiError::from)?;

    let truncated = bytes.len() as u64 > max_bytes;
    if truncated {
        bytes.truncate(max_bytes as usize);
    }
    let (encoding, content) = encode(&bytes);

    Ok(Json(json!({
        "path": paths::display_path(&segments),
        "size": metadata.len(),
        "truncated": truncated,
        "encoding": encoding,
        "content": content,
    })))
}

pub async fn put_file(
    State(state): State<Arc<AppState>>,
    UrlPath(id): UrlPath<String>,
    query: Result<Query<FileQuery>, QueryRejection>,
    body: Result<Json<PutBody>, JsonRejection>,
) -> ApiResult<Json<Value>> {
    let Query(query) = query.map_err(map_query_rejection)?;
    let Json(body) = body.map_err(map_json_rejection)?;
    let project = state.project(&id)?;
    if !project.write {
        return Err(ApiError::forbidden("projet en lecture seule"));
    }
    let requested = query.path.unwrap_or_default();
    if requested.trim().is_empty() {
        return Err(ApiError::bad_request("le paramètre path est obligatoire"));
    }
    let segments = paths::rel_segments(&requested)?;
    let target = paths::resolve_write(&project.root, &requested)?;
    if target.is_dir() {
        return Err(ApiError::bad_request("impossible d'écraser un dossier"));
    }

    let bytes = match body.encoding.as_deref().unwrap_or("utf-8") {
        "utf-8" | "utf8" => body.content.into_bytes(),
        "base64" => STANDARD
            .decode(body.content.as_bytes())
            .map_err(|_| ApiError::bad_request("contenu base64 invalide"))?,
        _ => {
            return Err(ApiError::bad_request(
                "encoding doit être « utf-8 » ou « base64 »",
            ))
        }
    };

    if let Some(parent) = target.parent() {
        std::fs::create_dir_all(parent).map_err(ApiError::from)?;
    }
    write_atomic(&target, &bytes)?;

    Ok(Json(json!({
        "path": paths::display_path(&segments),
        "size": bytes.len(),
    })))
}

/// Fichier temporaire dans le même dossier, puis `rename` (atomique).
fn write_atomic(target: &Path, bytes: &[u8]) -> Result<(), ApiError> {
    use std::io::Write;

    let parent = target
        .parent()
        .ok_or_else(|| ApiError::bad_request("chemin invalide"))?;
    let name = target
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "fichier".to_string());
    let temporary = parent.join(format!(".{name}.{}.tmp", token::random_hex(6)));

    let result = (|| -> std::io::Result<()> {
        let mut file = std::fs::File::create(&temporary)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        std::fs::rename(&temporary, target)
    })();

    if let Err(err) = result {
        let _ = std::fs::remove_file(&temporary);
        return Err(ApiError::from(err));
    }
    Ok(())
}

fn encode(bytes: &[u8]) -> (&'static str, String) {
    if bytes.contains(&0) {
        return ("base64", STANDARD.encode(bytes));
    }
    match std::str::from_utf8(bytes) {
        Ok(text) => ("utf-8", text.to_string()),
        // Coupe sur une frontière de caractère : le texte reste valide.
        Err(err) if err.error_len().is_none() => {
            ("utf-8", String::from_utf8_lossy(&bytes[..err.valid_up_to()]).into_owned())
        }
        Err(_) => ("base64", STANDARD.encode(bytes)),
    }
}
