use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use crypto_box::{
    aead::{Aead, AeadCore, OsRng},
    PublicKey, SalsaBox, SecretKey,
};
use serde::{Deserialize, Serialize};

/// Per-tool execution policy enforced by `noklyr-mcp`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ToolPolicy {
    Auto,
    Confirm,
    Deny,
}

#[allow(dead_code)]
impl ToolPolicy {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Confirm => "confirm",
            Self::Deny => "deny",
        }
    }
}

/// Runtime configuration for the `noklyr-mcp` companion node.
#[derive(Debug, Clone)]
pub struct NodeConfig {
    pub data_dir: PathBuf,
    pub mcp_http_bind: String,
    pub sync_bind: String,
}

impl Default for NodeConfig {
    fn default() -> Self {
        let data_dir = std::env::var("NOKLYR_DATA_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(|_| PathBuf::from(".noklyr-mcp"));

        Self {
            data_dir,
            mcp_http_bind: std::env::var("NOKLYR_MCP_HTTP_BIND")
                .unwrap_or_else(|_| "127.0.0.1:8786".to_string()),
            sync_bind: std::env::var("NOKLYR_SYNC_BIND")
                .unwrap_or_else(|_| "0.0.0.0:8787".to_string()),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuthorizedPeer {
    pub public_key_b64: String,
    pub device_name: String,
    pub paired_at_unix: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PendingPairingToken {
    pub token_b64: String,
    pub expires_at_unix: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncedSshProfile {
    pub id: String,
    pub label: String,
    pub host: String,
    pub port: u16,
    pub username: String,
    pub auth_kind: String,
    #[serde(default)]
    pub private_key_pem: Option<String>,
    #[serde(default)]
    pub policies: HashMap<String, ToolPolicy>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncedS3Profile {
    pub id: String,
    pub label: String,
    pub endpoint: String,
    pub region: String,
    #[serde(default)]
    pub bucket: String,
    pub access_key_id: String,
    pub secret_access_key: String,
    pub path_style: bool,
    #[serde(default)]
    pub policies: HashMap<String, ToolPolicy>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SyncedVaultPayload {
    pub sync_id: String,
    pub timestamp: String,
    #[serde(default)]
    pub ssh_profiles: Vec<SyncedSshProfile>,
    #[serde(default)]
    pub s3_profiles: Vec<SyncedS3Profile>,
}

/// Manages local keypair, paired peers, pairing token, and encrypted `vault.enc`.
pub struct NodeStore {
    dir: PathBuf,
}

impl NodeStore {
    pub fn new(dir: impl AsRef<Path>) -> std::io::Result<Self> {
        fs::create_dir_all(dir.as_ref())?;
        Ok(Self {
            dir: dir.as_ref().to_path_buf(),
        })
    }

    pub fn load_or_create_keypair(&self) -> std::io::Result<SecretKey> {
        let path = self.dir.join("node_key.bin");
        if path.exists() {
            let bytes = fs::read(&path)?;
            if bytes.len() == 32 {
                let mut arr = [0u8; 32];
                arr.copy_from_slice(&bytes);
                return Ok(SecretKey::from(arr));
            }
        }
        let sk = SecretKey::generate(&mut OsRng);
        fs::write(&path, sk.to_bytes())?;
        Ok(sk)
    }

    pub fn load_peers(&self) -> std::io::Result<Vec<AuthorizedPeer>> {
        let path = self.dir.join("peers.json");
        if !path.exists() {
            return Ok(Vec::new());
        }
        let raw = fs::read_to_string(path)?;
        Ok(serde_json::from_str(&raw).unwrap_or_default())
    }

    pub fn save_peer(&self, peer: AuthorizedPeer) -> std::io::Result<()> {
        let mut peers = self.load_peers()?;
        peers.retain(|p| p.public_key_b64 != peer.public_key_b64);
        peers.push(peer);
        let raw = serde_json::to_string_pretty(&peers)?;
        fs::write(self.dir.join("peers.json"), raw)
    }

    pub fn is_authorized_peer(&self, pk_b64: &str) -> std::io::Result<bool> {
        Ok(self
            .load_peers()?
            .iter()
            .any(|p| p.public_key_b64 == pk_b64))
    }

    pub fn save_pairing_token(&self, token: &PendingPairingToken) -> std::io::Result<()> {
        let raw = serde_json::to_string_pretty(token)?;
        fs::write(self.dir.join("pairing_token.json"), raw)
    }

    pub fn take_valid_pairing_token(&self, candidate: &str, now_unix: u64) -> std::io::Result<bool> {
        let path = self.dir.join("pairing_token.json");
        if !path.exists() {
            return Ok(false);
        }
        let raw = fs::read_to_string(&path)?;
        let pending: PendingPairingToken = match serde_json::from_str(&raw) {
            Ok(p) => p,
            Err(_) => return Ok(false),
        };
        if pending.token_b64 == candidate && now_unix <= pending.expires_at_unix {
            let _ = fs::remove_file(&path);
            return Ok(true);
        }
        Ok(false)
    }

    /// Encrypts and writes the synced vault at rest using the node's own X25519 keypair.
    pub fn save_encrypted_vault(&self, payload: &SyncedVaultPayload) -> std::io::Result<()> {
        let sk = self.load_or_create_keypair()?;
        let pk: PublicKey = sk.public_key();
        let salsa = SalsaBox::new(&pk, &sk);
        let nonce = SalsaBox::generate_nonce(&mut OsRng);
        let plaintext = serde_json::to_vec(payload)?;
        let ciphertext = salsa
            .encrypt(&nonce, plaintext.as_ref())
            .map_err(|_| std::io::Error::other("vault encryption failed"))?;

        let blob = serde_json::json!({
            "v": 1,
            "nonce": URL_SAFE_NO_PAD.encode(nonce),
            "ciphertext": URL_SAFE_NO_PAD.encode(ciphertext),
        });
        fs::write(self.dir.join("vault.enc"), serde_json::to_string(&blob)?)
    }

    /// Decrypts `vault.enc` into memory, returning an empty vault if none exists yet.
    pub fn load_encrypted_vault(&self) -> std::io::Result<SyncedVaultPayload> {
        let path = self.dir.join("vault.enc");
        if !path.exists() {
            return Ok(SyncedVaultPayload::default());
        }
        let sk = self.load_or_create_keypair()?;
        let pk: PublicKey = sk.public_key();
        let salsa = SalsaBox::new(&pk, &sk);

        let raw = fs::read_to_string(path)?;
        let blob: serde_json::Value = serde_json::from_str(&raw)?;
        let nonce_b64 = blob["nonce"].as_str().unwrap_or_default();
        let ct_b64 = blob["ciphertext"].as_str().unwrap_or_default();

        let nonce_bytes = URL_SAFE_NO_PAD
            .decode(nonce_b64)
            .map_err(|_| std::io::Error::other("invalid vault nonce"))?;
        let ct_bytes = URL_SAFE_NO_PAD
            .decode(ct_b64)
            .map_err(|_| std::io::Error::other("invalid vault ciphertext"))?;

        let plaintext = salsa
            .decrypt(nonce_bytes.as_slice().into(), ct_bytes.as_ref())
            .map_err(|_| std::io::Error::other("vault decryption failed"))?;

        serde_json::from_slice(&plaintext).map_err(std::io::Error::other)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_config_binds_mcp_to_loopback() {
        let cfg = NodeConfig::default();
        assert!(cfg.mcp_http_bind.starts_with("127.0.0.1:"));
        assert_eq!(ToolPolicy::Confirm.as_str(), "confirm");
    }

    #[test]
    fn encrypted_vault_roundtrip() {
        let tmp = std::env::temp_dir().join(format!("noklyr-test-{}", rand::random::<u64>()));
        let store = NodeStore::new(&tmp).unwrap();

        let payload = SyncedVaultPayload {
            sync_id: "sync-1".to_string(),
            timestamp: "2026-12-04T01:30:00Z".to_string(),
            ssh_profiles: vec![SyncedSshProfile {
                id: "n1".to_string(),
                label: "vps-prod".to_string(),
                host: "100.64.0.12".to_string(),
                port: 22,
                username: "deploy".to_string(),
                auth_kind: "ed25519Key".to_string(),
                private_key_pem: Some("SECRET_PEM".to_string()),
                policies: HashMap::from([
                    ("ssh.exec_readonly".to_string(), ToolPolicy::Auto),
                    ("ssh.exec".to_string(), ToolPolicy::Confirm),
                ]),
            }],
            s3_profiles: vec![],
        };

        store.save_encrypted_vault(&payload).unwrap();
        let raw_on_disk = fs::read_to_string(tmp.join("vault.enc")).unwrap();
        assert!(!raw_on_disk.contains("SECRET_PEM"));

        let loaded = store.load_encrypted_vault().unwrap();
        assert_eq!(loaded.ssh_profiles.len(), 1);
        assert_eq!(loaded.ssh_profiles[0].label, "vps-prod");
        let _ = fs::remove_dir_all(&tmp);
    }
}
