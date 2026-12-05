//! Erreurs du compagnon : JSON pour l'API HTTP, texte pour la CLI.

use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde_json::json;

/// Résultat d'un handler : `Ok(T)` ou une erreur déjà au bon format.
pub type ApiResult<T> = Result<T, ApiError>;

/// Une requête mal formée (`?depth=abc`) doit répondre en JSON, pas en texte.
pub fn map_query_rejection(rejection: QueryRejection) -> ApiError {
    if rejection.status() == StatusCode::PAYLOAD_TOO_LARGE {
        ApiError::too_large("paramètres de requête trop longs")
    } else {
        ApiError::bad_request("paramètres de requête invalides")
    }
}

/// Idem pour un corps JSON illisible ou trop gros.
pub fn map_json_rejection(rejection: JsonRejection) -> ApiError {
    if rejection.status() == StatusCode::PAYLOAD_TOO_LARGE {
        ApiError::too_large("corps de requête trop volumineux")
    } else {
        ApiError::bad_request("corps JSON invalide")
    }
}

/// Erreur renvoyée par une route. Le corps respecte toujours
/// `{"error": {"code": ..., "message": ...}}`.
#[derive(Debug)]
pub struct ApiError {
    pub status: StatusCode,
    pub code: &'static str,
    pub message: String,
}

impl ApiError {
    pub fn new(status: StatusCode, code: &'static str, message: impl Into<String>) -> Self {
        Self { status, code, message: message.into() }
    }

    pub fn bad_request(message: impl Into<String>) -> Self {
        Self::new(StatusCode::BAD_REQUEST, "bad_request", message)
    }

    pub fn unauthorized() -> Self {
        Self::new(StatusCode::UNAUTHORIZED, "unauthorized", "jeton absent ou invalide")
    }

    pub fn forbidden(message: impl Into<String>) -> Self {
        Self::new(StatusCode::FORBIDDEN, "forbidden", message)
    }

    pub fn not_found(message: impl Into<String>) -> Self {
        Self::new(StatusCode::NOT_FOUND, "not_found", message)
    }

    pub fn method_not_allowed() -> Self {
        Self::new(StatusCode::METHOD_NOT_ALLOWED, "method_not_allowed", "méthode HTTP non autorisée")
    }

    pub fn too_large(message: impl Into<String>) -> Self {
        Self::new(StatusCode::PAYLOAD_TOO_LARGE, "too_large", message)
    }

    pub fn internal() -> Self {
        Self::new(StatusCode::INTERNAL_SERVER_ERROR, "internal", "erreur interne du compagnon")
    }

    pub fn binary_not_allowed(program: &str) -> Self {
        Self::new(
            StatusCode::BAD_REQUEST,
            "binary_not_allowed",
            format!("commande « {program} » absente de la liste autorisée"),
        )
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = json!({ "error": { "code": self.code, "message": self.message } });
        (self.status, Json(body)).into_response()
    }
}

impl From<std::io::Error> for ApiError {
    fn from(err: std::io::Error) -> Self {
        match err.kind() {
            std::io::ErrorKind::NotFound => Self::not_found("chemin introuvable"),
            std::io::ErrorKind::PermissionDenied => Self::forbidden("accès refusé par le système"),
            std::io::ErrorKind::IsADirectory => Self::bad_request("la cible est un dossier"),
            std::io::ErrorKind::NotADirectory => Self::bad_request("un dossier du chemin est un fichier"),
            std::io::ErrorKind::InvalidData => Self::bad_request("contenu illisible"),
            _ => Self::internal(),
        }
    }
}

/// Erreur de la CLI : message en français, affiché sur stderr, code de sortie 1.
#[derive(Debug)]
pub struct CliError {
    pub message: String,
}

impl CliError {
    pub fn new(message: impl Into<String>) -> Self {
        Self { message: message.into() }
    }
}

impl std::fmt::Display for CliError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for CliError {}

impl From<std::io::Error> for CliError {
    fn from(err: std::io::Error) -> Self {
        Self::new(format!("entrée/sortie : {err}"))
    }
}

impl From<std::net::AddrParseError> for CliError {
    fn from(err: std::net::AddrParseError) -> Self {
        Self::new(format!("adresse invalide : {err}"))
    }
}
