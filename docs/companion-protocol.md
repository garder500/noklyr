# Noklyr Companion — protocole v1

Le compagnon est un binaire local qui expose les dossiers d'un PC au téléphone.
Il n'expose **jamais** de shell libre, seulement ce qui est déclaré dans sa config.

## Transports (même API sur les deux)

| Transport | Statut | Adresse vue du téléphone |
|---|---|---|
| LAN / Tailscale | v1 | `http://<ip-ou-nom>:8765` |
| USB, accessory mode (AOA) | v2 | `http://127.0.0.1:8765` |

## Découverte — `GET /health` (sans authentification)

```json
{ "name": "noklyr-companion", "version": "0.1.0", "protocol": 1,
  "os": "linux", "arch": "x86_64", "hostname": "jeremy-pc", "projects": 3 }
```

Ne contient **aucun chemin, aucun token**. Sert uniquement à dire « un PC est là ».

## Authentification

Toutes les routes `/v1/*` exigent :

```
Authorization: Bearer <token>
```

Token : 32 caractères hexadécimaux, généré au premier lancement, stocké en `0600`
dans `$XDG_CONFIG_HOME/noklyr/companion.token` (défaut `~/.config/noklyr/`),
`%APPDATA%\noklyr\companion.token` sous Windows. Comparaison à temps constant.

## Appairage

`noklyr-companion pair` affiche un QR et une ligne de texte :

```
noklyr://pair?h=192.168.1.50&p=8765&t=<token>&n=jeremy-pc&os=linux
```

`pair --json` renvoie `{"url": "...", "host": "...", "port": 8765, "token": "...", "hostname": "...", "os": "..."}`.

## Routes

### `GET /v1/projects`

```json
{ "projects": [ { "id": "3f9a1c2b", "name": "noklyr",
                  "path": "/home/jeremy/Code/noklyr",
                  "read": true, "write": false, "exec": true } ] }
```

`id` = 8 premiers hex de sha256(chemin canonique). Stable entre les lancements.

### `GET /v1/projects/{id}/tree?path=.&depth=2`

`depth` ∈ 1..3 (défaut 1). Chemins relatifs au projet, séparateur `/`.

```json
{ "path": ".", "entries": [
  { "name": "apps", "kind": "dir" },
  { "name": "README.md", "kind": "file", "size": 1234, "modified": "2026-12-05T02:00:00Z" } ] }
```

Entrées triées : dossiers d'abord, puis alphabétique. `.git`, `node_modules`,
`target`, `.dart_tool`, `build` masqués par défaut (`&hidden=1` pour les voir).

### `GET /v1/projects/{id}/file?path=README.md&max_bytes=65536`

`max_bytes` ∈ 1..1048576 (défaut 65536).

```json
{ "path": "README.md", "size": 1234, "truncated": false,
  "encoding": "utf-8", "content": "..." }
```

Binaire ou non-UTF-8 → `"encoding": "base64"`. Au-delà de `max_bytes` :
`truncated: true` et contenu coupé sur une frontière de caractère.

### `PUT /v1/projects/{id}/file?path=notes/todo.md`

Corps : `{ "content": "...", "encoding": "utf-8" | "base64" }`
Réponse : `{ "path": "notes/todo.md", "size": 42 }`
`403 forbidden` si le projet est en lecture seule. Crée les dossiers parents.
Écriture atomique (fichier temporaire + rename) ; refuse d'écraser un dossier.

### `POST /v1/projects/{id}/exec`

Corps : `{ "argv": ["git", "status", "--short"], "timeout_ms": 15000 }`

```json
{ "code": 0, "stdout": "...", "stderr": "...", "truncated": false }
```

* `argv[0]` doit figurer dans `allow` du projet, sinon `400 binary_not_allowed`.
* Pas de shell : `argv` est passé tel quel à `Command`. Jamais de `sh -c`.
* `timeout_ms` ∈ 100..120000 (défaut 15000) ; dépassement → `code: -1`, `timed_out: true`.
* `cwd` = racine du projet. Sortie plafonnée à 128 Kio par flux (`truncated: true`).
* `403 forbidden` si `exec = false`.

## Erreurs

Toujours ce format, jamais de HTML :

```json
{ "error": { "code": "forbidden", "message": "projet en lecture seule" } }
```

`400 bad_request` · `401 unauthorized` · `403 forbidden` · `404 not_found`
`405 method_not_allowed` · `413 too_large` · `500 internal`

## Sécurité des chemins

Pour **toute** opération fichier :
1. rejeter les chemins absolus et tout segment `..` ;
2. canonicaliser (`std::fs::canonicalize`) la cible **et** la racine ;
3. exiger `target.starts_with(root)` — un symlink qui sort du projet est refusé ;
4. pour une écriture, canonicaliser le **parent** quand le fichier n'existe pas.

## Configuration — `~/.config/noklyr/companion.toml`

```toml
bind = "0.0.0.0"
port = 8765

[[projects]]
name = "noklyr"
path = "/home/jeremy/Code/noklyr"
write = false
exec = true
allow = ["git", "ls", "rg", "cargo", "flutter"]
```

CLI :

```
noklyr-companion                 # démarre le serveur (lit la config)
noklyr-companion --config <f>    # autre fichier de config
noklyr-companion pair [--json]   # imprime le QR + l'URL d'appairage
noklyr-companion add-project <path> [--name N] [--write] [--exec] [--allow git,rg]
noklyr-companion list            # projets + état du serveur
```

Défauts sûr : sans `--write`, le projet est en lecture seule ; sans `--exec`,
aucune commande n'est autorisée.
