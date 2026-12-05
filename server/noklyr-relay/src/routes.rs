//! Routage HTTP du relais : `/health`, création de salle, publication de la
//! page, page de jeu et point d'entrée WebSocket.

use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;

use axum::body::{Body, Bytes};
use axum::extract::rejection::{BytesRejection, JsonRejection, QueryRejection};
use axum::extract::{ConnectInfo, DefaultBodyLimit, Path, Query, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, put};
use axum::{Json, Router};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::config::{Config, base_parts};
use crate::error::{ApiError, ApiResult};
use crate::pages;
use crate::rooms::{CreateError, Page, Publish, Relay};
use crate::ws;

/// La page de jeu ne contient que du HTML/CSS/JS et des ressources embarquées :
/// jamais de ressource externe, jamais d'iframe, jamais de referrer.
const PAGE_CSP: &str = "default-src 'none'; script-src 'unsafe-inline'; \
     style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; \
     font-src data:; connect-src 'self' ws: wss:";

pub fn router(relay: Arc<Relay>) -> Router {
    let page_limit = relay.config.max_page_bytes;
    Router::new()
        .route("/", get(landing))
        .route("/health", get(health))
        .route("/v1/rooms", post(create_room))
        .route(
            "/v1/rooms/{id}/page",
            put(publish_page).layer(DefaultBodyLimit::max(page_limit)),
        )
        .route("/v1/rooms/{id}/ws", get(ws::handler))
        .route("/r/{id}", get(serve_page))
        .fallback(not_found)
        .method_not_allowed_fallback(method_not_allowed)
        .with_state(relay)
}

async fn landing(State(relay): State<Arc<Relay>>, headers: HeaderMap) -> Response {
    if pages::accepts_html(&headers) {
        return pages::landing_page(env!("CARGO_PKG_VERSION"), relay.config.max_page_bytes);
    }
    Json(json!({
        "ok": true,
        "service": "noklyr-relay",
        "version": env!("CARGO_PKG_VERSION"),
        "maxPageBytes": relay.config.max_page_bytes,
    }))
    .into_response()
}

/// Sonde de disponibilité : expose la version du relais et la limite de page.
async fn health(State(relay): State<Arc<Relay>>) -> Json<Value> {
    Json(json!({
        "ok": true,
        "version": env!("CARGO_PKG_VERSION"),
        "maxPageBytes": relay.config.max_page_bytes,
    }))
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct CreateRoomBody {
    host_name: String,
    game_id: String,
}

async fn create_room(
    State(relay): State<Arc<Relay>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    body: Result<Json<CreateRoomBody>, JsonRejection>,
) -> ApiResult<(StatusCode, Json<Value>)> {
    let Json(body) = body.map_err(|rejection| {
        if rejection.status() == StatusCode::PAYLOAD_TOO_LARGE {
            ApiError::page_too_large()
        } else {
            ApiError::bad_request("corps JSON invalide")
        }
    })?;
    let created = relay
        .create(client_ip(&headers, peer.ip()), &body.host_name, &body.game_id)
        .map_err(|error| match error {
            CreateError::RateLimited => ApiError::rate_limited("trop de créations, réessayez dans une minute"),
            CreateError::AtCapacity => ApiError::rate_limited("trop de salles ouvertes sur ce relais"),
        })?;
    let join_url = join_url(
        &relay.config,
        &headers,
        &created.room_id,
        &created.guest_token,
    );
    Ok((
        StatusCode::CREATED,
        Json(json!({
            "roomId": created.room_id,
            "hostToken": created.host_token,
            "guestToken": created.guest_token,
            "joinUrl": join_url,
        })),
    ))
}

async fn publish_page(
    State(relay): State<Arc<Relay>>,
    Path(room_id): Path<String>,
    headers: HeaderMap,
    body: Result<Bytes, BytesRejection>,
) -> ApiResult<StatusCode> {
    let is_html = headers
        .get(header::CONTENT_TYPE)
        .and_then(|value| value.to_str().ok())
        .is_some_and(|value| {
            value
                .split(';')
                .next()
                .unwrap_or("")
                .trim()
                .eq_ignore_ascii_case("text/html")
        });
    if !is_html {
        return Err(ApiError::bad_content_type());
    }
    let token = bearer(&headers).ok_or_else(ApiError::unauthorized)?;
    let bytes = match body {
        Ok(bytes) => bytes,
        Err(rejection) if rejection.status() == StatusCode::PAYLOAD_TOO_LARGE => {
            return Err(ApiError::page_too_large());
        }
        Err(_) => return Err(ApiError::bad_request("corps de page illisible")),
    };
    let page: Arc<str> = String::from_utf8(bytes.to_vec())
        .map_err(|_| ApiError::bad_request("la page doit être de l'UTF-8"))
        .map(Arc::from)?;
    match relay.publish(&room_id, token, page) {
        Publish::Ok => Ok(StatusCode::NO_CONTENT),
        Publish::Unknown => Err(ApiError::room_not_found()),
        Publish::Forbidden => Err(ApiError::room_forbidden()),
    }
}

#[derive(Debug, Default, Deserialize)]
struct PageAuth {
    t: Option<String>,
}

async fn serve_page(
    State(relay): State<Arc<Relay>>,
    Path(room_id): Path<String>,
    headers: HeaderMap,
    query: Result<Query<PageAuth>, QueryRejection>,
) -> Response {
    let want_html = pages::accepts_html(&headers);
    let token = match query {
        Ok(Query(auth)) => auth.t.unwrap_or_default(),
        Err(_) => return room_forbidden_response(want_html),
    };
    if token.is_empty() {
        return room_forbidden_response(want_html);
    }
    match relay.page(&room_id, &token) {
        Page::Ok(page) => html_response(page),
        Page::Unknown => {
            if want_html {
                pages::status_page(
                    StatusCode::NOT_FOUND,
                    "Salle introuvable",
                    "Cette partie n'existe plus",
                    "La salle a été fermée par l'hôte ou a expiré après inactivité.",
                    "Demandez un nouveau lien d'invitation ou scannez le QR code sur le téléphone de l'hôte.",
                    None,
                )
            } else {
                ApiError::room_not_found().into_response()
            }
        }
        Page::Forbidden => room_forbidden_response(want_html),
        Page::NotReady => {
            if want_html {
                pages::status_page(
                    StatusCode::SERVICE_UNAVAILABLE,
                    "En préparation",
                    "L'hôte prépare encore la partie",
                    "La salle est bien créée, mais la page de jeu est encore en cours d'envoi.",
                    "Cette page se rechargera automatiquement dans un instant.",
                    Some(2),
                )
            } else {
                ApiError::room_not_ready().into_response()
            }
        }
    }
}

fn room_forbidden_response(want_html: bool) -> Response {
    if want_html {
        pages::status_page(
            StatusCode::FORBIDDEN,
            "Accès refusé",
            "Lien ou jeton d'invitation invalide",
            "Ce lien ne correspond pas à la salle ou son jeton d'invitation est absent.",
            "Demandez à l'hôte de vous partager le lien complet depuis Noklyr.",
            None,
        )
    } else {
        ApiError::room_forbidden().into_response()
    }
}

fn html_response(page: Arc<str>) -> Response {
    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, "text/html; charset=utf-8")
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::X_FRAME_OPTIONS, "DENY")
        .header(header::REFERRER_POLICY, "no-referrer")
        .header("content-security-policy", PAGE_CSP)
        .body(Body::from(Bytes::from(page.as_bytes().to_vec())))
        .unwrap_or_else(|_| ApiError::internal().into_response())
}

async fn not_found(headers: HeaderMap) -> Response {
    if pages::accepts_html(&headers) {
        pages::status_page(
            StatusCode::NOT_FOUND,
            "404",
            "Page introuvable",
            "Cette adresse ne correspond à aucune salle active sur ce relais Noklyr.",
            "Utilisez le lien /r/… ?t=… fourni par l'hôte pour rejoindre une partie.",
            None,
        )
    } else {
        ApiError::not_found().into_response()
    }
}

async fn method_not_allowed() -> ApiError {
    ApiError::method_not_allowed()
}

/// `Authorization: Bearer <jeton>` ; `None` si absent ou d'un autre type.
fn bearer(headers: &HeaderMap) -> Option<&str> {
    let value = headers.get(header::AUTHORIZATION)?.to_str().ok()?;
    let (scheme, rest) = value.split_once(' ')?;
    if scheme.eq_ignore_ascii_case("bearer") {
        Some(rest.trim())
    } else {
        None
    }
}

/// L'IP de l'appelant : `X-Forwarded-For` (premier saut) si un proxy la pose,
/// sinon l'adresse de la connexion TCP. Nécessaire pour 5 créations/min/IP.
fn client_ip(headers: &HeaderMap, peer: IpAddr) -> IpAddr {
    headers
        .get("x-forwarded-for")
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.split(',').next())
        .and_then(|value| value.trim().parse().ok())
        .unwrap_or(peer)
}

fn join_url(config: &Config, headers: &HeaderMap, room_id: &str, guest_token: &str) -> String {
    let (base_scheme, base_host) = base_parts(&config.public_base_url).unwrap_or(("http", "127.0.0.1"));
    let scheme = forwarded(headers, "x-forwarded-proto")
        .filter(|value| *value == "http" || *value == "https")
        .unwrap_or(base_scheme);
    let host = forwarded(headers, "x-forwarded-host")
        .filter(|value| valid_host(value))
        .unwrap_or(base_host);
    format!("{scheme}://{host}/r/{room_id}?t={guest_token}")
}

fn forwarded<'a>(headers: &'a HeaderMap, name: &str) -> Option<&'a str> {
    headers
        .get(name)?
        .to_str()
        .ok()?
        .split(',')
        .next()
        .map(str::trim)
        .filter(|value| !value.is_empty())
}

fn valid_host(host: &str) -> bool {
    host.len() <= 253
        && host.chars().all(|c| {
            c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | ':' | '[' | ']')
        })
}
