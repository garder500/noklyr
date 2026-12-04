# Noklyr — Standalone Mobile AI Agent Harness

Noklyr functions both as a remote cockpit (paired with `noklyr-mcp` or a remote Gateway) **and** as a **self-contained mobile AI Agent Harness** using direct LLM API keys/URLs — no external agent server required.

---

## 1. Supported Native Protocols

| Protocol | Endpoint | Capabilities |
| :--- | :--- | :--- |
| **Anthropic Messages API** | `POST /v1/messages` (custom `baseUrl` supported) | Native SSE streaming, `tool_use` / `tool_result`, **3-breakpoint Prompt Caching** (`cache_control: {"type": "ephemeral"}`), token + cache-hit metrics. |
| **OpenAI-Compatible API** | `POST /v1/chat/completions` | Native SSE streaming, `tool_calls` / `role: "tool"`, prefix-cache-friendly deterministic tool ordering (Ollama, vLLM, OpenRouter, OpenAI, LiteLLM). |
| **Remote Agent Gateway** | `ws://` / `wss://` | Live WebSocket events (`text_delta`, `tool_call`, `tool_result`, `approval_request` / `approval_response`) for external harnesses like ZeroClaw. |

---

## 2. Built-in Local Tools (Executed Directly on Device)

- **SSH Tools:** `noklyr_list_nodes`, `noklyr_ssh_probe_metrics`, `noklyr_ssh_exec_readonly`, `noklyr_ssh_exec`, `noklyr_run_snippet`.
- **S3 Tools:** `noklyr_list_buckets`, `noklyr_s3_list`, `noklyr_s3_read_text`, `noklyr_s3_write_text`, `noklyr_s3_delete`, `noklyr_s3_presign_url`.
- **Encrypted Local Memory:** `noklyr_memory_list`, `noklyr_memory_get`, `noklyr_memory_set` (stored in the local encrypted Drift/SQLCipher Vault so your personal assistant remembers infra context across threads).
- **External MCP Tools:** Connected directly from the phone via **Streamable HTTP MCP** (`POST` JSON-RPC 2.0 `initialize`, `tools/list`, `tools/call`) with encrypted auth headers and locally cached tool schemas.

---

## 3. Execution Modes & Security Guardrails

Switchable directly in the chat header (like Antigravity):

- **`Policy` (Default):** Enforces the granular `AUTO` / `CONFIRM` / `DENY` policies configured on each SSH node, S3 bucket, and External MCP server.
- **`Ask`:** Requires explicit `Approve` / `Deny` confirmation before every single tool call.
- **`Auto`:** Executes tools automatically across multi-step turns (up to `maxSteps`, default 8, with an immediate `Stop` button), while still respecting explicit `DENY` rules.

---

## 4. Multi-Conversation Persistence, Prompt Caching & Compaction

- **Threads:** Multiple named conversations per assistant stored locally in the encrypted Vault (resume, rename, delete).
- **Deterministic Tool Snapshot:** Attached tool definitions are sorted alphabetically and persisted so resuming a conversation sends the exact same prefix, maximizing cache hits.
- **Anthropic Prompt Caching:** Automatically attaches `cache_control: {"type": "ephemeral"}` to (1) the last tool definition, (2) the system prompt block, and (3) the penultimate conversation message.
- **Compaction:** On-demand context compaction summarizes older turns while keeping recent messages intact.
