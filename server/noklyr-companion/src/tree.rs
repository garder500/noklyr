//! `GET /v1/projects/{id}/tree` — arborescence limitée en profondeur.

use std::path::Path;
use std::sync::Arc;

use axum::extract::rejection::QueryRejection;
use axum::extract::{Path as UrlPath, Query, State};
use axum::Json;
use serde::Deserialize;
use serde_json::{json, Value};

use crate::error::{map_query_rejection, ApiError, ApiResult};
use crate::paths;
use crate::state::AppState;
use crate::timefmt;

/// Entrées masquées par défaut (`&hidden=1` pour les voir).
const HIDDEN: [&str; 5] = [".git", "node_modules", "target", ".dart_tool", "build"];

#[derive(Debug, Deserialize)]
pub struct TreeQuery {
    pub path: Option<String>,
    pub depth: Option<u32>,
    pub hidden: Option<String>,
}

struct Item {
    name: String,
    is_dir: bool,
    size: u64,
    modified: Option<String>,
}

pub async fn tree(
    State(state): State<Arc<AppState>>,
    UrlPath(id): UrlPath<String>,
    query: Result<Query<TreeQuery>, QueryRejection>,
) -> ApiResult<Json<Value>> {
    let Query(query) = query.map_err(map_query_rejection)?;
    let project = state.project(&id)?;
    let depth = query.depth.unwrap_or(1);
    if !(1..=3).contains(&depth) {
        return Err(ApiError::bad_request("depth doit être compris entre 1 et 3"));
    }
    let show_hidden = matches!(query.hidden.as_deref(), Some("1") | Some("true") | Some("yes"));
    let requested = query.path.unwrap_or_else(|| ".".to_string());
    let segments = paths::rel_segments(&requested)?;

    let directory = paths::resolve_read(&project.root, &requested)?;
    if !directory.is_dir() {
        return Err(ApiError::bad_request("le chemin n'est pas un dossier"));
    }

    let mut entries = Vec::new();
    collect(&directory, &segments.join("/"), depth, show_hidden, &project.root, &mut entries)?;

    Ok(Json(json!({
        "path": paths::display_path(&segments),
        "entries": entries,
    })))
}

fn collect(
    directory: &Path,
    prefix: &str,
    remaining: u32,
    show_hidden: bool,
    root: &Path,
    out: &mut Vec<Value>,
) -> Result<(), ApiError> {
    let reader = std::fs::read_dir(directory).map_err(read_dir_error)?;
    let mut items: Vec<Item> = Vec::new();

    for entry in reader.flatten() {
        let Ok(name) = entry.file_name().into_string() else { continue };
        if !show_hidden && HIDDEN.contains(&name.as_str()) {
            continue;
        }
        let path = entry.path();
        let is_symlink = entry.file_type().map(|t| t.is_symlink()).unwrap_or(false);
        // Un lien symbolique qui sort du projet n'est jamais listé.
        if is_symlink {
            match std::fs::canonicalize(&path) {
                Ok(target) if target.starts_with(root) => {}
                _ => continue,
            }
        }
        let Ok(metadata) = std::fs::metadata(&path) else { continue };
        if !metadata.is_dir() && !metadata.is_file() {
            continue;
        }
        items.push(Item {
            name,
            is_dir: metadata.is_dir(),
            size: metadata.len(),
            modified: metadata.modified().ok().map(timefmt::rfc3339),
        });
    }

    items.sort_by(|a, b| {
        b.is_dir
            .cmp(&a.is_dir)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            .then_with(|| a.name.cmp(&b.name))
    });

    for item in items {
        let relative = if prefix.is_empty() {
            item.name.clone()
        } else {
            format!("{prefix}/{}", item.name)
        };
        if item.is_dir {
            out.push(json!({ "name": relative, "kind": "dir" }));
            if remaining > 1 {
                let child = directory.join(&item.name);
                collect(&child, &relative, remaining - 1, show_hidden, root, out)?;
            }
        } else {
            let modified = item.modified.unwrap_or_default();
            out.push(json!({
                "name": relative,
                "kind": "file",
                "size": item.size,
                "modified": modified,
            }));
        }
    }
    Ok(())
}

fn read_dir_error(err: std::io::Error) -> ApiError {
    match err.kind() {
        std::io::ErrorKind::NotFound => ApiError::not_found("dossier introuvable"),
        std::io::ErrorKind::PermissionDenied => ApiError::forbidden("accès refusé au dossier"),
        std::io::ErrorKind::NotADirectory => ApiError::bad_request("le chemin n'est pas un dossier"),
        _ => ApiError::internal(),
    }
}
