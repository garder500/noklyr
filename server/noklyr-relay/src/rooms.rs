//! État en mémoire du relais : salles, jetons, présence et diffusion.
//!
//! Aucune donnée n'est écrite sur disque. Les jetons ne vivent que dans cette
//! structure ; une salle disparaît 30 s après le départ de l'hôte ou après
//! deux heures d'inactivité, et un redémarrage efface tout.

use std::collections::{BTreeMap, HashMap, VecDeque};
use std::net::IpAddr;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};

use rand::Rng;
use serde_json::{json, Value};
use subtle::ConstantTimeEq;
use tokio::sync::mpsc;

use crate::config::Config;

/// Identifiant réservé de l'hôte, identique aux transports LAN locaux.
pub const HOST_ID: &str = "host";
/// Alphabet des salles : ni `I`, ni `O`, ni `0`, ni `1` (lus à voix haute).
const ROOM_ALPHABET: &[u8; 32] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const NAME_MAX: usize = 40;
const RATE_WINDOW: Duration = Duration::from_secs(60);

/// File sortante d'une connexion WebSocket ; la connexion est possédée par sa
/// propre tâche, qui vide cette file.
pub type Outbox = mpsc::UnboundedSender<Frame>;

#[derive(Clone, Debug)]
pub enum Frame {
    Json(Value),
    Close(u16, String),
}

pub struct Guest {
    pub id: String,
    pub name: String,
    pub conn: u64,
    pub outbox: Outbox,
}

pub struct Room {
    pub id: String,
    pub host_token: String,
    pub guest_token: String,
    pub host_name: String,
    pub game_id: String,
    pub page: Option<Arc<str>>,
    pub host: Option<(u64, Outbox)>,
    pub guests: BTreeMap<String, Guest>,
    pub next_guest: u32,
    pub created: Instant,
    pub last_activity: Instant,
    pub host_gone_at: Option<Instant>,
}

struct Inner {
    rooms: HashMap<String, Room>,
    creations: HashMap<IpAddr, VecDeque<Instant>>,
}

pub struct Relay {
    pub config: Config,
    inner: Mutex<Inner>,
}

pub struct Created {
    pub room_id: String,
    pub host_token: String,
    pub guest_token: String,
}

#[derive(Debug, PartialEq, Eq)]
pub enum CreateError {
    RateLimited,
    AtCapacity,
}

pub enum Publish {
    Ok,
    Unknown,
    Forbidden,
}

pub enum Page {
    Ok(Arc<str>),
    Unknown,
    Forbidden,
    NotReady,
}

pub enum AttachHost {
    Ok,
    Unknown,
    Forbidden,
    Busy,
}

pub enum AttachGuest {
    Ok { id: String },
    Unknown,
    Forbidden,
    Full,
}

impl Relay {
    pub fn new(config: Config) -> Arc<Self> {
        Arc::new(Self {
            config,
            inner: Mutex::new(Inner { rooms: HashMap::new(), creations: HashMap::new() }),
        })
    }

    /// Démarre le balayage périodique des salles expirées.
    pub fn spawn_reaper(self: &Arc<Self>) -> tokio::task::JoinHandle<()> {
        let relay = Arc::clone(self);
        tokio::spawn(async move {
            let mut tick = tokio::time::interval(Duration::from_secs(2));
            tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
            loop {
                tick.tick().await;
                relay.sweep();
            }
        })
    }

    fn lock(&self) -> MutexGuard<'_, Inner> {
        self.inner.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// Crée une salle si l'IP n'a pas dépassé 5 créations dans la minute et si
    /// le relais n'héberge pas déjà 20 salles.
    pub fn create(
        &self,
        ip: IpAddr,
        host_name: &str,
        game_id: &str,
    ) -> Result<Created, CreateError> {
        let now = Instant::now();
        let cutoff = now.checked_sub(RATE_WINDOW).unwrap_or(now);
        let mut inner = self.lock();

        let recent = {
            let hits = inner.creations.entry(ip).or_default();
            while hits.front().is_some_and(|seen| *seen < cutoff) {
                hits.pop_front();
            }
            hits.len()
        };
        if recent >= self.config.creations_per_minute {
            return Err(CreateError::RateLimited);
        }
        if inner.rooms.len() >= self.config.max_rooms {
            return Err(CreateError::AtCapacity);
        }

        let room_id = loop {
            let candidate = random_room_id();
            if !inner.rooms.contains_key(&candidate) {
                break candidate;
            }
        };
        let created = Created {
            room_id: room_id.clone(),
            host_token: hex_token(16),
            guest_token: hex_token(8),
        };
        let room = Room {
            id: room_id.clone(),
            host_token: created.host_token.clone(),
            guest_token: created.guest_token.clone(),
            host_name: clean_name(host_name),
            game_id: game_id.trim().chars().take(64).collect(),
            page: None,
            host: None,
            guests: BTreeMap::new(),
            next_guest: 1,
            created: now,
            last_activity: now,
            host_gone_at: None,
        };
        inner.rooms.insert(room_id, room);
        inner.creations.entry(ip).or_default().push_back(now);
        Ok(created)
    }

    pub fn publish(&self, room_id: &str, token: &str, page: Arc<str>) -> Publish {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return Publish::Unknown;
        };
        if !token_eq(token, &room.host_token) {
            return Publish::Forbidden;
        }
        room.page = Some(page);
        room.last_activity = Instant::now();
        Publish::Ok
    }

    pub fn page(&self, room_id: &str, token: &str) -> Page {
        let inner = self.lock();
        let Some(room) = inner.rooms.get(room_id) else {
            return Page::Unknown;
        };
        if !token_eq(token, &room.guest_token) {
            return Page::Forbidden;
        }
        match &room.page {
            Some(page) => Page::Ok(Arc::clone(page)),
            None => Page::NotReady,
        }
    }

    pub fn check_guest(&self, room_id: &str, token: &str) -> bool {
        let inner = self.lock();
        inner
            .rooms
            .get(room_id)
            .is_some_and(|room| token_eq(token, &room.guest_token))
    }

    /// Attache la connexion de l'hôte (un seul hôte à la fois par salle).
    pub fn attach_host(&self, room_id: &str, token: &str, conn: u64, outbox: Outbox) -> AttachHost {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return AttachHost::Unknown;
        };
        if !token_eq(token, &room.host_token) {
            return AttachHost::Forbidden;
        }
        if room.host.is_some() {
            return AttachHost::Busy;
        }
        let _ = outbox.send(Frame::Json(json!({
            "t": "welcome",
            "id": HOST_ID,
            "name": room.host_name.clone(),
        })));
        room.host = Some((conn, outbox));
        room.host_gone_at = None;
        room.last_activity = Instant::now();
        broadcast_players(room);
        AttachHost::Ok
    }

    /// Attache un invité après son `hello`, avec un identifiant `gN` croissant.
    pub fn attach_guest(
        &self,
        room_id: &str,
        token: &str,
        name: &str,
        conn: u64,
        outbox: Outbox,
    ) -> AttachGuest {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return AttachGuest::Unknown;
        };
        if !token_eq(token, &room.guest_token) {
            return AttachGuest::Forbidden;
        }
        if room.guests.len() >= self.config.max_guests {
            return AttachGuest::Full;
        }
        let id = format!("g{}", room.next_guest);
        room.next_guest += 1;
        let resolved_name = unique_guest_name(room, name, None);
        let _ = outbox.send(Frame::Json(json!({
            "t": "welcome",
            "id": id,
            "name": resolved_name,
        })));
        room.guests.insert(
            id.clone(),
            Guest { id: id.clone(), name: resolved_name, conn, outbox },
        );
        room.last_activity = Instant::now();
        broadcast_players(room);
        AttachGuest::Ok { id }
    }

    /// Renomme un invité connecté en garantissant l'unicité de son pseudo dans
    /// la salle, puis diffuse la liste mise à jour à tous les pairs.
    pub fn rename_guest(&self, room_id: &str, guest_id: &str, conn: u64, name: &str) -> bool {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return false;
        };
        let valid_conn = room.guests.get(guest_id).map(|g| g.conn) == Some(conn);
        if !valid_conn {
            return false;
        }
        let resolved = unique_guest_name(room, name, Some(guest_id));
        if let Some(guest) = room.guests.get_mut(guest_id) {
            guest.name = resolved.clone();
            let _ = guest.outbox.send(Frame::Json(json!({
                "t": "renamed",
                "id": guest_id,
                "name": resolved,
            })));
        }
        room.last_activity = Instant::now();
        broadcast_players(room);
        true
    }

    /// Relaie une trame `msg` d'invité ; `from` est toujours réécrit avec
    /// l'identifiant réel de la connexion. Renvoie `false` si la connexion
    /// n'est plus celle enregistrée.
    pub fn from_guest(
        &self,
        room_id: &str,
        guest_id: &str,
        conn: u64,
        to: Option<&str>,
        payload: &Value,
    ) -> bool {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return false;
        };
        let Some(guest) = room.guests.get(guest_id) else {
            return false;
        };
        if guest.conn != conn {
            return false;
        }
        room.last_activity = Instant::now();
        deliver(room, guest_id, to, payload);
        true
    }

    pub fn from_host(&self, room_id: &str, conn: u64, to: Option<&str>, payload: &Value) -> bool {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return false;
        };
        if room.host.as_ref().map(|(id, _)| *id) != Some(conn) {
            return false;
        }
        room.last_activity = Instant::now();
        deliver(room, HOST_ID, to, payload);
        true
    }

    /// Déconnexion de l'hôte : `bye host_left` à tous les invités, puis la
    /// salle reste 30 s (le temps d'un éventuel retour) avant suppression.
    pub fn disconnect_host(&self, room_id: &str, conn: u64) {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return;
        };
        if room.host.as_ref().map(|(id, _)| *id) != Some(conn) {
            return;
        }
        room.host = None;
        room.host_gone_at = Some(Instant::now());
        let bye = Frame::Json(json!({ "t": "bye", "reason": "host_left" }));
        for guest in room.guests.values() {
            let _ = guest.outbox.send(bye.clone());
            let _ = guest.outbox.send(Frame::Close(1000, "host_left".to_string()));
        }
        room.guests.clear();
    }

    pub fn disconnect_guest(&self, room_id: &str, guest_id: &str, conn: u64) {
        let mut inner = self.lock();
        let Some(room) = inner.rooms.get_mut(room_id) else {
            return;
        };
        let matches = room.guests.get(guest_id).is_some_and(|guest| guest.conn == conn);
        if !matches {
            return;
        }
        room.guests.remove(guest_id);
        room.last_activity = Instant::now();
        broadcast_players(room);
    }

    /// Supprime les salles expirées et purge l'historique de création.
    pub fn sweep(&self) -> usize {
        let now = Instant::now();
        let cutoff = now.checked_sub(RATE_WINDOW).unwrap_or(now);
        let mut inner = self.lock();
        let grace = self.config.host_grace;
        let idle_ttl = self.config.idle_ttl;
        let mut removed = 0;
        inner.rooms.retain(|_, room| {
            let host_gone = room
                .host
                .is_none()
                .then_some(room.host_gone_at)
                .flatten()
                .is_some_and(|left| now.saturating_duration_since(left) >= grace);
            let idle = now.saturating_duration_since(room.last_activity) >= idle_ttl;
            if host_gone || idle {
                let reason = if idle { "room_expired" } else { "host_left" };
                close_all(room, reason);
                removed += 1;
                false
            } else {
                true
            }
        });
        inner.creations.retain(|_, hits| {
            while hits.front().is_some_and(|seen| *seen < cutoff) {
                hits.pop_front();
            }
            !hits.is_empty()
        });
        removed
    }
}

fn deliver(room: &Room, from: &str, to: Option<&str>, payload: &Value) {
    let frame = || Frame::Json(json!({ "t": "msg", "from": from, "payload": payload }));
    match to {
        Some(target) if target == from => {}
        Some(HOST_ID) => {
            if let Some((_, outbox)) = &room.host {
                let _ = outbox.send(frame());
            }
        }
        Some(target) => {
            if let Some(guest) = room.guests.get(target) {
                let _ = guest.outbox.send(frame());
            }
        }
        None => {
            if from != HOST_ID
                && let Some((_, outbox)) = &room.host
            {
                let _ = outbox.send(frame());
            }
            for (id, guest) in &room.guests {
                if id != from {
                    let _ = guest.outbox.send(frame());
                }
            }
        }
    }
}

fn broadcast_players(room: &Room) {
    // L'hôte joue aussi : il figure en tête de liste, marqué `host: true`,
    // comme sur les transports LAN.
    let mut roster = Vec::with_capacity(1 + room.guests.len());
    roster.push(json!({ "id": HOST_ID, "name": room.host_name, "host": true }));
    roster.extend(
        room.guests
            .values()
            .map(|guest| json!({ "id": guest.id, "name": guest.name })),
    );
    let frame = Frame::Json(json!({ "t": "players", "players": roster }));
    if let Some((_, outbox)) = &room.host {
        let _ = outbox.send(frame.clone());
    }
    for guest in room.guests.values() {
        let _ = guest.outbox.send(frame.clone());
    }
}

fn close_all(room: &Room, reason: &str) {
    let bye = Frame::Json(json!({ "t": "bye", "reason": reason }));
    if let Some((_, outbox)) = &room.host {
        let _ = outbox.send(bye.clone());
        let _ = outbox.send(Frame::Close(1000, reason.to_string()));
    }
    for guest in room.guests.values() {
        let _ = guest.outbox.send(bye.clone());
        let _ = guest.outbox.send(Frame::Close(1000, reason.to_string()));
    }
}

fn clean_name(raw: &str) -> String {
    let name: String = raw.trim().chars().take(NAME_MAX).collect();
    if name.is_empty() {
        "joueur".to_string()
    } else {
        name
    }
}

fn unique_guest_name(room: &Room, raw: &str, ignore_id: Option<&str>) -> String {
    let base = clean_name(raw);
    let is_taken = |candidate: &str| -> bool {
        let needle = candidate.to_lowercase();
        if room.host_name.to_lowercase() == needle {
            return true;
        }
        room.guests.values().any(|g| {
            ignore_id != Some(g.id.as_str()) && g.name.to_lowercase() == needle
        })
    };
    if !is_taken(&base) {
        return base;
    }
    for index in 2usize..=999 {
        let suffix = format!(" {index}");
        let max_stem = NAME_MAX.saturating_sub(suffix.chars().count());
        let stem: String = base.chars().take(max_stem).collect();
        let candidate = format!("{}{}", stem.trim_end(), suffix);
        if !is_taken(&candidate) {
            return candidate;
        }
    }
    base
}

fn token_eq(presented: &str, expected: &str) -> bool {
    presented.as_bytes().ct_eq(expected.as_bytes()).into()
}

fn random_room_id() -> String {
    let mut rng = rand::thread_rng();
    (0..6)
        .map(|_| ROOM_ALPHABET[rng.gen_range(0..ROOM_ALPHABET.len())] as char)
        .collect()
}

fn hex_token(bytes: usize) -> String {
    let mut rng = rand::thread_rng();
    let mut token = String::with_capacity(bytes * 2);
    for _ in 0..bytes {
        let byte: u8 = rng.gen_range(0..=255);
        token.push_str(&format!("{byte:02x}"));
    }
    token
}
