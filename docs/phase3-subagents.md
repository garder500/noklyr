# Noklyr Agent Harness — Phase 3 Specification: Sub-Agents & Delegation

> **Status:** Design agreed on 2026-12-04; ready for implementation in the next sprint.

## 1. Overview & Goals

Enable the primary assistant to delegate focused or parallel sub-tasks to isolated sub-agents without polluting the main conversation window. Only a compact returned summary enters the main model's context, while intermediate tool outputs and multi-step reasoning remain confined to the sub-agent run.

---

## 2. Hybrid Execution Engine (`SubagentRunner`)

A sub-agent can run in either of two modes, resolved deterministically from the delegation parameters:

1. **Ephemeral Sub-Agent (Default):**
   - Uses the parent assistant's endpoint (`baseUrl`, `kind`, `apiKey`) and inherits its tool configuration.
   - Supports an optional `subagentModel` override stored on `AgentEndpoint` (configured alongside `compactionModel` in the Context / Assistant Settings sheet; falls back to the parent endpoint's `model` when unset).
   - Runs in an isolated, ephemeral in-memory history (no thread clutter in the conversations list).
2. **Cross-Assistant Delegation (Optional `assistant` parameter):**
   - Resolves another configured `AgentEndpoint` by label or ID (e.g., an on-device Gemma assistant or a specialized remote assistant).
   - **Unsupported targets:** `AgentBackendKind.remoteGateway` assistants are rejected with an explicit error (not driven by `HarnessEngine`).
   - **On-device concurrency protection:** Delegations targeting `AgentBackendKind.localOnDevice` are serialized via an async mutex so at most one on-device model runs in RAM at a time.

---

## 3. Permission Profiles (`research` / `worker`)

Delegation enforces explicit capability separation:

- **`research` (Default):**
  - Strict read-only tool allowlist:
    - SSH: `noklyr_list_nodes`, `noklyr_ssh_probe_metrics`, `noklyr_ssh_exec_readonly`
    - S3: `noklyr_list_buckets`, `noklyr_s3_list`, `noklyr_s3_read_text`
    - GitHub: `noklyr_github_list_repos`, `noklyr_github_read_file`, `noklyr_github_ci_runs`
    - Web & Translation: `web_search`, `web_scrape`, `local_translate`
    - Encrypted Memory: `noklyr_memory_list`, `noklyr_memory_get`
    - Read-only listings: `noklyr_list_automations`, `noklyr_list_projects`, `noklyr_list_panels`, `noklyr_list_minigames`
    - Business API (`noklyr_business_api_fetch`): `GET` / `HEAD` methods only
    - External MCP (`mcp__*`): non-mutating tools whose configured policy is `auto`
  - **Zero writes and zero approval prompts:** no mutations, no scripts/exec, no live confirmation cards.
- **`worker` (Opt-in `role: 'worker'`):**
  - Inherits the parent or target assistant's enabled tool catalog (excluding delegation tools to preserve `depth = 1`) and evaluates the real policy engine.
  - Explicit `DENY` policies always block.
  - `CONFIRM` calls never silently escalate (never converts `Ask` to `Auto`); instead, they suspend and surface live inline approval cards inside the main chat via `ToolExecutionContext.requestApproval`.

---

## 4. API Surface & Parallelism

1. **Code Mode (Primary): `noklyr.agents.run({ task, role?, assistant?, maxSteps?, context? })`**
   - Exposed directly inside the `execute_code` JS SDK prelude while keeping the fixed 2-tool catalog (`execute_code`, `search_tools`) unchanged — preserving Anthropic Prompt Caching Breakpoint #1 byte-for-byte.
   - Enables JS fan-out (`Promise.all([noklyr.agents.run(...), ...])`), retries, and JS post-filtering/aggregation within **a single parent turn**.
   - While any sub-agent runs inside `execute_code`, the parent script's 30 s JS timer (`PausableExecutionTimer`) pauses cleanly (nested pause support), while each sub-agent enforces its own dedicated 90 s timeout (which likewise pauses during live user approval waits).
2. **Classic Mode: `delegate_task`**
   - Exposed as a native tool (`delegate_task`) when an assistant uses Classic tool calling.
   - Multiple `delegate_task` calls emitted in the same model batch execute concurrently inside `HarnessEngine._handleBatch` (up to the concurrency cap).

---

## 5. Guardrails & Cancellation

- **Max Depth:** `1` — sub-agents never receive `noklyr.agents.*` or `delegate_task` (prevents recursive spawn trees).
- **Concurrency Limit:** Max `3` concurrent sub-agents per parent run (semaphore / queue above 3).
- **Step Budget:** Default `maxSteps = 6`, hard-capped at `10` per sub-agent run.
- **Per-Subagent Timeout:** `90s` active execution time (paused during `CONFIRM` approval waits).
- **Bounded Return Payload:** Final summary returned to the caller is clipped/summarized within `~4000` characters (`headTailTruncate` / structured JSON `{ ok, summary, steps, toolCalls, tokens, durationMs, error? }`).
- **Immediate Cancellation:** Calling `HarnessEngine.stop()` cancels all active sub-agents immediately, tearing down their HTTP streams, WebViews (if any), and pending live approval cards.

---

## 6. UI, Vault Persistence & Token Accounting (Drift v17)

- **Schema Migration (v16 → v17):**
  - Add `subagentModel` (nullable `TextColumn`) to `AgentEndpointsTable`.
  - Add `SubagentRunsTable` (`subagent_runs`) linked to `conversationId` and `parentMessageId` (stores run id, profile, target assistant/model label, task prompt, status, serialized step/tool trace, summary, token counts, duration, timestamps) — kept out of the main conversations list.
- **UI Presentation:**
  - Compact live card (rendered inside `CodeExecutionCard` for Code Mode sub-calls and as a dedicated `SubagentRunCard` for Classic `delegate_task`) displaying live status indicator, role (`research` / `worker`), model/assistant badge, current step & active tool, elapsed duration, and token count.
  - Tapping a sub-agent card opens a bottom-sheet inspector showing every step, tool invocation/outcome trace, token breakdown, and full final summary.
- **Token Accounting Isolation:**
  - Sub-agent `inputTokens`, `outputTokens`, and `cacheReadTokens` accrue to the parent conversation's billing counters for accurate cost visibility.
  - Sub-agent prompt sizes **never** overwrite `AgentConversation.contextPromptTokens`: only the compact returned summary enters the parent model's context window.
