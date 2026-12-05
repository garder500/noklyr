//! `noklyr-companion pair` : URL d'appairage + QR code.

use qrcode::render::unicode::Dense1x2;
use qrcode::QrCode;
use serde_json::{json, Value};

use crate::config::Config;
use crate::error::CliError;

/// Nom de la machine, sans dépendance externe.
pub fn hostname() -> String {
    if let Ok(raw) = std::fs::read_to_string("/etc/hostname") {
        let name = raw.trim();
        if !name.is_empty() {
            return name.to_string();
        }
    }
    if let Ok(name) = std::env::var("HOSTNAME") {
        let name = name.trim().to_string();
        if !name.is_empty() {
            return name;
        }
    }
    if let Ok(name) = std::env::var("COMPUTERNAME") {
        if !name.trim().is_empty() {
            return name;
        }
    }
    "localhost".to_string()
}

/// Adresse LAN vue par le téléphone (aucun paquet n'est envoyé).
pub fn local_ip() -> Option<String> {
    let socket = std::net::UdpSocket::bind(("0.0.0.0", 0)).ok()?;
    socket.connect(("8.8.8.8", 80)).ok()?;
    Some(socket.local_addr().ok()?.ip().to_string())
}

/// Hôte à publier : `--host`, sinon l'IP de `bind` si elle est précise,
/// sinon l'adresse LAN détectée.
pub fn choose_host(config: &Config, override_host: Option<String>) -> String {
    if let Some(host) = override_host.filter(|h| !h.trim().is_empty()) {
        return host.trim().to_string();
    }
    let bind = config.bind.trim();
    if !bind.is_empty() && bind != "0.0.0.0" && bind != "::" && bind != "[::]" {
        return bind.to_string();
    }
    local_ip().unwrap_or_else(|| "127.0.0.1".to_string())
}

pub fn pairing_url(host: &str, port: u16, token: &str, hostname: &str) -> String {
    format!(
        "noklyr://pair?h={}&p={port}&t={token}&n={}&os={}",
        encode_component(host),
        encode_component(hostname),
        std::env::consts::OS
    )
}

/// Échappement minimal pour les valeurs variables de l'URL.
fn encode_component(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for byte in value.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' | b':' => {
                out.push(byte as char)
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
}

pub fn payload(config: &Config, token: &str, host: &str, hostname: &str) -> Value {
    json!({
        "url": pairing_url(host, config.port, token, hostname),
        "host": host,
        "port": config.port,
        "token": token,
        "hostname": hostname,
        "os": std::env::consts::OS,
    })
}

pub fn run(
    config: &Config,
    token: &str,
    as_json: bool,
    override_host: Option<String>,
) -> Result<(), CliError> {
    let host = choose_host(config, override_host);
    let hostname = hostname();
    let url = pairing_url(&host, config.port, token, &hostname);

    if as_json {
        println!("{}", payload(config, token, &host, &hostname));
        return Ok(());
    }

    println!("Appairage Noklyr — scannez ce code avec l'application :\n");
    let code = QrCode::new(url.as_bytes())
        .map_err(|e| CliError::new(format!("QR code impossible : {e}")))?;
    let art = code.render::<Dense1x2>().quiet_zone(true).build();
    println!("{art}");
    println!("{url}");
    println!("\nJeton local : {token}");
    println!("Si le téléphone n'est pas sur le même réseau, utilisez --host <ip-ou-nom>.");
    Ok(())
}
