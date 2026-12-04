use std::time::{SystemTime, UNIX_EPOCH};

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use crypto_box::{
    aead::{Aead, AeadCore, OsRng},
    PublicKey, SalsaBox, SecretKey,
};
use qrcode::{render::unicode, QrCode};
use rand::RngCore;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tiny_http::{Header, Method, Response, Server, StatusCode};

use crate::config::{AuthorizedPeer, NodeStore, PendingPairingToken, SyncedVaultPayload};

/// QR code pairing payload URI (`noklyr://pair?...`) exchanged between
/// `noklyr-mcp` and the Noklyr mobile app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairingUri {
    pub version: u8,
    pub endpoint: String,
    pub server_public_key_b64: String,
    pub token_b64: String,
}

impl PairingUri {
    pub fn to_uri(&self) -> String {
        format!(
            "noklyr://pair?v={}&ep={}&pk={}&tok={}",
            self.version, self.endpoint, self.server_public_key_b64, self.token_b64
        )
    }

    pub fn render_ascii_qr(&self) -> Option<String> {
        let code = QrCode::new(self.to_uri()).ok()?;
        Some(
            code.render::<unicode::Dense1x2>()
                .dark_color(unicode::Dense1x2::Light)
                .light_color(unicode::Dense1x2::Dark)
                .build(),
        )
    }
}

/// End-to-end encrypted sync envelope using NaCl `crypto_box`
/// (`X25519` + `XSalsa20-Poly1305`, 24-byte nonce) — wire-compatible with Dart `pinenacl`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SyncEnvelope {
    pub version: u8,
    pub sender_pk: String,
    pub nonce: String,
    pub ciphertext: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairRequestPayload {
    pub pairing_token: String,
    pub device_name: String,
}

pub fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub fn encode_pk(pk: &PublicKey) -> String {
    URL_SAFE_NO_PAD.encode(pk.as_bytes())
}

pub fn decode_pk(b64: &str) -> Result<PublicKey, String> {
    let bytes = URL_SAFE_NO_PAD
        .decode(b64)
        .map_err(|e| format!("invalid base64 public key: {e}"))?;
    let arr: [u8; 32] = bytes
        .try_into()
        .map_err(|_| "public key must be 32 bytes".to_string())?;
    Ok(PublicKey::from(arr))
}

pub fn public_key_fingerprint(pk: &PublicKey) -> String {
    let digest = Sha256::digest(pk.as_bytes());
    let b64 = URL_SAFE_NO_PAD.encode(digest);
    format!("SHA256:{}", &b64[..16])
}

pub fn generate_pairing_token() -> PendingPairingToken {
    let mut bytes = [0u8; 24];
    OsRng.fill_bytes(&mut bytes);
    PendingPairingToken {
        token_b64: URL_SAFE_NO_PAD.encode(bytes),
        expires_at_unix: now_unix() + 300, // 5 minutes TTL
    }
}

#[allow(dead_code)]
pub fn encrypt_envelope(
    sender_sk: &SecretKey,
    recipient_pk: &PublicKey,
    plaintext: &[u8],
) -> Result<SyncEnvelope, String> {
    let salsa = SalsaBox::new(recipient_pk, sender_sk);
    let nonce = SalsaBox::generate_nonce(&mut OsRng);
    let ciphertext = salsa
        .encrypt(&nonce, plaintext)
        .map_err(|_| "encryption failed".to_string())?;

    Ok(SyncEnvelope {
        version: 1,
        sender_pk: encode_pk(&sender_sk.public_key()),
        nonce: URL_SAFE_NO_PAD.encode(nonce),
        ciphertext: URL_SAFE_NO_PAD.encode(ciphertext),
    })
}

pub fn decrypt_envelope(
    recipient_sk: &SecretKey,
    envelope: &SyncEnvelope,
) -> Result<Vec<u8>, String> {
    let sender_pk = decode_pk(&envelope.sender_pk)?;
    let nonce_bytes = URL_SAFE_NO_PAD
        .decode(&envelope.nonce)
        .map_err(|_| "invalid base64 nonce".to_string())?;
    if nonce_bytes.len() != 24 {
        return Err("nonce must be 24 bytes".to_string());
    }
    let ct_bytes = URL_SAFE_NO_PAD
        .decode(&envelope.ciphertext)
        .map_err(|_| "invalid base64 ciphertext".to_string())?;

    let salsa = SalsaBox::new(&sender_pk, recipient_sk);
    salsa
        .decrypt(nonce_bytes.as_slice().into(), ct_bytes.as_ref())
        .map_err(|_| "decryption or MAC verification failed".to_string())
}

/// Runs the E2E-encrypted Sync & Pairing HTTP server (`GET /health`, `POST /pair`, `POST /sync`).
pub fn run_sync_http_server(bind_addr: &str, store: NodeStore) -> Result<(), String> {
    let server = Server::http(bind_addr)
        .map_err(|e| format!("failed to bind sync server on {bind_addr}: {e}"))?;

    eprintln!("noklyr-mcp Sync/Pairing HTTP listening on http://{bind_addr}");

    for mut req in server.incoming_requests() {
        let method = req.method().clone();
        let url = req.url().to_string();

        let response = match (method, url.as_str()) {
            (Method::Get, "/health") => match store.load_or_create_keypair() {
                Ok(sk) => {
                    let pk = sk.public_key();
                    json_response(
                        200,
                        &serde_json::json!({
                            "status": "ok",
                            "version": env!("CARGO_PKG_VERSION"),
                            "public_key": encode_pk(&pk),
                            "fingerprint": public_key_fingerprint(&pk),
                        }),
                    )
                }
                Err(e) => json_response(500, &serde_json::json!({"error": e.to_string()})),
            },
            (Method::Post, "/pair") => {
                let mut body = String::new();
                if req.as_reader().read_to_string(&mut body).is_err() {
                    json_response(400, &serde_json::json!({"error": "invalid body"}))
                } else {
                    handle_pair_request(&store, &body)
                }
            }
            (Method::Post, "/sync") => {
                let mut body = String::new();
                if req.as_reader().read_to_string(&mut body).is_err() {
                    json_response(400, &serde_json::json!({"error": "invalid body"}))
                } else {
                    handle_sync_request(&store, &body)
                }
            }
            _ => json_response(404, &serde_json::json!({"error": "not found"})),
        };

        let _ = req.respond(response);
    }

    Ok(())
}

fn handle_pair_request(store: &NodeStore, body: &str) -> Response<std::io::Cursor<Vec<u8>>> {
    let envelope: SyncEnvelope = match serde_json::from_str(body) {
        Ok(e) => e,
        Err(e) => return json_response(400, &serde_json::json!({"error": format!("bad envelope: {e}")})),
    };

    let sk = match store.load_or_create_keypair() {
        Ok(k) => k,
        Err(e) => return json_response(500, &serde_json::json!({"error": e.to_string()})),
    };

    let plaintext = match decrypt_envelope(&sk, &envelope) {
        Ok(p) => p,
        Err(e) => return json_response(401, &serde_json::json!({"error": e})),
    };

    let pair_req: PairRequestPayload = match serde_json::from_slice(&plaintext) {
        Ok(p) => p,
        Err(e) => return json_response(400, &serde_json::json!({"error": format!("bad pair payload: {e}")})),
    };

    let valid = store
        .take_valid_pairing_token(&pair_req.pairing_token, now_unix())
        .unwrap_or(false);
    if !valid {
        return json_response(403, &serde_json::json!({"error": "invalid or expired pairing token"}));
    }

    let peer = AuthorizedPeer {
        public_key_b64: envelope.sender_pk.clone(),
        device_name: pair_req.device_name,
        paired_at_unix: now_unix(),
    };
    if let Err(e) = store.save_peer(peer) {
        return json_response(500, &serde_json::json!({"error": e.to_string()}));
    }

    let pk = sk.public_key();
    json_response(
        200,
        &serde_json::json!({
            "status": "paired",
            "server_public_key": encode_pk(&pk),
            "fingerprint": public_key_fingerprint(&pk),
        }),
    )
}

fn handle_sync_request(store: &NodeStore, body: &str) -> Response<std::io::Cursor<Vec<u8>>> {
    let envelope: SyncEnvelope = match serde_json::from_str(body) {
        Ok(e) => e,
        Err(e) => return json_response(400, &serde_json::json!({"error": format!("bad envelope: {e}")})),
    };

    let authorized = store
        .is_authorized_peer(&envelope.sender_pk)
        .unwrap_or(false);
    if !authorized {
        return json_response(403, &serde_json::json!({"error": "unpaired device"}));
    }

    let sk = match store.load_or_create_keypair() {
        Ok(k) => k,
        Err(e) => return json_response(500, &serde_json::json!({"error": e.to_string()})),
    };

    let plaintext = match decrypt_envelope(&sk, &envelope) {
        Ok(p) => p,
        Err(e) => return json_response(401, &serde_json::json!({"error": e})),
    };

    let payload: SyncedVaultPayload = match serde_json::from_slice(&plaintext) {
        Ok(p) => p,
        Err(e) => return json_response(400, &serde_json::json!({"error": format!("bad sync payload: {e}")})),
    };

    let ssh_count = payload.ssh_profiles.len();
    let s3_count = payload.s3_profiles.len();

    if let Err(e) = store.save_encrypted_vault(&payload) {
        return json_response(500, &serde_json::json!({"error": e.to_string()}));
    }

    json_response(
        200,
        &serde_json::json!({
            "status": "synced",
            "ssh_count": ssh_count,
            "s3_count": s3_count,
        }),
    )
}

fn json_response(status: u16, value: &serde_json::Value) -> Response<std::io::Cursor<Vec<u8>>> {
    let body = serde_json::to_vec(value).unwrap_or_default();
    let header = Header::from_bytes("Content-Type", "application/json").unwrap();
    Response::from_data(body)
        .with_status_code(StatusCode(status))
        .with_header(header)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_pairing_uri_and_renders_qr() {
        let pairing = PairingUri {
            version: 1,
            endpoint: "http://100.64.0.10:8787".to_string(),
            server_public_key_b64: "server_pub_placeholder".to_string(),
            token_b64: "ephemeral_token_placeholder".to_string(),
        };

        assert_eq!(
            pairing.to_uri(),
            "noklyr://pair?v=1&ep=http://100.64.0.10:8787&pk=server_pub_placeholder&tok=ephemeral_token_placeholder"
        );
        assert!(pairing.render_ascii_qr().is_some());
    }

    #[test]
    fn crypto_box_envelope_roundtrip() {
        let mobile_sk = SecretKey::generate(&mut OsRng);
        let server_sk = SecretKey::generate(&mut OsRng);

        let env = encrypt_envelope(&mobile_sk, &server_sk.public_key(), b"hello noklyr").unwrap();
        let decrypted = decrypt_envelope(&server_sk, &env).unwrap();
        assert_eq!(decrypted, b"hello noklyr");
    }
}
