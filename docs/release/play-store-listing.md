# Noklyr — publication Google Play Store

État au 6 décembre 2026. Application `com.noklyr.app`, AAB signé disponible,
politique de confidentialité publiée et vérifiée en HTTPS.

---

## 1. URL des règles de confidentialité (à coller dans la console)

| Champ Play Console | Valeur |
| --- | --- |
| URL des règles de confidentialité | `https://noklyr.web.app/` |
| Version anglaise (si demandée) | `https://noklyr.web.app/en` |

Vérifiée : `200 text/html` en HTTPS, sans cookie, sans script, sans géo-restriction ni connexion.
Source versionnée dans `docs/privacy/` (déploiement Firebase Hosting du projet `noklyr`, `firebase.json` à la racine).

Redéploiement après modification :

```bash
cd /home/jeremy/Code/noklyr && firebase deploy --only hosting --project noklyr
```

## 2. Textes de la fiche (FR)

**Nom de l'application (30 car. max)**

```
Noklyr — Cockpit infra
```

**Description courte (80 car. max)**

```
SSH, stockage S3 et agents IA : pilote ton infrastructure depuis le téléphone.
```

**Description complète (4000 car. max)**

```
Noklyr est un cockpit d'infrastructure local-first pour Android : serveurs, stockage objet et agents IA, depuis une seule application, sans compte et sans cloud intermédiaire.

CE QUE TU PEUX FAIRE
• Terminal SSH interactif, snippets de commandes, clés, tunnels et sauts d'hôtes.
• Stockage objet compatible S3 : AWS, Cloudflare R2, MinIO, OVH, Scaleway — navigation, envoi, édition de fichiers en ligne.
• Assistants IA connectés à tes propres fournisseurs (compatible OpenAI, Anthropic, Gemini, Cloudflare AI Gateway, OpenRouter, passerelle personnalisée ou modèle embarqué).
• Agents capables d'agir sur l'app et sur tes serveurs, avec les mêmes possibilités que l'interface.
• Serveurs MCP externes, y compris en OAuth 2.1.
• Panneaux de tableau de bord reliés à une source de données HTTP, actualisés automatiquement.
• Mini-outils HTML5 locales et en multijoueur (réseau local, hotspot, Wi-Fi Direct, relais).
• Cartes hors ligne, artefacts, notifications et automatisations.

LOCAL-FIRST PAR CONSTRUCTION
Aucun compte, aucun serveur Noklyr, aucune télémétrie, aucune publicité. La base locale est chiffrée (SQLCipher) et les secrets sont conservés dans le magasin chiffré d'Android. L'application ne se connecte qu'aux serveurs que tu configures.

SÉCURITÉ SANS ANGÉLISME
Empreinte de clé d'hôte SSH affichée au premier contact (pas de confiance aveugle), TLS quand le serveur le permet, secrets jamais affichés dans les listes.

POUR QUI
Administrateurs système, développeurs, homelabbers et curieux d'IA qui veulent garder la main sur leurs données : tout reste sur ton téléphone, rien ne transite par un intermédiaire.

Noklyr est un outil professionnel destiné à un public adulte.
```

**Nouveautés de la version (500 car. max)**

```
Première version publique de Noklyr.

• Terminal SSH interactif, snippets, clés et tunnels
• Stockage objet S3 / R2 / MinIO avec éditeur de fichiers
• Assistants IA et agents avec outils locaux, MCP externe et OAuth
• Tableaux de bord reliés à des sources HTTP
• Mini-outils HTML5 et multijoueur local
• Base locale chiffrée, aucune collecte de données
```

## 3. Textes de la fiche (EN — optionnel, ajoute une langue à la fiche)

**App name (30)**

```
Noklyr — Infra cockpit
```

**Short description (80)**

```
SSH, S3 storage and AI agents: run your infrastructure from your phone.
```

**Full description (4000)**

```
Noklyr is a local-first infrastructure cockpit for Android: servers, object storage and AI agents in one app, with no account and no cloud in between.

WHAT YOU CAN DO
• Interactive SSH terminal, command snippets, keys, tunnels and jump hosts.
• S3-compatible object storage: AWS, Cloudflare R2, MinIO, OVH, Scaleway — browse, upload, edit files in place.
• AI assistants wired to your own providers (OpenAI-compatible, Anthropic, Gemini, Cloudflare AI Gateway, OpenRouter, custom gateway or on-device model).
• Agents able to act on the app and on your servers, with the same capabilities as the UI.
• External MCP servers, including OAuth 2.1.
• Dashboard panels bound to an HTTP data source, refreshed automatically.
• Local HTML5 mini-tools, with multiplayer over LAN, hotspot, Wi-Fi Direct or relay.
• Offline maps, artifacts, notifications and automations.

LOCAL-FIRST BY DESIGN
No account, no Noklyr server, no telemetry, no ads. The local database is encrypted (SQLCipher) and secrets live in Android's encrypted store. The app only connects to the servers you configure.

SECURITY WITHOUT WISHFUL THINKING
SSH host fingerprints are shown on first contact (no silent trust), TLS whenever the server supports it, secrets never rendered in lists.

WHO IT IS FOR
Sysadmins, developers, homelabbers and AI tinkerers who want to keep control of their data: everything stays on your phone, nothing goes through a middleman.

Noklyr is a professional tool intended for adults.
```

**What's new (500)**

```
First public release of Noklyr.

• Interactive SSH terminal, snippets, keys and tunnels
• S3 / R2 / MinIO object storage with an in-place file editor
• AI assistants and agents with local tools, external MCP and OAuth
• Dashboards bound to HTTP data sources
• HTML5 mini-tools with local multiplayer
• Encrypted local database, zero data collection
```

## 4. Fiche technique — valeurs à saisir

| Champ | Valeur |
| --- | --- |
| Catégorie | Outils (Outils) |
| Type | Application |
| Coordonnées (e-mail) | `jeremy27.clara22@gmail.com` |
| Site web | `https://github.com/garder500/noklyr` |
| Politique de confidentialité | `https://noklyr.web.app/` |
| Public cible | 18 ans et plus (outil professionnel, pas conçu pour les enfants) |
| Contenu généré par les utilisateurs | Non (contenu visible par le seul utilisateur de l'appareil) |
| Publicités | Non |
| Achats intégrés | Non (aucune facturation dans le code) |
| Chiffrement en transit | Oui |

## 5. Formulaire « Sécurité des données » — réponses recommandées

L'éditeur ne reçoit aucune donnée : il n'existe pas de serveur Noklyr. Les données saisies restent
chiffrées sur l'appareil et l'application n'émet de requête que vers les serveurs configurés par
l'utilisateur.

| Question | Réponse |
| --- | --- |
| Votre application collecte-t-elle des données utilisateur ? | **Non** |
| Votre application partage-t-elle des données avec des tiers ? | **Non** au sens d'un partage à des fins propres à l'éditeur. À vérifier : le contenu transmis à un fournisseur d'IA choisi par l'utilisateur part à sa demande — le déclarer si la console l'exige explicitement (type « Autres contenus générés par l'utilisateur », chiffré en transit, non partagé à des fins publicitaires). |
| Données chiffrées en transit ? | Oui |
| L'utilisateur peut-il demander la suppression des données ? | Oui — désinstallation ou effacement des données de l'app |
| Pratiques de sécurité | Chiffrement au repos (SQLCipher + Android Keystore), pas de collecte en arrière-plan |

À ne pas déclarer comme « collectées » : contacts, calendrier, position, micro, caméra. Ces
autorisations servent une action locale, demandée par l'utilisateur, et l'éditeur ne reçoit rien.

## 6. Classification du contenu (questionnaire IARC)

- Catégorie : Outils / Productivité.
- Pas de violence, de contenu sexuel, de jeux d'argent, de substances, de langage grossier.
- Pas de partage de position avec d'autres utilisateurs, pas de contenu généré par les utilisateurs visible entre utilisateurs.
- Pas d'achats intégrés.
- Résultat attendu : 3+ / toute audience, puis restreindre la fiche à 18+ (public cible déclaré).

## 7. Éléments graphiques

| Élément | Fichier | Dimensions | Statut |
| --- | --- | --- | --- |
| Icône de la fiche | `docs/release/assets/icon-512.png` | 512 × 512, PNG 32 bits | prêt |
| Bandeau promotionnel | `docs/release/assets/feature-graphic-1024x500.png` | 1024 × 500, PNG | prêt |
| Captures téléphone | — | 2 minimum, 8 maximum, ratio 9:16, 320–3840 px | **à produire** |

Les captures doivent montrer l'app réelle (Cockpit, Terminal SSH, Stockage, Agent). Elles se
prennent depuis l'appareil de référence, en `adb`, sur les écrans réellement livrés — jamais une
maquette : la console rejette un écart entre la fiche et l'app.

Les sources vectorielles sont à côté des PNG (`*.svg`) : régénérer avec

```bash
nix-shell -p librsvg --run 'cd docs/release/assets && rsvg-convert -w 512 -h 512 icon-512.svg -o icon-512.png && rsvg-convert -w 1024 -h 500 feature-graphic-1024x500.svg -o feature-graphic-1024x500.png'
```

## 8. Séquence de publication

L'AAB déjà envoyé sur **Test interne** porte `versionCode 1`, `versionName 1.0.0`. Un AAB plus récent
doit porter un `versionCode` **supérieur** (`version: 1.0.0+2` dans `apps/mobile/pubspec.yaml`).

1. **Fiche principale** : nom, descriptions, icône, bandeau, captures, e-mail, politique de confidentialité.
2. **Classification du contenu** : questionnaire complet (bloquant pour la publication).
3. **Sécurité des données** : formulaire complet (bloquant).
4. **Public cible** : 18+, pas d'appel aux enfants.
5. **Test interne** : build 1 déjà en place → vérifier l'installation sur un appareil réel.
6. **Test fermé** : créer une piste, recruter les testeurs, publier le build.
7. **Accès à la production** : pour un compte développeur **personnel** créé récemment, Google exige
   un test fermé avec **12 testeurs inscrits pendant 14 jours consécutifs** avant de pouvoir demander
   l'accès à la production. Un compte **organisation** n'a pas cette contrainte.
8. **Production** : promouvoir la version, choisir les pays, lancer le déploiement.

## 9. Points de vigilance mesurés

- **Taille du bundle** : l'AAB local fait 296 Mo compressés (libs natives : 137 Mo en `arm64-v8a`,
  154 Mo en `x86_64`, 94 Mo en `armeabi-v7a` — sherpa-onnx, onnxruntime, ML Kit). Play ne télécharge
  que l'ABI de l'appareil, mais la limite de téléchargement est de 200 Mo par module : à surveiller si
  d'autres ressources s'ajoutent. Gains faciles : exclure `x86_64` du release, retirer les modules ML Kit
  non utilisés.
- **Clé d'upload partagée** : `noklyr-upload.jks` porte le même sujet que celle de Bot Creator
  (`O=bot-creator`). Fonctionnel, mais une compromission toucherait les deux applications ; une clé
  d'upload dédiée à Noklyr est préférable.
- **Lien dans l'application** : Google demande que la politique soit aussi accessible **dans l'app**.
  Aucun écran « À propos » n'existe aujourd'hui : il faut ajouter une entrée vers
  `https://noklyr.web.app/` (et l'ouvrir en navigateur, pas en webview).
- **Build local en release** : exige un JDK 21. Avec le JDK 17 par défaut, Android Lint plante sur
  `webview_flutter_android:lintVitalAnalyzeRelease`
  (`NoSuchMethodError: java.util.List.removeLast()`). Build vérifié le 6 décembre 2026 :

  ```bash
  flutter config --jdk-dir "$(nix-shell -p jdk21 --run 'dirname $(dirname $(readlink -f $(which javac)))')"
  cd apps/mobile && flutter build appbundle --release   # ✓ 309,9 Mo
  flutter config --jdk-dir /run/current-system/sw/lib/openjdk   # restaurer
  ```

## 10. Déclaration des services de premier plan (Play Console)

La console exige une justification par autorisation `FOREGROUND_SERVICE_*`. Source de vérité = le
manifest, pas la mémoire :

```bash
grep -nE "foregroundServiceType|<service" apps/mobile/android/app/src/main/AndroidManifest.xml
```

| Autorisation | Services déclarés | Ce qu'ils font réellement | Case à cocher |
| --- | --- | --- | --- |
| `FOREGROUND_SERVICE_DATA_SYNC` | `AgentForegroundService`, `GameNetForegroundService` | tour d'agent IA maintenu hors premier plan (HTTP en streaming + outils) ; hôte de partie multijoueur en réseau local (HTTP + WebSocket) | **Traitement en réseau** |
| `FOREGROUND_SERVICE_MICROPHONE` | `WakeWordService` | écoute en arrière-plan de la phrase d'activation, **optionnelle** (désactivée par défaut), notification permanente | **Entrée audio en arrière-plan** |

Texte à mettre dans le champ « Autre » / description (FR) :

```
AgentForegroundService maintient un tour d'agent IA lancé par l'utilisateur (requêtes HTTP en
streaming vers le fournisseur d'IA qu'il a configuré, exécution d'outils) lorsque l'application n'est
plus au premier plan, avec une notification de progression permanente et une action Arrêter.
GameNetForegroundService maintient une session multijoueur en réseau local lancée par l'utilisateur
(serveur HTTP + WebSocket local) entre les appareils qu'il a choisis. Aucune donnée n'est envoyée à
l'éditeur.
```

```
WakeWordService écoute, uniquement si l'utilisateur active l'option, une phrase d'activation
(« Hey Noklyr ») pour ouvrir l'onglet Agent. Option désactivée par défaut, notification permanente
visible, arrêt immédiat quand elle est coupée. L'audio n'est jamais transmis à l'éditeur ; la
reconnaissance utilise le moteur embarqué de l'appareil, sinon le service de reconnaissance du système.
```

Ne pas retirer ces autorisations pour faire disparaître la question : cela casse l'agent en
arrière-plan et les parties multijoueurs, et Play relit l'AAB uploadé (donc un changement de manifest
impose un nouveau build + une nouvelle piste).

## 11. Vidéos de démonstration FGS (obligatoires)

Play exige une vidéo pour **chaque** autorisation de service de premier plan déclarée, quel que soit
le choix de tâche (y compris « Traitement en réseau »). Capturées sur l'appareil réel (Galaxy S24),
`adb shell screenrecord`, sans données sensibles.

| Fichier | Autorisation | Ce que la vidéo montre | Durée |
| --- | --- | --- | --- |
| `assets/videos/01-data-sync-agent-ia.mp4` | `FOREGROUND_SERVICE_DATA_SYNC` | message envoyé à l'assistant → « Thinking… » → retour à l'accueil → notification persistante « Noklyr · Anthropic » avec le texte en cours → retour dans l'app, réponse arrivée | 31 s |
| `assets/videos/02-data-sync-multijoueur-lan.mp4` | `FOREGROUND_SERVICE_DATA_SYNC` | « Héberger une partie » (Wi-Fi partagé) → QR + URL LAN affichés → notification persistante « Partie hébergée · Wi-Fi partagé · 1 joueur » | 38 s |
| `assets/videos/03-micro-wake-word.mp4` | `FOREGROUND_SERVICE_MICROPHONE` | pastille Wake Word passée à « Actif » → notification persistante « Écoute ‹ Hey Jarvis › act… » + icône micro dans la barre d'état | 29 s |

Hébergement : YouTube en **non répertoriée** (recommandé par Play, le lien doit rester accessible
au relecteur). Ne pas publier ces fichiers dans un hosting public : ils montrent des noms d'hôtes
internes, une IP LAN et le fournisseur d'IA utilisé.
