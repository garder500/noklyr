# Déploiement de `noklyr-relay`

`noklyr-relay` est un binaire Rust unique qui sert de relais public optionnel pour le 4ᵉ mode multijoueur (**À distance**).

- **100 % en mémoire** : aucune base de données, aucun fichier écrit sur disque, aucune donnée personnelle conservée.
- **Loopback uniquement** : le binaire écoute en HTTP sur `127.0.0.1:8099` ; TLS (`https://` / `wss://`) est terminé par le reverse proxy amont (nginx ou Caddy).
- **Contrat complet** : voir [`docs/relay-protocol.md`](../../../docs/relay-protocol.md).

---

## 1. Prérequis

- Serveur Linux avec `systemd` et `nginx` (ou `caddy`)
- Certificat TLS valide (Let's Encrypt / Certbot ou ACME intégré de Caddy)
- Toolchain Rust (`cargo`) si vous compilez sur la machine, sinon un binaire précompilé passé via `--binary`

---

## 2. Installation automatique (depuis l'app Noklyr) ou manuelle

### Via l'app Noklyr (mode port direct 8099)

Dans l'onglet **Multijoueur → À distance (relais)**, l'app propose les **Nodes SSH publics** configurés (en excluant les nœuds VPN/Mesh et locaux) et installe automatiquement `noklyr-relay` en 1 tap via SSH :

```bash
curl -fsSL https://github.com/garder500/noklyr/releases/download/relay-latest/install-relay.sh \
  | sudo bash -s -- --from-release --bind 0.0.0.0:8099 --public-url http://MON_SERVEUR:8099
```

Si votre serveur a un pare-feu actif (UFW/iptables/cloud), ouvrez le port `8099/tcp` :

```bash
sudo ufw allow 8099/tcp
```

### Depuis le dépôt (avec ou sans reverse-proxy)

```bash
# Aperçu sans modification
./server/noklyr-relay/deploy/install.sh --dry-run

# Compilation release + installation binaire + /etc/noklyr-relay/relay.env + systemd
sudo ./server/noklyr-relay/deploy/install.sh
```

Le script est **idempotent** :
- le binaire est remplacé atomiquement (`/usr/local/bin/noklyr-relay`, ou `~/.local/bin/noklyr-relay` sans root avec `--user-mode`) ;
- `/etc/noklyr-relay/relay.env` est créé depuis `.env.example` au premier passage, puis **préservé** lors des mises à jour (seules les options `--bind` / `--public-url` explicitement passées sont mises à jour) ;
- l'unité `/etc/systemd/system/noklyr-relay.service` est rechargée et le service redémarré.

Si vous compilez sur une autre machine (`cd server && cargo build --release --package noklyr-relay`) :

```bash
sudo ./server/noklyr-relay/deploy/install.sh --binary /chemin/vers/noklyr-relay
```

---

## 3. Configuration (`/etc/noklyr-relay/relay.env`)

Éditez `/etc/noklyr-relay/relay.env` (voir [`.env.example`](.env.example)), notamment le nom public :

```ini
RELAY_BIND=127.0.0.1:8099
RELAY_PUBLIC_BASE_URL=https://relay.exemple.fr
RELAY_MAX_ROOMS=20
RELAY_MAX_GUESTS=8
RELAY_CREATIONS_PER_MINUTE=5
RELAY_MAX_PAGE_BYTES=524288
RELAY_MAX_FRAME_BYTES=65536
RELAY_HOST_GRACE_SECS=30
RELAY_IDLE_TTL_SECS=7200
```

Puis rechargez le service :

```bash
sudo systemctl restart noklyr-relay
```

> Une variable `RELAY_*` invalide arrête immédiatement le démarrage avec un message explicite dans `journalctl`.

---

## 4. Reverse proxy nginx (TLS + WebSocket)

Points critiques côté nginx :
1. **`proxy_http_version 1.1` + `Upgrade` / `Connection`** pour `/v1/rooms/*/ws` (WebSocket).
2. **`client_max_body_size 1m`** pour accepter `PUT /v1/rooms/{id}/page` jusqu'à `512 Kio` (`RELAY_MAX_PAGE_BYTES`).
3. **`X-Forwarded-Proto`**, **`X-Forwarded-Host`** et **`X-Forwarded-For`** : permettent à `POST /v1/rooms` de construire `joinUrl` et d'appliquer le quota par IP réelle (`5 créations/min/IP`).
4. **`proxy_read_timeout 3600s` / `proxy_send_timeout 3600s`** pour ne pas couper une partie en WebSocket au bout de 60 s d'inactivité.

Exemple `/etc/nginx/sites-available/noklyr-relay.conf` :

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 80;
    listen [::]:80;
    server_name relay.exemple.fr;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name relay.exemple.fr;

    ssl_certificate     /etc/letsencrypt/live/relay.exemple.fr/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/relay.exemple.fr/privkey.pem;

    # Doit couvrir RELAY_MAX_PAGE_BYTES (512 Kio par défaut)
    client_max_body_size 1m;

    location / {
        proxy_pass http://127.0.0.1:8099;
        proxy_http_version 1.1;

        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;

        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;

        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_buffering off;
    }
}
```

Activation :

```bash
sudo ln -s /etc/nginx/sites-available/noklyr-relay.conf /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
```

### Alternative Caddy

```caddyfile
relay.exemple.fr {
    reverse_proxy 127.0.0.1:8099
}
```

Caddy gère automatiquement TLS, WebSocket, `X-Forwarded-Proto` et `X-Forwarded-For`.

---

## 5. Vérification et exploitation

```bash
# État systemd et mémoire consommée
sudo systemctl status noklyr-relay
sudo journalctl -u noklyr-relay -f

# Sonde locale et publique
curl -fsS http://127.0.0.1:8099/health
curl -fsS https://relay.exemple.fr/health
# Attendu : {"ok":true}
```

Durcissement systemd actif (`noklyr-relay.service`) :
- `DynamicUser=yes`, `ProtectSystem=strict`, `ProtectHome=yes`, `PrivateTmp=yes`, `PrivateDevices=yes`
- `NoNewPrivileges=yes`, `CapabilityBoundingSet=`, `MemoryDenyWriteExecute=yes`
- `MemoryMax=128M`, `TasksMax=128`, `RestrictAddressFamilies=AF_INET AF_INET6`

---

## 6. Désinstallation

```bash
sudo systemctl disable --now noklyr-relay
sudo rm -f /etc/systemd/system/noklyr-relay.service /usr/local/bin/noklyr-relay
sudo rm -rf /etc/noklyr-relay
sudo systemctl daemon-reload
```
