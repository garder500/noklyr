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
}

/// End-to-end encrypted sync envelope (`X25519` + `XChaCha20-Poly1305`).
#[allow(dead_code)]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SyncEnvelope {
    pub version: u8,
    pub sender_pk: String,
    pub nonce: String,
    pub ciphertext: String,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_pairing_uri() {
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
    }
}
