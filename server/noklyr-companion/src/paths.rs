//! Sécurité des chemins : validation, canonicalisation, confinement au projet.

use std::path::{Component, Path, PathBuf};

use sha2::{Digest, Sha256};

use crate::error::ApiError;

/// Canonicalise le chemin d'un projet au démarrage.
pub fn canonical_root(raw: &str) -> Result<PathBuf, String> {
    let canonical = std::fs::canonicalize(raw)
        .map_err(|e| format!("chemin inaccessible ({e})"))?;
    if !canonical.is_dir() {
        return Err("le chemin n'est pas un dossier".to_string());
    }
    Ok(canonical)
}

/// 8 premiers caractères hexadécimaux de sha256(chemin canonique).
pub fn project_id(root: &Path) -> String {
    let digest = Sha256::digest(root.to_string_lossy().as_bytes());
    digest[..4].iter().map(|b| format!("{b:02x}")).collect()
}

/// Découpe un chemin relatif en segments sûrs.
///
/// Refuse les chemins absolus, tout segment `..`, et les octets nuls.
/// Les segments `.` et les séparateurs vides sont retirés.
pub fn rel_segments(rel: &str) -> Result<Vec<String>, ApiError> {
    let trimmed = rel.trim();
    if trimmed.contains('\0') {
        return Err(ApiError::bad_request("chemin invalide"));
    }
    if trimmed.is_empty() {
        return Ok(Vec::new());
    }
    let path = Path::new(trimmed);
    if path.is_absolute() {
        return Err(ApiError::bad_request("les chemins absolus sont interdits"));
    }
    let mut segments = Vec::new();
    for component in path.components() {
        match component {
            Component::Normal(part) => segments.push(part.to_string_lossy().into_owned()),
            Component::CurDir => {}
            Component::ParentDir => {
                return Err(ApiError::bad_request("le segment « .. » est interdit"));
            }
            Component::RootDir | Component::Prefix(_) => {
                return Err(ApiError::bad_request("les chemins absolus sont interdits"));
            }
        }
    }
    Ok(segments)
}

/// Chemin relatif normalisé, tel qu'il est renvoyé au téléphone.
pub fn display_path(segments: &[String]) -> String {
    if segments.is_empty() { ".".to_string() } else { segments.join("/") }
}

/// Résout une lecture : la cible doit exister et rester dans la racine.
pub fn resolve_read(root: &Path, rel: &str) -> Result<PathBuf, ApiError> {
    let segments = rel_segments(rel)?;
    let target = join(root, &segments);
    let canonical = std::fs::canonicalize(&target).map_err(map_io)?;
    if !canonical.starts_with(root) {
        return Err(ApiError::forbidden("chemin hors du projet"));
    }
    Ok(canonical)
}

/// Résout une écriture : canonicalise la cible si elle existe, sinon son
/// plus proche ancêtre existant (la partie manquante sera créée).
pub fn resolve_write(root: &Path, rel: &str) -> Result<PathBuf, ApiError> {
    let segments = rel_segments(rel)?;
    if segments.is_empty() {
        return Err(ApiError::bad_request("chemin vide"));
    }
    let target = join(root, &segments);

    if target.exists() {
        let canonical = std::fs::canonicalize(&target).map_err(map_io)?;
        if !canonical.starts_with(root) {
            return Err(ApiError::forbidden("chemin hors du projet"));
        }
        return Ok(canonical);
    }

    let mut ancestor = target.clone();
    let mut missing: Vec<std::ffi::OsString> = Vec::new();
    loop {
        let Some(name) = ancestor.file_name().map(|n| n.to_os_string()) else {
            return Err(ApiError::bad_request("chemin invalide"));
        };
        missing.push(name);
        if !ancestor.pop() {
            return Err(ApiError::bad_request("chemin invalide"));
        }
        if ancestor.exists() {
            break;
        }
    }

    let canonical_ancestor = std::fs::canonicalize(&ancestor).map_err(map_io)?;
    if !canonical_ancestor.starts_with(root) {
        return Err(ApiError::forbidden("chemin hors du projet"));
    }
    if !canonical_ancestor.is_dir() {
        return Err(ApiError::bad_request("un dossier du chemin est un fichier"));
    }
    let mut resolved = canonical_ancestor;
    for name in missing.into_iter().rev() {
        resolved.push(name);
    }
    Ok(resolved)
}

fn join(root: &Path, segments: &[String]) -> PathBuf {
    let mut target = root.to_path_buf();
    for segment in segments {
        target.push(segment);
    }
    target
}

fn map_io(err: std::io::Error) -> ApiError {
    match err.kind() {
        std::io::ErrorKind::NotFound => ApiError::not_found("chemin introuvable"),
        std::io::ErrorKind::PermissionDenied => ApiError::forbidden("accès refusé par le système"),
        std::io::ErrorKind::InvalidInput => ApiError::bad_request("chemin invalide"),
        _ => ApiError::internal(),
    }
}
