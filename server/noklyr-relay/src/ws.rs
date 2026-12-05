//! WebSocket : même protocole que les transports LAN (`hello`, `welcome`,
//! `players`, `msg`, `bye`). L'hôte se connecte avec `?ht=`, les invités avec
//! `?t=` — un navigateur ne peut pas envoyer d'en-tête personnalisé.

use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

use axum::extract::rejection::QueryRejection;
use axum::extract::ws::{CloseFrame, Message, WebSocket, WebSocketUpgrade};
use axum::extract::{Path, Query, State};
use axum::response::{IntoResponse, Response};
use serde::Deserialize;
use serde_json::Value;
use tokio::sync::mpsc;

use crate::rooms::{AttachGuest, AttachHost, Frame, Relay};

/// Un client doit dire `hello` dans les 8 s, comme sur le LAN.
const HANDSHAKE: Duration = Duration::from_secs(8);
const CLOSE_REFUSED: u16 = 1008;
const CLOSE_TOO_LARGE: u16 = 1009;

static CONNECTIONS: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Default, Deserialize)]
pub struct WsAuth {
    t: Option<String>,
    ht: Option<String>,
}

enum Role {
    Host(String),
    Guest(String),
}

enum Session {
    Host { conn: u64 },
    Guest { id: String, conn: u64 },
}

pub async fn handler(
    State(relay): State<Arc<Relay>>,
    Path(room_id): Path<String>,
    query: Result<Query<WsAuth>, QueryRejection>,
    ws: WebSocketUpgrade,
) -> Response {
    // Un jeton absent ou une query illisible n'est pas une erreur HTTP : on
    // monte le WebSocket puis on ferme en 1008, comme le protocole l'exige.
    let auth = query.map(|Query(auth)| auth).unwrap_or_default();
    let role = match auth.ht.filter(|value| !value.is_empty()) {
        Some(token) => Role::Host(token),
        None => Role::Guest(auth.t.unwrap_or_default()),
    };
    ws.max_message_size(relay.config.max_frame_bytes.saturating_mul(4))
        .on_upgrade(move |socket| handle(relay, room_id, role, socket))
        .into_response()
}

async fn handle(relay: Arc<Relay>, room_id: String, role: Role, mut socket: WebSocket) {
    let conn = CONNECTIONS.fetch_add(1, Ordering::Relaxed);
    match role {
        Role::Host(token) => {
            let (outbox, inbox) = mpsc::unbounded_channel();
            match relay.attach_host(&room_id, &token, conn, outbox) {
                AttachHost::Ok => {
                    run(relay, room_id, Session::Host { conn }, socket, inbox).await;
                }
                _ => refuse(socket, "peer_refused").await,
            }
        }
        Role::Guest(token) => {
            if !relay.check_guest(&room_id, &token) {
                return refuse(socket, "peer_refused").await;
            }
            let Some(hello) = wait_hello(&mut socket).await else {
                return refuse(socket, "peer_refused").await;
            };
            let name = hello.get("name").and_then(Value::as_str).unwrap_or("");
            let (outbox, inbox) = mpsc::unbounded_channel();
            match relay.attach_guest(&room_id, &token, name, conn, outbox) {
                AttachGuest::Ok { id } => {
                    run(relay, room_id, Session::Guest { id, conn }, socket, inbox).await;
                }
                AttachGuest::Full => refuse(socket, "room_full").await,
                _ => refuse(socket, "peer_refused").await,
            }
        }
    }
}

/// Lit les trames jusqu'au `hello`, en ignorant tout le reste. `None` si le
/// délai expire, si le client ferme ou si la trame est illisible.
async fn wait_hello(socket: &mut WebSocket) -> Option<Value> {
    let deadline = tokio::time::Instant::now() + HANDSHAKE;
    loop {
        let received = tokio::time::timeout_at(deadline, socket.recv()).await.ok()?;
        let message = received?.ok()?;
        match message {
            Message::Text(text) => {
                let frame: Value = serde_json::from_str(&text).ok()?;
                if frame.get("t").and_then(Value::as_str) == Some("hello") {
                    return Some(frame);
                }
            }
            Message::Close(_) => return None,
            _ => {}
        }
    }
}

async fn run(
    relay: Arc<Relay>,
    room_id: String,
    session: Session,
    mut socket: WebSocket,
    mut inbox: mpsc::UnboundedReceiver<Frame>,
) {
    loop {
        tokio::select! {
            incoming = socket.recv() => {
                let message = match incoming {
                    Some(Ok(message)) => message,
                    // Dépassement intercepté par tungstenite : il coupe sans code,
                    // donc on répond explicitement 1009 (protocole, côté client).
                    Some(Err(_)) => {
                        let _ = socket.send(Message::Close(Some(CloseFrame {
                            code: CLOSE_TOO_LARGE,
                            reason: "message_too_large".into(),
                        }))).await;
                        break;
                    }
                    None => break,
                };
                match message {
                    Message::Text(text) => {
                        if text.len() > relay.config.max_frame_bytes {
                            let _ = socket.send(Message::Close(Some(CloseFrame {
                                code: CLOSE_TOO_LARGE,
                                reason: "message_too_large".into(),
                            }))).await;
                            break;
                        }
                        let Ok(frame) = serde_json::from_str::<Value>(&text) else {
                            eprintln!("noklyr-relay: trame JSON ignorée (salle {room_id})");
                            continue;
                        };
                        if !dispatch(&relay, &room_id, &session, &frame) {
                            break;
                        }
                    }
                    Message::Close(_) => break,
                    _ => {}
                }
            }
            outbound = inbox.recv() => {
                let Some(frame) = outbound else { break };
                match frame {
                    Frame::Json(value) => {
                        if socket.send(Message::Text(value.to_string().into())).await.is_err() {
                            break;
                        }
                    }
                    Frame::Close(code, reason) => {
                        let frame = CloseFrame { code, reason: reason.into() };
                        let _ = socket.send(Message::Close(Some(frame))).await;
                        break;
                    }
                }
            }
        }
    }
    match session {
        Session::Host { conn } => relay.disconnect_host(&room_id, conn),
        Session::Guest { id, conn } => relay.disconnect_guest(&room_id, &id, conn),
    }
    let _ = socket.send(Message::Close(None)).await;
}

/// Traite une trame applicative ; `false` ferme la connexion (`bye`).
fn dispatch(relay: &Relay, room_id: &str, session: &Session, frame: &Value) -> bool {
    let kind = frame.get("t").and_then(Value::as_str).unwrap_or_default();
    if kind == "bye" {
        return false;
    }
    if kind == "rename" {
        if let Session::Guest { id, conn } = session {
            let name = frame.get("name").and_then(Value::as_str).unwrap_or_default();
            relay.rename_guest(room_id, id, *conn, name);
        }
        return true;
    }
    if kind != "msg" {
        return true;
    }
    let Some(payload) = frame.get("payload").filter(|value| value.is_object()) else {
        return true;
    };
    let to = frame.get("to").and_then(Value::as_str);
    match session {
        Session::Host { conn } => {
            relay.from_host(room_id, *conn, to, payload);
        }
        Session::Guest { id, conn } => {
            relay.from_guest(room_id, id, *conn, to, payload);
        }
    }
    true
}

async fn refuse(mut socket: WebSocket, reason: &'static str) {
    let frame = CloseFrame { code: CLOSE_REFUSED, reason: reason.into() };
    let _ = socket.send(Message::Close(Some(frame))).await;
}
