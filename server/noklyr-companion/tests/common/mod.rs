//! Outils partagés par les tests d'intégration : serveur réel sur un port
//! éphémère + client HTTP minimal (aucune dépendance supplémentaire).

#![allow(dead_code)]

use std::path::{Path, PathBuf};
use std::sync::Arc;

use noklyr_companion::config::{Config, ProjectConfig};
use noklyr_companion::http;
use noklyr_companion::state::AppState;
use serde_json::Value;

pub const TOKEN: &str = "0123456789abcdef0123456789abcdef";

pub struct TestServer {
    pub port: u16,
    pub token: String,
    handle: tokio::task::JoinHandle<()>,
}

impl TestServer {
    pub async fn start(config: Config) -> TestServer {
        TestServer::start_with_token(config, TOKEN).await
    }

    pub async fn start_with_token(config: Config, token: &str) -> TestServer {
        let state = Arc::new(AppState::build(&config, token.to_string(), "test-pc".into()));
        let app = http::router(state);
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let handle = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });
        TestServer { port, token: token.to_string(), handle }
    }

    pub async fn get(&self, path: &str) -> Response {
        request(self.port, "GET", path, Some(&self.token), None).await
    }

    pub async fn get_anon(&self, path: &str) -> Response {
        request(self.port, "GET", path, None, None).await
    }

    pub async fn put(&self, path: &str, body: &str) -> Response {
        request(self.port, "PUT", path, Some(&self.token), Some(body)).await
    }

    pub async fn post(&self, path: &str, body: &str) -> Response {
        request(self.port, "POST", path, Some(&self.token), Some(body)).await
    }
}

impl Drop for TestServer {
    fn drop(&mut self) {
        self.handle.abort();
    }
}

#[derive(Debug)]
pub struct Response {
    pub status: u16,
    pub content_type: String,
    pub body: String,
}

impl Response {
    pub fn json(&self) -> Value {
        serde_json::from_str(&self.body).unwrap_or(Value::Null)
    }

    /// Code d'erreur du protocole (`{"error": {"code": ...}}`).
    pub fn error_code(&self) -> String {
        self.json()
            .get("error")
            .and_then(|e| e.get("code"))
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string()
    }

    pub fn error_message(&self) -> String {
        self.json()
            .get("error")
            .and_then(|e| e.get("message"))
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string()
    }
}

pub async fn request(
    port: u16,
    method: &str,
    path: &str,
    token: Option<&str>,
    body: Option<&str>,
) -> Response {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    let mut stream = tokio::net::TcpStream::connect(("127.0.0.1", port)).await.unwrap();
    let payload = body.unwrap_or("").as_bytes();
    let mut head = format!("{method} {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n");
    if let Some(token) = token {
        head.push_str(&format!("Authorization: Bearer {token}\r\n"));
    }
    if body.is_some() {
        head.push_str("Content-Type: application/json\r\n");
    }
    head.push_str(&format!("Content-Length: {}\r\n\r\n", payload.len()));

    let mut raw = head.into_bytes();
    raw.extend_from_slice(payload);
    stream.write_all(&raw).await.unwrap();

    let mut response = Vec::new();
    stream.read_to_end(&mut response).await.unwrap();
    parse(&response)
}

fn parse(raw: &[u8]) -> Response {
    let separator = raw
        .windows(4)
        .position(|window| window == b"\r\n\r\n")
        .unwrap_or(raw.len());
    let head = String::from_utf8_lossy(&raw[..separator]).into_owned();
    let mut body = raw.get(separator + 4..).unwrap_or(&[]).to_vec();

    let mut lines = head.split("\r\n");
    let status = lines
        .next()
        .and_then(|line| line.split_whitespace().nth(1))
        .and_then(|code| code.parse().ok())
        .unwrap_or(0);

    let mut content_type = String::new();
    let mut chunked = false;
    for line in lines {
        let Some((name, value)) = line.split_once(':') else { continue };
        let name = name.trim().to_ascii_lowercase();
        let value = value.trim();
        if name == "content-type" {
            content_type = value.to_string();
        }
        if name == "transfer-encoding" && value.to_ascii_lowercase().contains("chunked") {
            chunked = true;
        }
    }
    if chunked {
        body = decode_chunked(&body);
    }

    Response { status, content_type, body: String::from_utf8_lossy(&body).into_owned() }
}

fn decode_chunked(raw: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut rest = raw;
    loop {
        let Some(end) = rest.windows(2).position(|w| w == b"\r\n") else { break };
        let size_text = String::from_utf8_lossy(&rest[..end]).into_owned();
        let size_hex = size_text.split(';').next().unwrap_or("").trim().to_string();
        let Ok(size) = usize::from_str_radix(&size_hex, 16) else { break };
        if size == 0 {
            break;
        }
        let start = end + 2;
        let stop = (start + size).min(rest.len());
        out.extend_from_slice(&rest[start..stop]);
        rest = rest.get(stop + 2..).unwrap_or(&[]);
    }
    out
}

/// Échappe une valeur pour l'insérer dans une query string.
pub fn enc(value: &str) -> String {
    let mut out = String::new();
    for byte in value.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' | b'/' => {
                out.push(byte as char)
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
}

pub fn write(path: &Path, contents: &[u8]) {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).unwrap();
    }
    std::fs::write(path, contents).unwrap();
}

/// Cherche un binaire dans le PATH puis dans le profil système NixOS.
pub fn find_bin(name: &str) -> Option<PathBuf> {
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            let candidate = dir.join(name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }
    let fallback = PathBuf::from("/run/current-system/sw/bin").join(name);
    fallback.is_file().then_some(fallback)
}

/// Arborescence de test : un projet public (lecture seule + exec) et un
/// projet de travail (écriture, sans exec).
pub struct Env {
    pub base: tempfile::TempDir,
    pub root: PathBuf,
    pub work: PathBuf,
    pub config: Config,
}

impl Env {
    pub fn new() -> Env {
        let base = tempfile::tempdir().unwrap();
        let root = base.path().join("projet");
        let work = base.path().join("travail");
        let outside = base.path().join("hors-projet");

        write(&root.join("README.md"), b"bonjour\n");
        write(&root.join("zzz.txt"), b"dernier\n");
        write(&root.join("src/main.rs"), b"fn main() {}\n");
        write(&root.join("apps/README.md"), b"applications\n");
        write(&root.join(".git/config"), b"[core]\n");
        write(&root.join("node_modules/pkg/index.js"), b"module.exports = 1;\n");
        write(&root.join("target/debug/binaire"), b"ELF\n");
        write(&root.join("binaire.dat"), &[0u8, 1, 2, 255, 254]);
        write(&root.join("accents.txt"), "ééééé".as_bytes());
        write(&root.join("gros.txt"), &vec![b'a'; 200 * 1024]);
        std::fs::create_dir_all(&work).unwrap();
        write(&work.join("existant.md"), b"avant\n");
        std::fs::create_dir_all(&work.join("dossier")).unwrap();
        write(&outside.join("secret.txt"), b"secret\n");
        #[cfg(unix)]
        std::os::unix::fs::symlink(&outside, root.join("evasion")).unwrap();

        let config = Config {
            bind: "127.0.0.1".into(),
            port: 0,
            projects: vec![
                ProjectConfig {
                    name: "projet".into(),
                    path: root.to_string_lossy().into_owned(),
                    write: false,
                    exec: true,
                    allow: vec!["echo".into(), "cat".into(), "sleep".into(), "ls".into()],
                },
                ProjectConfig {
                    name: "travail".into(),
                    path: work.to_string_lossy().into_owned(),
                    write: true,
                    exec: false,
                    allow: Vec::new(),
                },
            ],
        };
        Env { base, root, work, config }
    }

    pub fn project_id(&self, index: usize) -> String {
        let root = std::fs::canonicalize(&self.config.projects[index].path).unwrap();
        noklyr_companion::paths::project_id(&root)
    }
}
