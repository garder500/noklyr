# Noklyr — Architecture

## 1. Core Principles

- **Local-First & Zero Cloud Dependency:** Every credential, host profile, snippet, and conversation lives on the user's device inside an encrypted local database. No central Noklyr server exists.
- **Standalone & Augmented Modes:** Noklyr is immediately useful as a standalone SSH, S3, and LLM/Agent client (v0.1). Pairing with `noklyr-mcp` (v0.2) extends the same profiles to remote AI agents with explicit opt-in and granular tool policies.
- **Minimalist Monochrome UI:** High-contrast Dark (`#0B0D10`) and Light (`#FAFAFA`) surfaces, crisp `1px` borders, clean UI typography paired with `JetBrains Mono` for hosts, logs, paths, and tool payloads.

---

## 2. Mobile Application (`apps/mobile`)

- **Framework:** Flutter (Dart), targeting **Android first** (`com.noklyr.app`), designed with clean platform abstractions for future iOS support.
- **Architectural Pattern:** Layered MVVM (`data` → `domain` → `ui`).

```text
apps/mobile/lib/
├── main.dart
├── data/
│   ├── models/          # Raw DB / network DTOs
│   ├── repositories/    # Single source of truth per feature
│   └── services/        # Drift/SQLCipher DB, Keystore, SSH, S3, Agent clients
├── domain/
│   └── models/          # Clean immutable domain entities (SshNode, S3Profile, AgentEndpoint, McpPeer)
└── ui/
    ├── core/            # NoklyrTheme (Dark/Light), typography, shared monochrome components
    └── features/
        ├── nodes/       # SSH nodes, quick snippets, interactive terminal
        ├── storage/     # S3/R2/MinIO browser, preview, inline text/YAML editor
        ├── agent/       # Streaming chat, tool call cards, approval prompts
        └── vault/       # Encrypted vault status, SSH keys, paired MCP nodes, settings
```

### Local Vault & Encryption

- **Database:** SQLite via **Drift** backed by **SQLCipher** so all tables (hostnames, SSH private keys, S3 credentials, chat history, paired MCP peers) are encrypted at rest.
- **Key Management:** A randomly generated 256-bit master key is stored in **Android Keystore** (via `flutter_secure_storage`).
- **App Lock:** Optional biometric / device PIN unlock gate.

### Navigation Shell (4 Tabs)

1. **Nodes:** SSH server list, connection status, quick commands/snippets, interactive terminal (`dartssh2` + `xterm`), TOFU host key verification. Private IPs (Tailscale / WireGuard) work transparently via the Android OS network stack.
2. **Storage:** Generic S3 SigV4 client (AWS S3, Cloudflare R2, MinIO, OVH, Scaleway via custom endpoint). Supports bucket/prefix browsing, upload/download/delete, quick preview (text/JSON/images), presigned URL sharing, and inline text/YAML/JSON editing.
3. **Agent:** Modular chat interface with streaming responses and structured tool-call display. Supports two v0.1 backends:
   - **Remote Agent Gateway** (WebSocket / SSE streaming with `text`, `tool_call`, `tool_result`, `approval` events — e.g., ZeroClaw or custom harness).
   - **OpenAI-compatible HTTP API** (Ollama, vLLM, OpenRouter, OpenAI) for direct chat without a harness.
4. **Vault:** Credential & key manager (Ed25519/RSA key import & in-app generation), `share_with_mcp` opt-in toggles, paired `noklyr-mcp` nodes, and Dark/Light theme settings.

---

## 3. Companion Server (`server/noklyr-mcp`)

- **Language:** Rust — compiled as a single static binary (`x86_64` and `aarch64` for VPS / Raspberry Pi / PC) with minimal RAM footprint and zero runtime dependencies.
- **Dual Interface:**
  1. **MCP Interface (for the Agent Harness):**
     - `stdio` JSON-RPC transport (spawned directly by the harness).
     - Local Streamable HTTP (`127.0.0.1`) for persistent daemon mode.
     - **Code Mode by default** (`search` + `execute` powered by embedded pure-Rust `boa_engine` JS sandbox exposing `noklyr.profiles.*`, `noklyr.ssh.*`, and pure-Rust SigV4 `noklyr.s3.*`, enforcing synced `AUTO`/`CONFIRM`/`DENY` policies; pass `--classic-tools` for per-tool MCP schemas).
  2. **Sync & Pairing Interface (for Noklyr Mobile):**
     - End-to-end encrypted HTTP/WebSocket endpoint reachable over Tailscale, WireGuard, LAN, or Cloudflare Tunnel.
     - Handles QR pairing handshake, encrypted profile sync pushes, and real-time approval requests for sensitive tool calls.
- **Deployment:** Single command via `systemd` service or `Docker` container.
