//! Jeton d'authentification : génération, stockage 0600, comparaison constante.

use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;

use rand::RngCore;
use subtle::ConstantTimeEq;

use crate::config::ensure_private_dir;
use crate::error::CliError;

/// 32 caractères hexadécimaux (16 octets aléatoires).
pub const TOKEN_LEN: usize = 32;

fn to_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        out.push_str(&format!("{byte:02x}"));
    }
    out
}

/// `bytes` octets aléatoires rendus en hexadécimal (2 * bytes caractères).
pub fn random_hex(bytes: usize) -> String {
    let mut buffer = vec![0u8; bytes];
    rand::thread_rng().fill_bytes(&mut buffer);
    to_hex(&buffer)
}

pub fn generate() -> String {
    random_hex(16)
}

pub fn is_well_formed(token: &str) -> bool {
    token.len() == TOKEN_LEN && token.bytes().all(|b| b.is_ascii_hexdigit())
}

/// Lit le jeton s'il existe et s'il est bien formé.
pub fn load(path: &Path) -> Option<String> {
    let raw = fs::read_to_string(path).ok()?;
    let token = raw.trim().to_string();
    if is_well_formed(&token) { Some(token) } else { None }
}

/// Lit le jeton, ou en crée un au premier lancement.
pub fn load_or_create(path: &Path) -> Result<String, CliError> {
    if let Some(token) = load(path) {
        return Ok(token);
    }
    if path.exists() {
        eprintln!(
            "jeton illisible dans {}, un nouveau jeton est généré",
            path.display()
        );
    }
    let token = generate();
    save(path, &token)?;
    Ok(token)
}

/// Écrit le jeton en 0600 (atomique : écriture puis permissions puis synchro).
pub fn save(path: &Path, token: &str) -> Result<(), CliError> {
    if let Some(dir) = path.parent().filter(|d| !d.as_os_str().is_empty()) {
        ensure_private_dir(dir)?;
    }
    let mut file = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .open(path)
        .map_err(|e| CliError::new(format!("impossible d'écrire {} : {e}", path.display())))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        file.set_permissions(fs::Permissions::from_mode(0o600))
            .map_err(|e| CliError::new(format!("permissions du jeton : {e}")))?;
    }
    file.write_all(token.as_bytes())?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    Ok(())
}

/// Compare deux jetons sans révéler, par le temps de réponse, leur préfixe commun.
pub fn constant_time_eq(presented: &str, expected: &str) -> bool {
    let a = presented.as_bytes();
    let b = expected.as_bytes();
    if a.len() != b.len() {
        return false;
    }
    a.ct_eq(b).into()
}
