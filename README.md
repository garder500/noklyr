# Noklyr

**Local-First Mobile Cockpit for Infrastructure & AI Agents.**

Manage your servers (SSH, Docker, Kubernetes, Cloud), object storage (S3, R2, MinIO), and autonomous AI agents (via MCP) directly from your phone — with zero central cloud server and all credentials encrypted locally.

---

## Architecture Overview

```text
┌─────────────────────────────────────────────────────────┐
│                  NOKLYR (Flutter App)                   │
│  [ UI Dark/Light ]  [ Drift + SQLCipher ]  [ Keystore ] │
│                                                         │
│  Direct Modules (v0.1):                                 │
│  • SSH Client (Interactive Terminal + Quick Snippets)   │
│  • S3 Client (SigV4: AWS / R2 / MinIO + Inline Editor)  │
│  • AI Agent Client (Gateway WS/SSE + OpenAI-compatible) │
└───────────────┬─────────────────────────┬───────────────┘
                │ Direct Connections       │ E2E Encrypted Sync (v0.2)
                ▼                         ▼
┌───────────────────────────────┐   ┌───────────────────────────────────┐
│   Remote Infra & Services     │   │   Agent Node (VPS / Pi / PC)      │
│ • VPS / Raspberry Pi (SSH)    │   │ ┌───────────────┐ ┌─────────────┐ │
│ • S3 / R2 / MinIO / OVH / SCW │   │ │ Agent Harness │◄┤ noklyr-mcp  │ │
│ • Docker & Kubernetes (v0.3+) │   │ │ (ZeroClaw...) │ │ (Rust bin)  │ │
│ • Cloud APIs (v0.3+)          │   │ └───────────────┘ └─────────────┘ │
└───────────────────────────────┘   └───────────────────────────────────┘
```

## Monorepo Structure

```text
noklyr/
├── apps/
│   └── mobile/          # Flutter mobile app (Android-first MVP, com.noklyr.app)
├── server/
│   └── noklyr-mcp/      # Rust companion server (MCP stdio + HTTP, E2E sync daemon)
└── docs/
    ├── architecture.md             # Mobile & server architecture decisions
    ├── security-sync-protocol.md   # QR pairing, X25519+AEAD sync & tool policies
    └── roadmap.md                  # v0.1 → v0.3+ milestones
```

## Quickstart

### Mobile App (Flutter)

```bash
cd apps/mobile
flutter pub get
flutter analyze
flutter test
flutter run
```

### Companion Server (`noklyr-mcp` — Rust)

```bash
cd server/noklyr-mcp
cargo test
cargo run -- status
cargo run -- serve --stdio
```

## Documentation

- [Architecture](docs/architecture.md)
- [Security & Sync Protocol](docs/security-sync-protocol.md)
- [Roadmap](docs/roadmap.md)

## License

Noklyr is free and open-source software licensed under the **GNU Affero General Public License v3.0 or later (`AGPL-3.0-or-later`)** — see [`LICENSE`](LICENSE).

An additional permission under GNU AGPLv3 Section 7 is granted in [`NOTICE`](NOTICE) to allow linking and distributing builds with Android / iOS platform SDKs, Google Play Services, Google ML Kit, and Google MediaPipe / LiteRT-LM via official app stores (such as Google Play Store).
