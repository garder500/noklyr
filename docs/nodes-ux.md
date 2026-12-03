# Noklyr — Nodes Feature UX Specification (v0.1 → v0.2)

## 1. Nodes List (`NodesView`)

- **Header:** Title `Nodes`, subtitle with host count & VPN state, `+ Node` button, and pull-to-refresh (TCP reachability + latency check on SSH port with short timeout).
- **Search & Tag Filters:** Compact search input + horizontal filter pills (`All`, `Prod`, `Homelab`, `Tailscale`, custom tags).
- **Pinned Active Sessions:** Whenever 1+ SSH terminals are open in the background, a compact `Active Sessions` strip appears at the top of the list so the user can jump back into any live PTY in 1 tap (or close it).
- **Node Card:**
  - Tap card body → opens **Node Cockpit (`NodeDetailView`)**.
  - Tap right-side `>_` icon button → opens **SSH Terminal (`SshTerminalView`)** directly in 1 tap.
  - Displays: online indicator, label, `user@host`, latency (`14ms`), auth badge (`Ed25519`), and subtle `MCP` badge if `share_with_mcp = true`.

---

## 2. Node Cockpit (`NodeDetailView`)

- **Primary Action:** Full-width `Open Terminal` button + `Refresh` trigger.
- **Agentless Server Metrics:** Single lightweight SSH probe (`uptime`, `free`, `df -h /`) fetched on open / refresh — zero daemon required on the server. Displayed in a clean 2×2 monochrome grid (`Uptime`, `Load`, `RAM`, `Disk /`).
- **Quick Snippets (One-Shot Execution):**
  - Combines global snippets + node-specific snippets.
  - Tapping a safe snippet executes it via SSH exec (no PTY needed) and displays a compact monospace output panel (`exit 0`, stdout/stderr, Copy button).
  - Snippets flagged `confirm_before_run` (e.g., `systemctl restart`, `reboot`) require an explicit inline confirmation before execution.
- **Agent Access (MCP — v0.2):**
  - `share_with_mcp` opt-in switch (off by default).
  - When enabled, per-tool policy selectors (`AUTO` / `CONFIRM` / `DENY`) for `ssh.exec_readonly` and `ssh.exec`.
- **SSH Security & Host Key (TOFU):**
  - Displays bound Vault key (`id_ed25519_noklyr`) and verified SHA-256 host key fingerprint.

---

## 3. Mobile SSH Terminal (`SshTerminalView`)

- **Multi-Session Switcher:** Top tab strip showing all open SSH sessions; closing the view keeps sessions alive in the background (accessible from `Active Sessions` on the `Nodes` tab) until explicitly closed (`×`).
- **Pinch-to-Zoom Font Size:** Smooth monospace font scaling (`10pt`–`20pt`).
- **Sticky Mobile Accessory Bar (above keyboard):** `Esc`, `Tab`, toggleable `Ctrl`, `↑`, `↓`, `←`, `→`, `|`, `/`, `~`, plus a `Snippets` drawer button that injects commands directly into the active PTY.

---

## 4. Add / Import Node & TOFU Verification

- **Quick Import Parser:** Paste a raw `ssh user@host -p 2222` command or a `~/.ssh/config` `Host` block to auto-fill Label, Host, Port, and Username.
- **Auth Setup:** Pick an existing key from Vault, generate a new Ed25519 keypair in 1 tap (with `Copy Public Key`), or use password auth.
- **TOFU Host Key Gate:**
  - First connection: displays host key type & SHA-256 fingerprint for explicit trust.
  - Fingerprint mismatch on subsequent connections: **blocking security alert** preventing connection until the user explicitly inspects/resets the known host entry.
