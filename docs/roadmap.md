# Noklyr — Roadmap

## v0.1 — Standalone Mobile Cockpit (Android MVP)

- [x] Monorepo scaffold (`apps/mobile` Flutter + `server/noklyr-mcp` Rust)
- [x] Monochrome Design System (Dark `#0B0D10` / Light `#FAFAFA`, 4-tab navigation)
- [ ] Encrypted Local Vault (Drift + SQLCipher + Android Keystore master key + optional biometric/PIN lock)
- [ ] **SSH Module:**
  - Node CRUD + Ed25519/RSA key import & in-app generation + password auth
  - TOFU host key verification
  - Interactive terminal (`dartssh2` + `xterm`)
  - Quick commands / snippets
- [ ] **S3 Module:**
  - Generic SigV4 client (AWS S3, Cloudflare R2, MinIO, OVH, Scaleway)
  - Bucket & prefix browser, upload, download, delete
  - Quick preview (text, JSON, images) + presigned URL sharing
  - Inline text/YAML/JSON file editor
- [ ] **AI Agent Module:**
  - Streaming chat UI with structured tool-call display
  - Backend 1: Remote Agent Gateway (WebSocket / SSE)
  - Backend 2: OpenAI-compatible HTTP endpoint (Ollama, vLLM, OpenRouter, API)

## v0.2 — Encrypted Sync & `noklyr-mcp` Bridge

- [ ] QR code pairing (`X25519` + `XChaCha20-Poly1305`)
- [ ] Selective opt-in profile sync (`share_with_mcp`) from mobile to `noklyr-mcp`
- [ ] `noklyr-mcp` MCP tools for SSH & S3 over `stdio` and local Streamable HTTP (`127.0.0.1`)
- [ ] Per-tool policies (`auto` / `confirm` / `deny`) with live mobile approval prompts
- [ ] 1-liner deployment scripts (`systemd` + Docker)

## v0.3+ — Infrastructure Extensions & iOS

- [ ] iOS build & Keychain integration
- [ ] Docker (TCP/HTTP) & Kubernetes modules
- [ ] Cloud API connectors (Cloudflare, OVH, AWS, GCP, Azure)
- [ ] Encrypted vault backup export/import
