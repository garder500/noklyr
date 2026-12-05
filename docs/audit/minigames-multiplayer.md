# Noklyr Mini-Games — Local Multiplayer Extension
Design audit, read-only. Scope: `apps/mobile` (Flutter, Android-first). Date: 2026-12-05. All `path:line`
references are against commit `2b6ee48`.

## 0. Recommendation
**Build the "on-demand game server" as an embedded WebSocket server on the host phone, joined by QR over the
existing Wi-Fi LAN. Do not use Bluetooth as a game transport.**

- **Transport:** host runs `shelf` + `shelf_web_socket` on a `dart:io` `HttpServer` (pure Dart, no plugin, binds
  `0.0.0.0`, ephemeral port). Guests use the browser-native `WebSocket` API from inside their own game WebView —
  no per-message Dart↔Kotlin↔JS hop.
- **Pairing:** host renders `noklyr://join?v=1&h=<ip>&p=<port>&r=<code>&t=<token>` with the QR generator the app
  **already ships** (`MlKitToolsService.generateQrPng`, `lib/data/services/mlkit_tools_service.dart:155`); the
  guest scans it with the already-shipped ML Kit scanner (`scanBarcodeFromFile`, `:117`). Zero new QR deps.
- **Discovery:** Android NSD/mDNS (`nsd` 5.0.1) in M2, convenience only — guest Wi-Fi often blocks multicast, so QR stays primary.
- **Bluetooth:** pairing assist only, M3. A BLE advertisement (20–31 B) carries `roomCode`; one GATT
  characteristic (~120 B) hands over `ssid/psk/ip/port/token`. Game state never crosses Bluetooth (§2.1).
- **Router-free play:** Android **LocalOnlyHotspot** (`WifiManager.startLocalOnlyHotspot`, API 26+), not Wi-Fi
  Direct: platform API, 192.168.43.x network, and it removes the "guest Wi-Fi blocks peer traffic" failure mode.
- **Cost:** M1 ≈ 8–10 dev-days, M2 ≈ 8–12, M3 ≈ 10–15 (Bluetooth is the risky one). M1 adds **zero** new direct
  dependencies.

## 1. Current state
### 1.1 Storage and lifecycle
| Step | Where | Notes |
|---|---|---|
| Table | `lib/data/services/noklyr_database.dart:305-319` | `mini_games(id,title,description,category,htmlCode,highScore,stateJson,createdBy,…)`. **No multiplayer field.** |
| Schema | `noklyr_database.dart:372` | `schemaVersion == 17`; table created in migration `from < 10` (`:439-441`) |
| CRUD | `lib/data/repositories/mini_games_repository.dart:49-80`, `:82-98`, `:100-121` | HTML is one `TEXT` column; state is an opaque JSON string |
| Generate | `lib/data/minigames/mini_game_generator_service.dart:101-191` | One LLM call (`maxTokens: 4096`, `:144`), validator, optional 1-pass Top Score repair (`:158-184`) |
| Validate | `lib/data/minigames/mini_game_validator.dart:71-107` | Injects viewport/touch CSS, warns on CDN (`:90-95`), hard-requires `saveScore(` (`:97-99`) |
| List / play | `lib/ui/features/minitools/views/mini_games_view.dart:191-230` | generate → `createGame` → push `MiniGamePlayerView` |
| Inject | `lib/data/minigames/mini_game_ai_bridge.dart:262-415` | theme CSS vars (`:274-288`) + `<script data-noklyr-bridge>` (`:290-405`) after `<head>` (`:409-414`) |
| Load | `lib/ui/features/minitools/views/mini_game_player_view.dart:169-179` | `loadHtmlString(injected)` with **no baseUrl** → document origin is opaque (`null`) |

### 1.2 JS surface today
- Globals `NOKLYR_HIGH_SCORE`, `NOKLYR_INITIAL_STATE`, `NOKLYR_THEME` (`mini_game_ai_bridge.dart:293-295`).
- `window.GameAI.ask / askJson / status / onLoadingChange` (`:356-370`), budgeted and rate-limited in Dart
  (`:133-160`), always resolving to a `fallback` so games stay playable offline.
- `window.NoklyrGame.saveScore / reportScore / getHighScore / resetHighScore / saveState / loadState / haptic`
  (`:372-403`).
- Exactly two JS channels: **`NoklyrGameBridge`**, **`NoklyrGameAiBridge`** (`mini_game_player_view.dart:65-76`), inbound
  JSON dispatched by `action` (`:108-134`); Dart→JS is `runJavaScript` on a global callback (`:302-312`, `:321-326`).

### 1.3 What is missing
1. **No networking.** `HttpServer|ServerSocket` appears nowhere in `lib/` (only `InternetAddress.tryParse`,
   `ssh_service.dart:250`). Every dep in `apps/mobile/pubspec.yaml:30-55` is client-side; `shelf` (1.4.3),
   `shelf_web_socket` (3.0.0) and `web_socket_channel` (3.0.3) exist only transitively (`pubspec.lock:816`,
   `:824`, `:981`) — usable, but must be promoted to direct.
2. **No shared state, lobby, identity or session.** `stateJson` is per-device and private
   (`mini_games_repository.dart:118-121`); no second-player concept exists in the model
   (`lib/domain/models/noklyr_models.dart:1332-1356`).
3. **The bridge is request/response.** `NoklyrGameBridge` is one-way JS→Dart; pushing 10–20 msgs/s through
   `runJavaScript` serializes on the platform channel ⇒ **game traffic must bypass the bridge** and use a direct
   `WebSocket` from the game's own JS.
4. **Host cannot serve with the screen off.** `AgentForegroundService` exists (`kotlin/.../AgentForegroundService.kt:24`)
   but is `dataSync` (`AndroidManifest.xml:85-88`), capped at 6 h/24 h on Android 15+.
5. **No cleartext policy.** `AndroidManifest.xml:21-24` declares neither `networkSecurityConfig` nor
   `usesCleartextTraffic`; at `targetSdk` 36 (`FlutterExtension.kt:34`) **all `ws://` traffic is blocked** — the #1
   thing that will silently break M1 (§5.2).

## 2. Transport options, judged
| Option | Android? | Bandwidth / latency | Effort | Verdict |
|---|---|---|---|---|
| **Wi-Fi LAN + WS server on host** | Yes, no plugin | 2–20 ms RTT, Mbit/s | Low | **Primary** |
| UDP broadcast / NSD discovery | Yes (`RawDatagramSocket`, `NsdManager`) | n/a | Low | M2 convenience |
| **LocalOnlyHotspot** (platform, API 26+) | Yes | LAN-equivalent | Medium | **M2 router-free** |
| Wi-Fi Direct (P2P) | Plugin only | LAN-equivalent | Med-high | M3 optional |
| **BLE (GATT)** | Yes | ~20–120 KB/s, 30–50 ms interval, ~7 links | High | **Pairing only** |
| Classic BT RFCOMM/SPP | Technically | ~100–200 kbit/s | High | Reject (§2.1) |
| BT PAN (NAP / BT tethering) | **No** | — | — | Impossible for 3rd-party apps |

### 2.1 Why Bluetooth cannot be the transport
- **PAN hosting is not an app API.** Android exposes no way to become a Bluetooth NAP; `BluetoothPan` is `@hide`
  and client-role only, and BT tethering is a Settings/system feature gated on `BLUETOOTH_PRIVILEGED`. An app can
  join a PAN, never create one.
- **BLE is the wrong shape.** A server fans out 10–20 msgs/s to N players; BLE gives one GATT link per client,
  20–244 B writes, 30–50 ms connection intervals, ~7 simultaneous links, and no IP network at all — a WebView
  `WebSocket` cannot exist on it. Every message would also become a Kotlin→Dart→JS hop through the least reliable
  radio stack on the platform (OEM scan throttles, supervision timeouts).
- **RFCOMM would work, but costs too much.** SPP is full-duplex at ~100–200 kbit/s and a host accepts several
  channels (piconet, ≤7 slaves) — enough for turn-based. But it needs `flutter_bluetooth_serial` (**0.4.0, last
  published 2021-08, unmaintained**), manual system pairing per device, user-enabled discoverability, is
  iOS-impossible, and still needs a Dart-side re-bridge because the WebView has no socket API. A second, worse
  transport for the same protocol.
- **What Bluetooth is good for:** the rendezvous. 20–31 B of advertisement carries `serviceUuid + roomCode +
  port + shortToken`, so a guest sees "Partie de Léa · K7Q2" without a camera; one GATT read then hands over Wi-Fi
  credentials. That is M3's scope: a handshake, not a pipe.

QR-over-Wi-Fi wins M1 because the game WebView runs `JavaScriptMode.unrestricted`
(`mini_game_player_view.dart:64`), so `WebSocket` is free; QR generation and scanning already exist; and the
project already has a QR pairing URI with a short-lived token to imitate (`docs/security-sync-protocol.md:16-28`).
Failure is honest: if the network blocks peer traffic, the user is told so and plays solo.

## 3. Architecture
### 3.1 New files
```
lib/data/minigames/lan/{lan_protocol,lan_room,lan_game_server,lan_client,lan_discovery}.dart
lib/data/services/lan_host_service.dart                 # MethodChannel com.noklyr.app/lan_host
lib/ui/features/minitools/views/mini_game_lobby_view.dart
kotlin/.../{LanHostForegroundService,LanHostBridge}.kt  # connectedDevice FGS, LOHS, local IP
```

Server runs on the main isolate in M1 (≤8 players, ≤20 msgs/s); `shelf` and `dart:io` are pure Dart, so moving it
to `Isolate.spawn` later is mechanical.

### 3.2 Host-authoritative model
- The **host is the only writer** of authoritative state. Clients send `input`; the host validates, applies and
  broadcasts — killing cheating, desync and rollback in one decision, and matching "phone as server".
- **Turn-based** (quiz, cards, morpion, draw-and-guess): apply on receipt, broadcast a full snapshot, tolerant to
  ~1 s — this is what M1 must prove. **Real-time** (pong, tanks): host tick 20 Hz, broadcast 10 Hz, client
  interpolation, M3. **Determinism:** the host owns the RNG seed and ships it in `start`; clients never roll.

### 3.3 Protocol v1 (one JSON envelope per WS frame)
Envelope: `{ "v":1, "t":"input", "seq":12, "ts":1712, "from":"p2", "d":{ "dx":1 } }` — `seq` is per-sender
monotonic; the host drops stale frames.

| `t` | Dir | `d` |
|---|---|---|
| `hello` | C→H | `{name, ver, room, token, resume?}` |
| `welcome` | H→C | `{playerId, slot, players[], html?, state?, resumeToken, tickMs}` |
| `join` / `left` / `ready` | H↔all | `{player:{id,name,slot,ready}}` / `{ready:true}` |
| `start` / `state` | H→all | `{seed, rules?, state}` then `{state:{…}, seq}` full authoritative snapshot |
| `delta` | H→all | `{ops:[…], seq}` — real-time only (M3) |
| `input` | C→H | game-defined, ≤512 B, schema-validated |
| `event` / `score` | H↔all | `{kind,…}` toast/sound/round; `{playerId,score}` host-computed, never client-asserted |
| `sync` | C→H | `{sinceSeq}` → host replies `state` |
| `ping`/`pong`/`error`/`bye` | both | `{t0}` RTT badge; `{code, message}` |

Limits: 4 KB/frame, 30 msgs/s per client, 8 players, one room per host in M1. Never accept HTML or eval-able
strings from clients — the host is the only source of the document. The host ships the game HTML in `welcome`
(20–60 KB typical, one frame), so guests always run the exact build the host generated.

### 3.4 Latency budget
Wi-Fi RTT on one AP is 3–15 ms (+20–60 ms if 2.4 GHz is congested); a WS frame + JSON encode is < 1 ms; the
WebView handler plus one render frame is 4–16 ms on low-end devices; the real-time host tick is 50 ms.
**Turn-based** tolerates ≤ 400 ms perceived (under 1 s is still fine); **real-time** needs ≤ 120 ms RTT, above
which you interpolate and hide it.

### 3.5 Reconnect, host loss
Guest stores `{playerId, resumeToken}` in `localStorage` and retries every 1 s for 45 s with `hello{resume}`; the
host keeps the slot warm ("reconnexion…") and answers with `state`. Host close → room dies: **no host migration** —
full snapshots mean a client *could* re-host from its last state, but the IP changes and a new QR is needed, so
present it as "recommencer en tant qu'hôte", never as transparent migration. The host pauses on an empty room.

### 3.6 Security posture (offline, credential-free)
128-bit per-room `token` in the QR, required in `hello`, 5-minute join TTL then session token (same shape as
`docs/security-sync-protocol.md:24`). The 4-char code (`K7Q2`) is display-only, not auth. No accounts, no cloud,
no telemetry. Traffic is cleartext on the LAN by design: the payload is game state and there is no credential to
steal — do not reuse this channel for anything sensitive. Optional M2 hardening: `X25519` room key from the QR +
AEAD frames via `pinenacl` (already a dependency, `pubspec.yaml:50`).

## 4. Plugging into generation
### 4.1 Injection: `window.NoklyrNet`
Extend `MiniGameBridgeInjector.inject` (`mini_game_ai_bridge.dart:265-269`) with an optional `LanContext? net`
and emit a third `<script data-noklyr-net>` block beside the existing bridge:

```js
window.NoklyrNet = {
  available: true,               // false when no room → games MUST fall back to solo
  isHost: true, roomCode: 'K7Q2', localPlayerId: 'p1',
  players: [{ id:'p1', name:'Léa', slot:0, ready:true }],
  send: (type, data) => {},      // client→host, or host→all
  onMessage: (fn) => {},         // fn(type, data, fromId)
  onPlayerJoin: (fn) => {}, onPlayerLeave: (fn) => {}, onStatus: (fn) => {},
  start: (state) => {}           // host only
};
```

When unavailable the object still exists with no-ops and `players = [localPlayer]`, so generated code can call it
unguarded — but the prompt still demands an explicit solo path. URLs come from Dart: `ws://<ip>:<port>/ws?room=CODE`
(guest), `ws://127.0.0.1:<port>/ws` (host). Because the host page has an opaque origin the server must **not** enforce
an `Origin` allowlist (`shelf_web_socket` does not check by default — gate on the room token instead). M2 nicety:
serve the host page at `http://127.0.0.1:<port>/g/<code>` so both sides share one code path and a real origin.

### 4.2 Prompt additions (`mini_game_generator_service.dart`)
Add `bool multiplayer` to `buildGeneratePrompt` (`:37-72`) and append only when set:

```
MULTIPLAYER (LOCAL WI-FI) — only if the user asked for it:
- Use `window.NoklyrNet` only. Never open your own WebSocket.
- The HOST is authoritative: it owns state, RNG seed and scoring. Clients send inputs via
  `NoklyrNet.send('input', {...})` and render what arrives in `onMessage`.
- If `!window.NoklyrNet?.available`, the game MUST still be fully playable solo. Show "Solo"
  instead of a lobby. Never block gameplay on the network.
- Handle onPlayerJoin/onPlayerLeave (leaver forfeits or is replaced by AI) and show a lobby
  with names + ready states before starting. Turn-based only, max 8 players.
- Do not save a multi-player score via `NoklyrGame.saveScore`; send it to the host with
  `NoklyrNet.send('score', {score})` and persist only the local player's best.
```

Mirror it in `buildRemixPrompt` (`:76-97`) under "PRESERVE". Keep `maxTokens: 4096` (`:144`); multiplayer prompts
add ~300 tokens — if truncation appears, raise to 6144 rather than trimming the rules.

### 4.3 Validator and storage
`MiniGameValidator.validateAndRepair` (`:71-107`) gains two **warnings** (never hard-fail — rejecting a
generation is worse than a solo-only game): `net_unguarded` (uses `NoklyrNet` without an `available` check) and
`mp_missing_net` (multiplayer requested, no `NoklyrNet` at all → let the existing repair pass fix it).

**No schema change in M1.** `htmlCode` carries everything; capability is detected by scanning the HTML for
`NoklyrNet` when rendering the card ("Multijoueur local" badge). `maxPlayers`/`requiresLan` columns would be a
`schemaVersion: 18` migration (`noklyr_database.dart:372-380`) — cheap, but not needed to ship.

## 5. Android specifics
### 5.1 Foreground service — do not reuse `dataSync`
`AgentForegroundService` is `dataSync` (`AndroidManifest.xml:85-88`, `AgentForegroundService.kt:185`, `:223`), and
Android 15+ caps **all** of an app's `dataSync` services at 6 h/24 h before `onTimeout`. A game server on that
budget would die mid-session, and a long agent run would kill the room. Add a **new** `LanHostForegroundService`
with `foregroundServiceType="connectedDevice"` + `FOREGROUND_SERVICE_CONNECTED_DEVICE` — the prerequisite is
satisfied by declaring `CHANGE_WIFI_STATE` (normal permission, no prompt). Copy the lifecycle from
`AgentForegroundService.kt:56-68` and the `PARTIAL_WAKE_LOCK` pattern at `:246-255`, but with a 10-min lock renewed
by client traffic, plus a `WifiLock` (`WIFI_MODE_FULL_HIGH_PERF`) while ≥1 client is connected — otherwise Wi-Fi
power-save adds 100–300 ms of jitter.

### 5.2 Cleartext on LAN (M1 blocker)
Add `android/app/src/main/res/xml/network_security_config.xml` with `base-config cleartextTrafficPermitted="true"`
plus `domain-config` entries for `localhost` / `127.0.0.1`, referenced via `android:networkSecurityConfig` on
`<application>` (`AndroidManifest.xml:21`). It must be broad because NSC `<domain>` accepts hostnames and IP
literals but **not CIDR ranges** — arbitrary `192.168.x.y` peers cannot be whitelisted (`usesCleartextTraffic`
is the same effect, coarser). Loopback is *usually* trusted by Chromium, but
not guaranteed across OEM WebViews — configure it explicitly.

### 5.3 Permissions
| Permission | Why | When |
|---|---|---|
| `ACCESS_WIFI_STATE` | read SSID/IP, detect network change | M1 |
| `CHANGE_WIFI_STATE` | `WifiLock` + `connectedDevice` FGS prerequisite | M1 |
| `NEARBY_WIFI_DEVICES` (`neverForLocation`) | LocalOnlyHotspot on `targetSdk` 33+ | M2 |
| `ACCESS_LOCAL_NETWORK` | **Android 17 / `targetSdk` 37** runtime gate | on target bump |
| `BLUETOOTH_ADVERTISE`/`CONNECT`/`SCAN` | BLE beacon + GATT handshake | M3 |

Already present: `INTERNET` (`AndroidManifest.xml:2`), `FOREGROUND_SERVICE*` (`:5-7`), `POST_NOTIFICATIONS`
(`:3`), `CAMERA` (`:15`). Do **not** add `ACCESS_LOCAL_NETWORK` while `targetSdk` is 36 — Google's guidance is
explicit that apps targeting ≤36 must not declare it (it compiles today only because `compileSdk` is already 37,
`build.gradle.kts:12`).

**Android 17 cliff (plan now):** from `targetSdk` 37 local-network traffic is blocked by default — outgoing and
incoming TCP, UDP unicast/multicast/broadcast, and `.local` resolution — behind the `ACCESS_LOCAL_NETWORK` runtime
permission (in the `NEARBY_DEVICES` group, pre-granted if a Bluetooth permission was granted; Play-restricted to
"core functionality, pickers insufficient"). Two useful details: **WebViews inherit the host app's permission
state**, and `NsdManager` offers a system picker (`DiscoveryRequest.FLAG_SHOW_PICKER`) that grants one chosen
service without the broad permission. LAN multiplayer is a defensible core-functionality claim, but budget a Play declaration.

### 5.4 Reality checks
- **AP/client isolation** on guest Wi-Fi drops phone↔phone traffic silently. M1 must surface it ("Ce réseau bloque
  les connexions entre appareils — essayez un partage de connexion local"); M2's LocalOnlyHotspot fixes it.
- **Battery/thermal:** screen on + 20 Hz tick + WS ≈ 1.5–2.5 W, ~5–8 % per 30 min. Cap 8 players, 10 Hz broadcast,
  stop the server when the last client leaves or after 2 min idle. Bind port `0` (ephemeral) and advertise the real
  port in QR/NSD — never assume 8765 is free. **`minSdk` 26** (`build.gradle.kts:26`) covers LOHS, NSD and §7.

## 6. Phased plan
### M1 — embedded WS server + QR join + authoritative turn-based game (8–10 d)
`lan_protocol`, `lan_room`, `lan_game_server` (one room, ≤4 players), `NoklyrNet` injection, prompt + validator
changes, "Créer une partie / Rejoindre" in `mini_game_player_view`, QR via `generateQrPng`, join via
`scanBarcodeFromFile`, `LanHostForegroundService`, NSC, and **one hand-written** multiplayer template (quiz or
draw-and-guess) to prove the tick model before trusting the generator.

*Exit:* two physical phones on one AP finish 5 rounds; killing the guest's Wi-Fi and restoring it resumes the same
slot; a multiplayer game still plays solo when no host exists. *Risks:* NSC misconfiguration (log the WS close
code to the UI — silent failure is the default); opaque-origin WS rejection (do not enable `Origin` checks); the
LLM opening its own `WebSocket` (validator + repair).

### M2 — discovery, lobby, router-free (8–12 d)
NSD register/browse `_noklyr._tcp` behind a flag, UDP broadcast fallback, full lobby (names, ready, kick, order),
reconnect/resume with 45 s grace, `sync` resync, per-player scoreboard, LocalOnlyHotspot via `LanHostBridge` (QR
also carries `ssid/psk`), optional browser-guest page `http://<ip>:<port>/g/<code>` (any phone browser can play,
no install).

*Risks:* OEMs refusing LOHS (`ERROR_TETHERING_DISALLOWED` on carrier-locked devices) → fall back to "join an existing
Wi-Fi"; Android `NsdManager` is inconsistent across OEMs — hence QR-first.

### M3 — Bluetooth assist, Wi-Fi Direct, real-time (10–15 d)
BLE beacon (`flutter_blue_plus`: advertise room code, one GATT characteristic with `ssid/psk/ip/port/token`) so no
camera is needed; Wi-Fi Direct (`flutter_p2p_connection`) where LOHS is unavailable; then `delta` messages + client
interpolation for action games.

*Risks (highest):* BLE advertising unreadable on some OEMs without location; `flutter_blue_plus` 2.x API churn;
`flutter_p2p_connection` is Android-only and single-maintainer (last release 2025-08) — keep the protocol
transport-agnostic so Wi-Fi Direct can be dropped without touching game code.

## 7. Packages
| Need | Package | Latest | Kind | Status / note |
|---|---|---|---|---|
| WS server | `shelf` | 1.4.3 (2026-10) | pure Dart | maintained; **already transitive** (`pubspec.lock:816`) |
| WS handler | `shelf_web_socket` | 3.0.0 (2025-01) | pure Dart | maintained; API `webSocketHandler((ws, _) {})`; transitive (`:824`) |
| WS client (Dart/tests) | `web_socket_channel` | 3.0.3 (2025-04) | pure Dart | transitive (`:981`) |
| mDNS / NSD | `nsd` | 5.0.1 (2026-04) | Kotlin (`nsd_android`) | maintained, federated; `minSdk` 21 |
| mDNS alt | `bonsoir` | 7.1.6 (2026-10) | Kotlin | maintained; heavier, more OEM quirks |
| UDP + local IP | `dart:io` (`RawDatagramSocket`, `NetworkInterface.list`) | SDK | pure Dart | no dep; prefer over `network_info_plus` 8.2.2 (SSID only) |
| QR render | `generateQrPng` (`mlkit_tools_service.dart:155`) | — | Kotlin/ZXing | **already shipped**; `qr` 4.0.1 / `pretty_qr_code` 3.6.0 only for pure-Dart rendering |
| QR scan | `scanBarcodeFromFile` (`:117`), ML Kit `barcode-scanning:17.3.0` (`build.gradle.kts:65`) | — | Kotlin | **already shipped** (photo-based); `mobile_scanner` 7.5.0 only for live preview, duplicates CameraX/ML Kit |
| Runtime perms | `permission_handler` | 13.0.2 (2026-09) | Kotlin | exposes `Permission.accessLocalNetwork`; or extend `ActivityCompat.requestPermissions` as in `MainActivity.kt:394-525` |
| BLE beacon (M3) | `flutter_blue_plus` | 2.3.16 (2026-11) | Kotlin | maintained; API churn between majors |
| Wi-Fi Direct (M3) | `flutter_p2p_connection` | 3.0.3 (2025-08) | Kotlin, Android-only | works (group owner + BLE credential share); single maintainer |
| ~~Classic SPP~~ | ~~`flutter_bluetooth_serial`~~ | 0.4.0 (2021) | Kotlin | **unmaintained — do not use** |

Net new direct dependencies for M1: **zero** (`shelf`/`shelf_web_socket` promoted from transitive; QR and
permission plumbing already ship). That is the strongest argument for this design. Non-goals: no internet relay,
accounts, matchmaking, anti-cheat beyond host authority, iOS, spectators or host migration — multiplayer is a
*mode of a game*, never a requirement, and every generated game stays playable solo.
