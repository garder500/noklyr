# Contrat du relais public (`noklyr-relay`)

Service **optionnel** : il permet à un ami **à distance** de rejoindre une partie de Mini-Tool
depuis un simple navigateur. Les trois modes locaux (Wi-Fi partagé, hotspot du téléphone,
Wi-Fi Direct) **ne l'appellent jamais** et fonctionnent hors connexion — le relais est un 4ᵉ
mode, choisi explicitement.

```
téléphone (hôte)  ──HTTPS sortant──▶  noklyr-relay  ◀──HTTPS──  navigateur de l'ami
```

L'hôte n'ouvre **aucun port** et n'a **aucune** adresse publique : il se connecte en sortant.
Le relais termine le TLS en amont (nginx/Caddy) et ne parle que HTTP en loopback.

## Modèle de sécurité

- État **100 % en mémoire** : aucune base, aucun fichier écrit. Un redémarrage vide tout.
- Deux jetons par salle : `hostToken` (32 hex, hôte seul) et `guestToken` (16 hex, à mettre dans
  l'URL/QR). La page **n'est jamais** servie sans le bon `guestToken`.
- Le champ `from` d'un message est **réécrit par le serveur** : un client ne peut pas usurper
  l'identité d'un pair.
- Aucune donnée personnelle stockée, aucun compte, aucun cookie.

## Endpoints

| Méthode | Chemin | Rôle |
|---|---|---|
| `GET` | `/health` | `200 {"ok":true}` — sans auth, sans information interne |
| `POST` | `/v1/rooms` | crée une salle |
| `PUT` | `/v1/rooms/{id}/page` | publie la page HTML du jeu (hôte seul) |
| `GET` | `/r/{id}?t=<guestToken>` | sert la page aux invités |
| `GET` | `/v1/rooms/{id}/ws` | WebSocket du jeu (`?t=` invité, `?ht=` hôte) |

Erreurs, toujours de la forme `{"error":{"code":"…","message":"…"}}`.

### `POST /v1/rooms`

```json
{ "hostName": "Jeremy", "gameId": "duel-reaction" }
```

→ `201`

```json
{
  "roomId": "ABC123",
  "hostToken": "…32 hex…",
  "guestToken": "…16 hex…",
  "joinUrl": "https://relay.example/r/ABC123?t=<guestToken>"
}
```

- `roomId` : 6 caractères `A-Z0-9` **lisibles** (sans `I`, `O`, `0`, `1`).
- `joinUrl` est construite depuis `X-Forwarded-Proto`/`X-Forwarded-Host` (proxy) sinon depuis
  `RELAY_PUBLIC_BASE_URL`.
- `429 rate_limited` au-delà de `RELAY_CREATIONS_PER_MINUTE` (5) créations/minute/IP.
- `503 room_capacity` quand `RELAY_MAX_ROOMS` est atteint.

### `PUT /v1/rooms/{id}/page`

`Authorization: Bearer <hostToken>`, `Content-Type: text/html; charset=utf-8`, corps ≤ 512 Kio.

- `204` publié · `403 room_forbidden` (mauvais jeton) · `404 room_not_found` ·
  `413 payload_too_large`.

### `GET /r/{id}?t=<guestToken>`

- `200 text/html` avec `Cache-Control: no-store`, `X-Frame-Options: DENY`,
  `Referrer-Policy: no-referrer` et une CSP stricte.
- `403 room_forbidden` (jeton absent/faux — **le corps ne contient jamais la page**),
  `404 room_not_found`, `503 room_not_ready` (page pas encore publiée).

### `GET /v1/rooms/{id}/ws?t=|ht=`

Un navigateur ne peut pas envoyer d'en-tête personnalisé : l'authentification passe par la
query (`?t=` invité, `?ht=` hôte). Mauvais jeton → close **1008 `peer_refused`**.
Trame > `RELAY_MAX_FRAME_BYTES` (64 Kio) → close **1009 `message_too_large`**.

Protocole **identique** aux transports locaux :

```
client → serveur  {"t":"hello","name":"Bob","game":"<id>"}
serveur → client  {"t":"welcome","id":"g1"}
serveur → clients  {"t":"players","players":[{"id":"host","name":"…","host":true},…]} // l'hôte est en tête comme sur le LAN
client → serveur  {"t":"msg","from":"g1","payload":{…},"to":"g2"?}
serveur → clients {"t":"msg","from":"<id réécrit>","payload":{…}}
serveur → invités {"t":"bye","reason":"host_left"}               // puis close 1000
```

## Cycle de vie

- Salle supprimée `RELAY_HOST_GRACE_SECS` (30 s) après la déconnexion de l'hôte — un
  rechargement de page de l'hôte ne tue pas la partie.
- Toute salle inactive est balayée par un reaper (TTL 2 h).
- `RELAY_MAX_GUESTS` (8) invités par salle → `room_full` en 1008.

## Configuration (`RELAY_*`)

| Variable | Défaut | Effet |
|---|---|---|
| `RELAY_BIND` | `127.0.0.1:8099` | adresse d'écoute (`hôte` ou `hôte:port`) |
| `RELAY_PORT` | — | gagne sur le port de `RELAY_BIND` |
| `RELAY_PUBLIC_BASE_URL` | `http://127.0.0.1:8099` | base des `joinUrl` hors proxy |
| `RELAY_MAX_ROOMS` | `20` | salles simultanées |
| `RELAY_MAX_GUESTS` | `8` | invités par salle |
| `RELAY_CREATIONS_PER_MINUTE` | `5` | limite anti-abus par IP |
| `RELAY_MAX_PAGE_BYTES` | `524288` | taille de la page publiée |
| `RELAY_MAX_FRAME_BYTES` | `65536` | taille d'une trame WebSocket |
| `RELAY_HOST_GRACE_SECS` | `30` | sursis après déconnexion de l'hôte |

Un valeur invalide **arrête le démarrage** avec un message explicite (pas de repli silencieux).

## Déploiement

Voir `server/noklyr-relay/deploy/README.md` : un binaire, une unité systemd, un bloc nginx.
Aucun orchestrateur, aucune base à provisionner.
