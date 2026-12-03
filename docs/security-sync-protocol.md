# Noklyr — Security & Sync Protocol (v0.2 Spec)

This document defines how the Noklyr mobile app pairs with a remote `noklyr-mcp` node, synchronizes selected profiles without a central server, and enforces per-tool execution policies.

---

## 1. Threat Model & Guarantees

- **No Central Relay:** All traffic flows directly between the phone and `noklyr-mcp` over the user's private network (Tailscale, WireGuard, LAN) or private tunnel.
- **Defense in Depth:** Even if transport TLS is terminated by a reverse proxy or absent on a private LAN, the sync payload itself is **end-to-end encrypted** with `X25519` + `XChaCha20-Poly1305`.
- **Opt-In Sharing Only:** Every SSH and S3 profile in Noklyr has `share_with_mcp = false` by default. Unshared profiles never leave the device.
- **Encrypted at Rest on Both Ends:** Mobile uses Drift + SQLCipher (key in Android Keystore); `noklyr-mcp` stores synced profiles in an encrypted local vault file (`vault.enc`) sealed with a node-local key.

---

## 2. QR Code Pairing Flow

1. On the VPS / Raspberry Pi, the operator runs:
   ```bash
   noklyr-mcp pair --endpoint http://100.64.x.y:8787
   ```
2. `noklyr-mcp` generates:
   - A long-term `X25519` static keypair (if not already initialized).
   - A short-lived single-use `pairing_token` (32 random bytes, TTL 5 minutes).
   - A QR code encoding a compact URI:
     ```text
     noklyr://pair?v=1&ep=<url-encoded-endpoint>&pk=<base64url-server-x25519-pub>&tok=<base64url-token>
     ```
3. The user scans the QR code in Noklyr (**Vault → Pair MCP Node**).
4. Noklyr generates a device `X25519` keypair, derives the shared secret via `X25519(device_sk, server_pk)` + `HKDF-SHA256`, and sends a signed/AEAD-encrypted pairing confirmation containing `device_pk`, `device_name`, and `pairing_token`.
5. `noklyr-mcp` validates the token, pins `device_pk` in its authorized peer list, invalidates the pairing token, and returns an encrypted acknowledgment.

---

## 3. Encrypted Profile Sync Envelope

Whenever the user updates a shared profile or triggers a sync from Noklyr:

```json
{
  "version": 1,
  "sender_pk": "<base64url-device-x25519-pub>",
  "nonce": "<base64url-24-bytes>",
  "ciphertext": "<base64url-xchacha20poly1305-payload>"
}
```

Decrypted plaintext payload:

```json
{
  "sync_id": "uuid-v4",
  "timestamp": "2026-12-03T12:00:00Z",
  "profiles": [
    {
      "id": "node-prod-1",
      "kind": "ssh",
      "label": "vps-prod",
      "host": "10.0.0.12",
      "port": 22,
      "username": "deploy",
      "auth": { "type": "ed25519", "private_key_pem": "..." },
      "policies": {
        "ssh.exec_readonly": "auto",
        "ssh.exec": "confirm"
      }
    },
    {
      "id": "s3-backups",
      "kind": "s3",
      "label": "r2-backups",
      "endpoint": "https://<account>.r2.cloudflarestorage.com",
      "region": "auto",
      "bucket": "noklyr-backups",
      "access_key_id": "...",
      "secret_access_key": "...",
      "policies": {
        "s3.list": "auto",
        "s3.get": "auto",
        "s3.put": "confirm",
        "s3.delete": "deny"
      }
    }
  ]
}
```

---

## 4. Per-Tool Execution Policies

Every MCP tool exposed by `noklyr-mcp` is evaluated against the profile's policy before execution:

| Policy | Behavior |
| :--- | :--- |
| `auto` | Executed immediately by `noklyr-mcp`; logged to the local audit trail. |
| `confirm` | `noklyr-mcp` holds the MCP tool call, pushes an encrypted approval request over WebSocket to the paired Noklyr mobile app (showing tool name, target profile, and exact arguments/command), and executes only upon explicit user approval (with configurable timeout, default `deny`). |
| `deny` | Rejected immediately with a permission-denied MCP error. |
