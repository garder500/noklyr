//! Configuration du relais, lue depuis l'environnement.
//!
//! Aucun fichier n'est écrit : tout l'état vit en mémoire. Les valeurs par
//! défaut sont sûres (écoute non privilégiée, limites basses) ; seules les
//! variables `RELAY_*` documentées dans `docs/relay-protocol.md` les changent.

use std::net::SocketAddr;
use std::str::FromStr;
use std::time::Duration;

pub const DEFAULT_BIND: &str = "127.0.0.1";
pub const DEFAULT_PORT: u16 = 8099;
pub const DEFAULT_PUBLIC_BASE_URL: &str = "http://127.0.0.1:8099";

/// Limites et délais du relais.
#[derive(Clone, Debug)]
pub struct Config {
    pub bind: String,
    pub port: u16,
    /// Base des `joinUrl` quand aucun proxy ne fournit `X-Forwarded-*`.
    pub public_base_url: String,
    pub max_rooms: usize,
    pub max_guests: usize,
    pub creations_per_minute: usize,
    pub max_page_bytes: usize,
    pub max_frame_bytes: usize,
    /// Délai entre la déconnexion de l'hôte et la suppression de la salle.
    pub host_grace: Duration,
    /// Durée sans aucune activité au bout de laquelle une salle expire.
    pub idle_ttl: Duration,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            bind: DEFAULT_BIND.to_string(),
            port: DEFAULT_PORT,
            public_base_url: DEFAULT_PUBLIC_BASE_URL.to_string(),
            max_rooms: 20,
            max_guests: 8,
            creations_per_minute: 5,
            max_page_bytes: 2 * 1024 * 1024,
            max_frame_bytes: 64 * 1024,
            host_grace: Duration::from_secs(30),
            idle_ttl: Duration::from_secs(2 * 60 * 60),
        }
    }
}

impl Config {
    /// Lit `RELAY_*`. Une valeur invalide arrête le démarrage avec un message
    /// explicite plutôt que d'être ignorée silencieusement.
    pub fn from_env() -> Result<Self, String> {
        let mut config = Config::default();
        if let Some(value) = env_str("RELAY_BIND") {
            // `RELAY_BIND` accepte « hôte » ou « hôte:port » (ex.
            // 127.0.0.1:8099) ; `RELAY_PORT`, s'il est présent, gagne.
            let (host, embedded) = split_bind(&value)?;
            config.bind = host;
            if let Some(port) = embedded {
                config.port = port;
            }
        }
        if let Some(raw) = env_str("RELAY_PORT") {
            config.port = parse_num("RELAY_PORT", &raw)?;
        }
        if let Some(value) = env_str("RELAY_PUBLIC_BASE_URL") {
            config.public_base_url = value;
        }
        if let Some(raw) = env_str("RELAY_MAX_ROOMS") {
            config.max_rooms = parse_num("RELAY_MAX_ROOMS", &raw)?;
        }
        if let Some(raw) = env_str("RELAY_MAX_GUESTS") {
            config.max_guests = parse_num("RELAY_MAX_GUESTS", &raw)?;
        }
        if let Some(raw) = env_str("RELAY_CREATIONS_PER_MINUTE") {
            config.creations_per_minute = parse_num("RELAY_CREATIONS_PER_MINUTE", &raw)?;
        }
        if let Some(raw) = env_str("RELAY_MAX_PAGE_BYTES") {
            config.max_page_bytes = parse_num("RELAY_MAX_PAGE_BYTES", &raw)?;
        }
        if let Some(raw) = env_str("RELAY_MAX_FRAME_BYTES") {
            config.max_frame_bytes = parse_num("RELAY_MAX_FRAME_BYTES", &raw)?;
        }
        if let Some(raw) = env_str("RELAY_HOST_GRACE_SECS") {
            config.host_grace = Duration::from_secs(parse_num("RELAY_HOST_GRACE_SECS", &raw)?);
        }
        if let Some(raw) = env_str("RELAY_IDLE_TTL_SECS") {
            config.idle_ttl = Duration::from_secs(parse_num("RELAY_IDLE_TTL_SECS", &raw)?);
        }
        config.public_base_url = config.public_base_url.trim_end_matches('/').to_string();
        config.validate()?;
        Ok(config)
    }

    pub fn validate(&self) -> Result<(), String> {
        if self.bind.trim().is_empty() {
            return Err("RELAY_BIND ne peut pas être vide".to_string());
        }
        if self.port == 0 {
            return Err("RELAY_PORT doit être compris entre 1 et 65535".to_string());
        }
        if base_parts(&self.public_base_url).is_none() {
            return Err(format!(
                "RELAY_PUBLIC_BASE_URL invalide : « {} » (attendu http(s)://hôte[:port])",
                self.public_base_url
            ));
        }
        if self.max_rooms == 0 || self.max_guests == 0 || self.creations_per_minute == 0 {
            return Err("les limites de salles, d'invités et de créations doivent être > 0".to_string());
        }
        if self.max_page_bytes < 1024 || self.max_frame_bytes < 1024 {
            return Err("RELAY_MAX_PAGE_BYTES et RELAY_MAX_FRAME_BYTES doivent valoir au moins 1024".to_string());
        }
        if self.host_grace.is_zero() || self.idle_ttl.is_zero() {
            return Err("RELAY_HOST_GRACE_SECS et RELAY_IDLE_TTL_SECS doivent être > 0".to_string());
        }
        Ok(())
    }

    pub fn address(&self) -> String {
        match self.bind.parse::<std::net::IpAddr>() {
            Ok(ip) => SocketAddr::new(ip, self.port).to_string(),
            Err(_) => format!("{}:{}", self.bind, self.port),
        }
    }
}

/// Sépare « hôte » de « hôte:port ». Les IPv6 nues (`::1`) restent des hôtes ;
/// une IPv6 avec port doit être entre crochets (`[::1]:8099`).
fn split_bind(raw: &str) -> Result<(String, Option<u16>), String> {
    if let Some(rest) = raw.strip_prefix('[')
        && let Some((host, tail)) = rest.split_once(']')
    {
        let port = match tail.strip_prefix(':') {
            Some(port) => Some(parse_num("RELAY_BIND", port)?),
            None => None,
        };
        return Ok((format!("[{host}]"), port));
    }
    if raw.matches(':').count() == 1
        && let Some((host, port)) = raw.rsplit_once(':')
        && !host.is_empty()
    {
        return Ok((host.to_string(), Some(parse_num("RELAY_BIND", port)?)));
    }
    Ok((raw.to_string(), None))
}

/// Découpe une base publique en `(schéma, autorité)` ; `None` si elle n'est
/// pas `http(s)://` avec un hôte non vide.
pub fn base_parts(base: &str) -> Option<(&str, &str)> {
    let (scheme, rest) = base.split_once("://")?;
    if scheme != "http" && scheme != "https" {
        return None;
    }
    let authority = rest.split('/').next().unwrap_or("");
    if authority.is_empty() || authority.contains(char::is_whitespace) {
        return None;
    }
    Some((scheme, authority))
}

fn env_str(name: &str) -> Option<String> {
    std::env::var(name)
        .ok()
        .map(|value| value.trim().to_string())
        .filter(|value| !value.is_empty())
}

fn parse_num<T: FromStr>(name: &str, raw: &str) -> Result<T, String> {
    raw.parse()
        .map_err(|_| format!("{name} invalide : « {raw} »"))
}
