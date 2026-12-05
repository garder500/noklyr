# Noklyr — Mini-Tools multijoueur : état des lieux

> Dernière mise à jour : 5 décembre 2026, 07:00 (Europe/Paris)
> Branche `dev` (`relay-release.yml` sur `ubuntu-24.04` + `ubuntu-24.04-arm`, tag `relay-v0.1.0`).

## L'objectif

Un hôte héberge une partie depuis l'app ; les autres jouent **dans leur navigateur**
(modèle Jackbox). Seul l'hôte a besoin de l'app.

Trois voies locales + une voie distante :

| Mode | Invité a besoin de l'app ? | Réseau requis |
|---|---|---|
| Wi-Fi partagé | Non (navigateur : iPhone, PC, Android…) | Un Wi-Fi commun |
| Hotspot du téléphone | Non (navigateur) | Aucun réseau existant |
| Wi-Fi Direct | Oui (Android seulement) | Aucun réseau, radio P2P |
| Relais public (à distance) | Non (navigateur) | Internet des deux côtés (+ Host SSH public) |

## Ce qui est prouvé sur appareil réel (`SM-S921B`, Android 17 / SDK 37)

1. **Wi-Fi partagé** : partie réelle hébergée depuis le téléphone, jouée depuis un navigateur sur PC (`46 ms` affiché sur le téléphone, compteur à `2 joueurs`, page `200` avec jeton, `403` sans/faux jeton).
2. **Hotspot du téléphone (`LocalOnlyHotspot`)** :
   - AP émis réellement sur `swlan0` (`AndroidShare_3000`, `10.42.118.41/24`), distinct du Wi-Fi domestique `wlan0` (`192.168.1.101/24`).
   - Page servie sur `:8766` en `200 OK` (`Duel de réaction` + `window.NoklyrMultiplayer`) avec jeton, `403` sans jeton et avec faux jeton.
   - Extinction propre via « Terminer la partie » (`swlan0` supprimée).
3. **4ᵉ mode « À distance (relais) »** :
   - Filtrage des Nodes réels sur le téléphone : seul le Host public direct (`VPS 01 (kube)` `137.74.42.224`) est proposé (exclusion des hôtes VPN/Mesh, LAN, Bastion, ReverseTunnel) avec sonde `/health` et bouton d'installation SSH 1-tap.
   - Salle réelle ouverte depuis le téléphone vers le binaire `noklyr-relay` (`http://127.0.0.1:8099/r/8DT5N5?t=…`), page servie en `200` avec CSP stricte, `X-Frame-Options: DENY`, `wss://`, `/v1/rooms/8DT5N5/ws`, `403` sans/faux jeton.
   - Invité WebSocket `PC-Invite` connecté en temps réel (`46 ms`), affiché dans la WebView du téléphone (`RÉSEAU · 3 JOUEUR(S)`).

| Brique | Fichiers | Tests |
|---|---|---|
| Wi-Fi partagé (WS 8766→8775, jeton, relais, page) | `game_net/lan_game_transport.dart` | 9/9 |
| Page invités navigateur (`ws://` & `wss://` relais) | `game_net/game_web_host.dart` | 7/7 |
| Contrôleur de session + shim in-app | `game_net/game_net_session.dart`, `game_net_shim.dart` | 8/8 |
| Jeu de test pré-installé « Duel de réaction » | `data/minigames/starter_multiplayer_game.dart` | 4/4 |
| Wi-Fi Direct | `wifi_direct_game_transport.dart`, `GameNetP2pBridge.kt` | 6/6 |
| mDNS `noklyr.local` | `game_net_mdns.dart`, `GameNetMulticastBridge.kt` | 6/6 |
| Hotspot `LocalOnlyHotspot` | `hotspot_game_transport.dart`, `GameNetHotspotBridge.kt` | 6/6 |
| Relais public (Rust/axum) | `server/noklyr-relay/` | 9/9 |
| Déploiement + CI release relais | `server/noklyr-relay/deploy/`, `.github/workflows/relay-release.yml` | vérifié (`install.sh` dry-run, pipe, idempotence) |
| Transport relais Dart | `game_net/relay_game_transport.dart`, `relay_preferences.dart` | 4/4 (+ E2E binaire réel) |
| Installateur SSH 1-tap sur Host public | `game_net/relay_host_installer.dart` | 5/5 |
| Feuille multijoueur (4 modes, Hosts publics, QR, URL, joueurs) | `ui/.../game_net_sheet.dart` | 8/8 |

`flutter analyze --no-pub` : **0 issue**.

## Bugs trouvés en testant sur l'appareil — tous corrigés

1. **404 au lieu de la page** : le mode Wi-Fi partagé construisait le transport sans handler de page. → `LanGameTransport(webClient: _serveGuestPage)`.
2. **Lien `.local` affiché en premier** : inutilisable sur un PC sans mDNS. → l'IP passe devant, le nom descend en mention secondaire étiquetée.
3. **La page comptait ton propre écho** : la page ignorait l'id envoyé dans `welcome`. → capture de `selfId` et exclusion.
4. **L'hôte n'était pas compté comme joueur** → l'hôte figure en tête dans `players` (id réservé `host`, `host: true`), sur LAN **et** sur `noklyr-relay`.
5. **Nom « Vous » vu par les invités** → devenu « Hôte ».
6. **Hotspot bloqué par un pré-contrôle de localisation faux** → plus de pré-contrôle, on tente, et la feuille demande la permission système avant d'héberger.
7. **Tests qui pendaient 10 minutes** (secure storage sous temps factice) → faux keystore global dans `test/flutter_test_config.dart`.
8. **Permission `NEARBY_WIFI_DEVICES` non demandée sur API 33+** (`MainActivity.kt` demandait seulement `ACCESS_FINE_LOCATION`) → `GameNetHotspot` demande désormais `NEARBY_WIFI_DEVICES` + `ACCESS_FINE_LOCATION` via `HotspotGameTransport.requestPermissions`.
9. **IP SoftAP `swlan0` (`10.x.x.x`) ignorée par `GameNetHotspotBridge.kt`** (filtré sur `192.168.` uniquement) → snapshot avant/après des IP site-local avec priorité `swlan*`/`ap*`/`softap*`.

## Ce qui reste

| Priorité | Reste | Détail |
|---|---|---|
| 1 | Tester l'install SSH 1-tap sur un Host public | Le tag `relay-v0.1.0` déclenche `.github/workflows/relay-release.yml` (runners natifs `ubuntu-24.04` & `ubuntu-24.04-arm`) pour publier les binaires consommés par `install-relay.sh --from-release` |
| 2 | Connexion radio d'un 2ᵉ appareil client sur le hotspot | AP `AndroidShare_3000` et serveur `:8766` (200/403) prouvés via ADB ; le join Wi-Fi d'un 2ᵉ appareil physique reste à faire hors ce PC (unique carte `wlp7s0f3u3`) |
| 3 | `widget_test.dart` | Rouge **sans que ça vienne de ce chantier** : il teste `'+ Sample Chart'`, supprimé par le WIP Cockpit |
| 4 | Merge vers `main` | Lot committé proprement sur `dev` avant validation vers `main` |

## Contraintes produit à ne pas perdre

- Les trois modes locaux **ne dépendent d'aucun service externe** : hors-ligne complet.
- **Ne jamais désinstaller l'app** (le vault chiffré disparaît) : `adb install -r -d` seulement.
- Port **80 impossible sur Android** (< 1024 privilégiés) : l'URL locale gardera `:8766`.
- Wi-Fi Direct et hotspot sont **mutuellement exclusifs** (même radio).
- Protocole WS : `hello` → `welcome{id}` → `players` → `msg{payload,from}` → `bye` ; close **1008** sur mauvais jeton / salle pleine, **1009** sur trame trop grosse.

## Bug d'UI du WIP repéré au passage (hors périmètre)

Le CTA « + Nouveau panneau » de l'état vide du Cockpit est **recouvert par la barre de navigation** : un tap atterrit sur l'onglet Nodes. C'est la cause du rouge de `widget_test.dart`.
