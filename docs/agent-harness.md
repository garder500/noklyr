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

## 2. Code Mode vs. Classic Tool Calling (Remote Assistants)

Remote assistants (**Anthropic** and **OpenAI-compatible**) default to **Code Mode** (toggleable per assistant between `Code` and `Classic` in the composer and assistant setup):

- **Fixed 2-Tool API:** Instead of sending 40+ tool schemas on every turn, the model sees only `execute_code` and `search_tools` (sorted alphabetically so Anthropic Prompt Caching Breakpoint #1 stays 100% static).
- **Enriched Namespace Index & On-Demand TypeScript Signatures:** The system prompt appends a deterministic index (`CodeModeCatalog.buildNamespaceIndex`) listing built-in `noklyr.*` tools with compact method/parameter signatures (required params and `optional?`, up to 4 params shown) and `mcp.<server>` tool names (`<= 20` inline, otherwise discoverable via `search_tools`). `search_tools` ranks matching tools via BM25/namespace and returns TypeScript declarations.
- **Hardened Ephemeral Android WebView V8 Sandbox:** `execute_code` runs async ES2023 JavaScript in a fresh headless WebView (`WebViewBridge.kt`). `shouldInterceptRequest` permits only main-frame `data:`, `about:`, and `https://noklyr.local/` loads while blocking subresources and external URLs (`403 Forbidden`); direct `fetch`, `XMLHttpRequest`, `WebSocket`, `EventSource`, and `sendBeacon` are disabled, and JS console/uncaught errors are forwarded cleanly. All SDK calls bridge back to `LocalToolsRegistry` (`auto`-parsing JSON results).
- **Live Policy Guardrails & Guarded Limits:** Max 25 sub-calls per script, 30 s active timeout (`PausableExecutionTimer`, paused automatically during human approval), and 16 KB (`16384` char) output cap with head+tail truncation.
- **On-Device Local Models (Gemma / Qwen / LiteRT):** Continue using the dedicated single meta-tool `run_tool` + BM25 router tailored for 2k-token mobile contexts.

### Built-in Tool Namespaces (Executed Directly on Device)

- **SSH (`noklyr.ssh`):** `listNodes`, `probeMetrics`, `execReadonly`, `exec`, `runSnippet`, `addNode`, `addSnippet`.
- **S3 (`noklyr.s3`):** `listBuckets`, `list`, `readText`, `writeText`, `patchText`, `delete`, `presignUrl`, `addBucket`.
- **Encrypted Local Memory (`noklyr.memory`):** `list`, `get`, `set` (stored in the local encrypted Drift/SQLCipher Vault).
- **Automations, Cockpit, GitHub/APIs, Web/Translate, Scripts, Mini-Games & Custom Dynamic Tools:** `noklyr.automations.*`, `noklyr.cockpit.*`, `noklyr.github.*`, `noklyr.api.*`, `noklyr.web.*`, `noklyr.scripts.*` (`sh`/`ssh` only in Code Mode), `noklyr.minigames.*`, `noklyr.custom.*`.
- **External MCP (`mcp.<server>.*`):** Connected directly from the phone via **Streamable HTTP MCP** (`POST` JSON-RPC 2.0 `initialize`, `tools/list`, `tools/call`) with encrypted auth headers and locally cached tool schemas.

---

## 3. Execution Modes & Headless Loop (`HarnessEngine`)

The agent loop runs in the headless `HarnessEngine` (`apps/mobile/lib/data/harness/harness_engine.dart`) with step-by-step Drift persistence so approvals survive app restarts and `Stop` always cancels cleanly. Switchable directly in the chat header/composer:

- **`Policy` (Default):** Enforces granular `AUTO` / `CONFIRM` / `DENY` policies per node, bucket, connector, and MCP server. Inside `execute_code`, any `CONFIRM` call suspends the JS Promise in real time, pauses the 30 s timeout, and displays an inline approval card with the resolved tool + arguments.
- **`Ask`:** Requires explicit `Approve` / `Deny` confirmation before every top-level tool call or `execute_code` script (still enforcing explicit `DENY` rules on sub-calls).
- **`Auto`:** Executes tools automatically across multi-step turns (up to `maxSteps`, default 8, with an immediate `Stop` button), while still respecting explicit `DENY` rules.
- **Truncation Guard:** Tool calls truncated by `max_tokens` / `length` are never executed and receive an explicit retry error.

---

## 4. Context Window & Rich Markdown Rendering

- **Context Window & `/models` Auto-Detection (`ContextMeter`):** Default context window is **1M** (`1,000,000`) for `deepseek`, `gemini`, and `gpt-4.1` families (`400k` for `gpt-5`, `200k` for `claude`/`o3`/`o4`, `128k` default remote fallback, `2048` on-device). Model pickers query `/models` (`AgentClientService.fetchModelsInfo`) to auto-detect context lengths when reported, and the Context bottom sheet provides manual override plus quick preset chips (`Auto`, `64k`, `128k`, `200k`, `256k`, `512k`, `1M`, `2M` for remote; `Auto`, `2k`, `4k`, `8k` for local).
- **GFM Markdown Renderer (`EditorialMarkdown`):** Assistant prose and compaction summaries render full GitHub Flavored Markdown using `package:markdown` styled for Noklyr's monochrome theme — headings, nested/ordered/unordered/task lists, horizontally scrollable GFM tables, blockquotes, fenced code blocks with copy button, clickable links, and inline formatting.

---

## 5. Cache-Friendly Runtime Context (`RuntimeContextBuilder`)

Before remote (`Anthropic` and `OpenAI-compatible`) harness turns, `RuntimeContextBuilder` appends a deterministic `## Runtime Context` block to the system prompt (omitted for `localOnDevice` and `remoteGateway`):

- **Temporal & Locale Anchors:** Day-granularity date (`YYYY-MM-DD (Weekday)`, never `HH:MM:SS` so Prompt Caches stay hot across turns), timezone offset, OS/client locale, mobile GFM formatting hint, assistant label/model/tool-mode/policy summary, and active `ResponseStyle` directive.
- **Secret-Free Inventory:** Alphabetically sorted SSH node labels/tags, S3 profile labels/providers/buckets, enabled external MCP server labels (plus surfaced `mcpIssues`), API connector labels/presets, active automation count, and clipped local memory entries (capped at `12` items / `1200` chars). Credentials, hosts, keys, URLs, and passwords are never emitted.

---

## 6. Two-Stage Auto-Compaction & Vault Persistence

- **Threads & Prompt Caching:** Named conversations per assistant stored in SQLCipher Drift DB (**schema v16**: `v13` harness steps/reasoning/context window, `v14` `toolCallingMode`, `v15` `autoCompactEnabled`/`autoCompactThresholdPercent`, `v16` `responseStyle`/`compactionModel`). Anthropic requests attach `cache_control: {"type": "ephemeral"}` across 3 breakpoints (last tool definition, system block, penultimate message).
- **Per-Assistant Controls:** Each remote assistant exposes an auto-compaction toggle and a `10%–95%` threshold slider (default `80%`), plus an optional lighter `compactionModel` override in the Context sheet.
- **Two-Stage Compaction (`Compactor`):**
  1. **Stage 1 — Zero-LLM Observation Masking (`mode: 'mask'`):** Prunes bulky older `tool` / `search_tools` outputs before recent turns with a compact stub while keeping all user/assistant messages verbatim and avoiding unnecessary LLM calls or prefix churn.
  2. **Stage 2 — LLM Summary (or Overflow Retry):** Summarizes older turns cleanly across both multi-turn chats and heavy single-turn multi-step tool loops (or triggers automatically once when an API returns a context-overflow error), with live `RunStatus` ("Compacting context...") and SnackBar feedback on completion. Older messages always stay visible in the chat UI.

---

## 7. Token Save Suite

- **Structured Tool Output Compression (`ToolResultFormatter` / `AgentClientService.compactToolOutputForRemote`):** Unwraps MCP text envelopes, renders homogeneous JSON arrays of `>= 4` objects as compact pipe tables (preserving legacy 2-item golden formats), flattens smaller objects to `key: value`, strips ANSI escapes and resolves `\r` overwrites, deduplicates `>= 3` consecutive identical log lines (`(×N)`), and applies 60% head / 40% tail `headTailTruncate` up to `12000` chars.
- **Attachment Image Downscaling:** Image attachments (except GIF) are resized and JPEG-compressed natively via Android `com.noklyr.app/media` (`compressImage`, max dimension `1280px`, quality `82`) before base64 encoding.
- **Reasoning Stripping on Completed Turns:** DeepSeek/Kimi/Qwen/GLM `reasoning_content` (and `reasoning`) is preserved strictly during active multi-step tool turns (`i > lastUserIdx` or legacy) and stripped from earlier completed turns in OpenAI-compatible requests.
- **Per-Assistant Response Style (`ResponseStyle`):** `Concise` (default), `Normal`, or `Detailed` injected into runtime context.
- **Live Savings Visibility (`TokenSavingsReport`):** Context sheet displays estimated tokens saved via Prompt Cache hits, tool output compression, and Stage 1 observation masking.
