/// Internal documentation the agent can search instead of guessing.
///
/// Two uses:
/// - [AppDocs.capabilitiesPrompt] is appended to every system prompt so the model
///   knows what Noklyr can do and which words mean what (`Game API`, `panel`, …);
/// - [AppDocs.search] backs the `search_docs` tool for the details.
///
/// Everything here must stay true to the shipped tools: a doc that lies is worse
/// than no doc, because the model will act on it.
library;

class AppDocSection {
  const AppDocSection({
    required this.id,
    required this.title,
    required this.keywords,
    required this.body,
  });

  final String id;
  final String title;
  final List<String> keywords;
  final String body;
}

class AppDocs {
  AppDocs._();

  static const List<AppDocSection> sections = [
    AppDocSection(
      id: 'minigames',
      title: 'Mini-jeux et « Game API »',
      keywords: [
        'game',
        'games',
        'game api',
        'minigame',
        'mini-jeu',
        'mini jeu',
        'mini-jeux',
        'minijeux',
        'html5',
        'canvas',
        'score',
        'highscore',
        'arcade',
        'mini-tools',
        'mini-outils',
        'gameai',
        'config',
        'partie',
        'parties',
        'sauvegarde',
        'patch',
        'multijoueur',
        'multiplayer',
        'artifact',
        'artifacts',
        'asset',
        'assets',
        'svg',
      ],
      body: '''
**« Game API » = la Mini-Tools de Noklyr** (onglet Workspace → Mini-outils). C'est un
bac à sable HTML5/Canvas/JS : l'agent crée et modifie des mini-jeux ou mini-apps
(y compris **multijoueur temps réel** via `window.NoklyrMultiplayer`), stockés
localement avec configuration JSON, **plusieurs parties sauvegardées**, et
**artifacts réutilisables** (`SVG`, `JSON`, `CSS`, `JS`, images/audio).

Outils (privilégier `read` + `patch` plutôt que tout réécrire) :
- `noklyr_list_minigames` (inclut `high_score`, `has_config`, `matches_count`, `artifacts_count`) ;
- `noklyr_read_minigame` (`id_or_title`, pagination `start_line`/`end_line`, `search`, `include_matches`, `include_artifacts`) ;
- `noklyr_patch_minigame` (patch chirurgical `edits` ou `search`/`replace`, + `config_json` / `state_json` / métadonnées) ;
- `noklyr_create_minigame` (+ tableau optionnel `artifacts`) / `noklyr_update_minigame` / `noklyr_delete_minigame` ;
- `noklyr_minigame_matches` (`list`, `read`, `create`, `update`, `delete` pour gérer plusieurs parties indépendantes) ;
- `noklyr_minigame_artifacts` / `noklyr.minigames.artifacts` (`list`, `read`, `upsert`, `patch`, `delete`) ;
- `noklyr_preview_render` / `noklyr.preview.render` : capture headless WebView mobile + télémétrie console/DOM + critique visuelle par sub-agent Vision (à appeler après création ou patch important).

Contrat du code généré (obligatoire, sinon le jeu casse) :
- plein écran `100dvh`, contrôles tactiles ≥ 48 px, `touch-action: none`, aucun hover,
  aucune dépendance clavier ni CDN externe ;
- couleurs via les tokens `var(--noklyr-bg)`, `var(--noklyr-surface)`,
  `var(--noklyr-text)`, `var(--noklyr-accent)` ;
- IA optionnelle : `window.GameAI.ask(prompt)` / `window.GameAI.askJson(prompt)`
  avec repli hors-ligne ;
- **Artifacts & Assets partagés** (`noklyr_minigame_artifacts` + `noklyr_artifacts` + `window.NoklyrAssets`) :
  - créez des assets locaux au jeu (`noklyr_minigame_artifacts`) OU globaux réutilisables partout (`noklyr_artifacts`, ex. `scope: "global"`, `name: "icons/sword.svg"`) ;
  - référencez-les dans le HTML via `artifact:<name>` ou `artifact:@global/<name>` (`<img src="artifact:@global/icons/sword.svg">`, `<link rel="stylesheet" href="artifact:styles.css">`, `<script src="artifact:engine.js"></script>`, CSS `url("artifact:...")`) OU en JS via `NoklyrAssets.{list(), has(name), text(name), global(name), json(name), dataUri(name), image(name), svgElement(name), bundleHash}` (`artifact:<name>` retombe sur `@global/<name>` si absent du jeu) ;
  - **Parité multijoueur & Relais** : un seul bundler déterministe embarque HTML + artifacts locaux + **uniquement les globaux référencés** (0 octet pour les globaux inutilisés) dans la page servie à l'hôte, aux invités LAN/Hotspot et au Relais public (CSP strict `data:`/`blob:`). Tout le monde voit exactement le même jeu ; préférez les SVG/JSON compacts (≤ 512 Ko sur Relais v0.1, ≤ 2 Mo sur Relais v0.2).
- **Données riches, Config & Plusieurs parties** (`window.NoklyrGame`) :
  - config globale du jeu : `window.NOKLYR_GAME_CONFIG`, `NoklyrGame.getConfig()`,
    `await NoklyrGame.saveConfig(obj)`, événement `noklyr:config` ;
  - parties multiples : `window.NOKLYR_ACTIVE_MATCH`, `window.NOKLYR_MATCHES`,
    `NoklyrGame.matches.{list(), listSync(), current(), create({name, config, state, summary, score}), load(id), save(patch), delete(id)}`, événement `noklyr:match` ;
  - état courant : `window.NOKLYR_INITIAL_STATE`, `NoklyrGame.loadState()`, `NoklyrGame.saveState(obj)` (isolé sur la partie active si une partie est sélectionnée) ;
  - score (pour les jeux à score) : `window.NOKLYR_HIGH_SCORE || 0`, `NoklyrGame.reportScore(score)`, `NoklyrGame.saveScore(best)`, événement `noklyr:highscore`.
- **Multijoueur possible !** Chaque jeu peut supporter un mode multijoueur temps réel
  (modèle Jackbox : l'hôte lance depuis l'app, les autres rejoignent sur navigateur
  ou app) via `window.NoklyrMultiplayer` (voir section `multiplayer`). Toujours prévoir
  un repli solo quand `NoklyrMultiplayer` est absent.

Le reste de la Mini-Tools est on-device (ML Kit) : `device_vision_ocr`,
`device_vision_scan_qr`, `device_vision_generate_qr`, `local_translate`,
`device_vision_extract_entities`.
''',
    ),
    AppDocSection(
      id: 'multiplayer',
      title: 'Multijoueur des Mini-Tools (LAN, Hotspot, Wi-Fi Direct, Relais)',
      keywords: [
        'multijoueur',
        'multiplayer',
        'multi-joueur',
        'multi',
        'reseau',
        'réseau',
        'lan',
        'hotspot',
        'wifi direct',
        'p2p',
        'relais',
        'relay',
        'salon',
        'room',
        'qr',
        'jackbox',
        'noklyrmultiplayer',
      ],
      body: '''
**Oui, le multijoueur temps réel est intégré aux Mini-Tools.** Modèle Jackbox :
l'hôte héberge la partie depuis l'icône groupe du lecteur (`MiniGamePlayerView`) ;
les invités rejoignent **sans installer l'app** via leur navigateur (lien + QR), ou
avec l'app.

4 modes réseau proposés automatiquement :
1. **Wi-Fi partagé (LAN)** : WebSocket local + page navigateur auto-servie sur `:8766`, hors-ligne.
2. **Hotspot local du téléphone** : Android crée un point d'accès éphémère (`LocalOnlyHotspot`), hors-ligne.
3. **Wi-Fi Direct** : P2P Android-à-Android sans routeur.
4. **À distance (Relais public)** : via `noklyr-relay` (Rust) installable directement
   en 1 tap par SSH depuis l'app sur un Node SSH public de l'utilisateur (port `:8099`).

API JS exposée au mini-jeu quand une session réseau est ouverte (`window.NoklyrMultiplayer`) :
- `available` (`true`), `isHost` (`boolean`), `selfName` (`string`), `players` (`[{id, name}]`, hors soi-même) ;
- `send(payloadObj)` : diffuse un objet JSON à tous les autres joueurs ;
- `onMessage((payload, fromId) => ...)` : reçoit les trames applicatives ;
- `onPeers((players, selfName) => ...)` : mis à jour quand un joueur rejoint/quitte ;
- `onClose((reason) => ...)` : fin de partie ou déconnexion.

Toujours garder un fonctionnement solo complet quand `!window.NoklyrMultiplayer?.available`,
et inclure un panneau/lobby discret dans le jeu dès que `window.NoklyrMultiplayer?.available` est vrai.
''',
    ),
    AppDocSection(
      id: 'artifacts',
      title: 'Artifacts Globaux & Bibliothèque Partagée',
      keywords: [
        'artifact',
        'artifacts',
        'global',
        'bibliotheque',
        'bibliothèque',
        'asset',
        'assets',
        'svg',
        'html',
        'markdown',
        'media',
        'média',
        'noklyr_artifacts',
        'partage',
      ],
      body: '''
Noklyr dispose d'une **bibliothèque unifiée d'Artifacts** stockés localement dans le
Vault (`ArtifactsTable`), réutilisables partout dans l'application.

Portées (`scope`) :
- `global` (défaut) : accessible dans **Workspace → Mini-outils → Artifacts**, dans la barre
  supérieure de **Agent**, dans les panneaux Cockpit (`kind: "artifact"`), et dans
  n'importe quel Mini-Jeu via `artifact:@global/<name>` (ou `artifact:<name>` si
  aucun asset local du même nom n'existe).
- `game` / `project` / `conversation` : attachés à un Mini-Jeu, un Projet Cockpit ou
  une conversation Agent (`scope_id`).

Outil principal : `noklyr_artifacts` (`noklyr.artifacts.manage` en Code Mode) avec
`action`: `list`, `read`, `upsert`, `patch`, `delete`.

Formats prévisualisés nativement dans `ArtifactViewerView` :
- **SVG (`image/svg+xml`)** et **HTML (`text/html`)** interactifs (WebView avec
  résolution `artifact:@global/...`) ;
- **Markdown (`text/markdown`)** rendu via `EditorialMarkdown` ;
- **Images base64** (`PNG`, `WEBP`, `JPG`, `GIF`) avec zoom ;
- **JSON, CSS, JS, texte** avec mise en forme et copie.
''',
    ),
    AppDocSection(
      id: 'visual_preview',
      title: 'Rendu visuel WebView & Sub-agent Vision',
      keywords: [
        'rendu',
        'render',
        'screenshot',
        'capture',
        'vision',
        'visuel',
        'preview',
        'webview',
        'ui',
        'layout',
        'verifier',
        'vérifier',
        'noklyr_preview_render',
      ],
      body: '''
Après avoir créé ou modifié un **Mini-Jeu** (`noklyr_create_minigame` / `noklyr_patch_minigame`) ou un **artifact SVG/HTML** (`noklyr_artifacts` / `noklyr_minigame_artifacts`), appelle **`noklyr_preview_render`** (`noklyr.preview.render` en Code Mode) pour **voir réellement le résultat**.

Ce que fait `noklyr_preview_render` :
1. Rend la cible dans une WebView Android headless aux vraies dimensions mobile (`mobile_portrait` 390×844, `mobile_landscape` 844×390, ou `square` 512×512) avec injection des tokens thème et des artifacts locaux + `@global/`.
2. Capture les erreurs JS de console, le débordement horizontal (`horizontal_overflow_px`), `non_blank_percent`, le nombre d'éléments `canvas`/`svg`/`img` et les images cassées.
3. Envoie la capture PNG à une **sub-conversation éphémère isolée** sur l'**Assistant / Modèle Vision** configuré pour cet assistant (sans polluer ton contexte principal ni nécessiter que tu sois toi-même multimodal) et renvoie un rapport visuel structuré + correctifs concrets.
4. Optionnellement (`save_screenshot: true`), sauvegarde la capture PNG dans les artifacts (`previews/...png`).

Configuration dans **Agent → Modifier l'assistant** (section *Rendu visuel & Vision*) :
- choisissez un **Assistant Vision** dédié (ou laissez « Même assistant ») et éventuellement un **Modèle Vision** (ex. `gpt-4o`, `claude-sonnet-4-5`, `qwen2.5-vl`, `gemini-2.5-flash`).
''',
    ),
    AppDocSection(
      id: 'panels',
      title: 'Panneaux Cockpit (données dynamiques)',
      keywords: [
        'panel',
        'panneau',
        'panneaux',
        'cockpit',
        'dashboard',
        'kpi',
        'chart',
        'courbe',
        'graphique',
        'tableau',
        'status',
        'statut',
        'source',
        'live',
      ],
      body: '''
Un **panneau** est une carte déclarative de l'onglet Cockpit, rattachée ou non à un
projet. Types (`kind`) et payload JSON :

- `kpi` : `{"value":"12 480 €","delta":"+8,3 %","note":"MRR"}` — si `value` manque,
  la première valeur scalaire du payload est affichée.
- `lineChart` / `barChart` : `{"unit":"€","points":[{"label":"Lun","value":120}]}`.
- `table` : `{"columns":["Service","État"],"rows":[["API","ok"]]}`.
- `statusList` : `{"services":[{"name":"API","status":"ok|degraded|down","latency":"120 ms"}]}`.
- `keyValue` : `{"entries":[{"key":"Version","value":"2.3.0"}]}`.
- `markdown` : `{"markdown":"## Titre\\nTexte"}`.
- `artifact` : `{"artifact_name":"rapport.md","scope":"global","note":"Aperçu rapide"}` (affiche un artifact du Vault avec ouverture en plein écran).

**Source en direct** : `data_source = {"url": …, "path": "data.metrics", "refreshSeconds": 60}`.
Le panneau refetch l'URL (par défaut toutes les 60 s, plancher 15 s), extrait `path`
et remplace le payload ; en cas d'échec il garde la dernière valeur et affiche
l'erreur. Sans `data_source`, le panneau reste figé sur son payload.

Outils : `noklyr_create_panel`, `noklyr_update_panel`, `noklyr_set_panel_source`,
`noklyr_refresh_panel`, `noklyr_list_panels`, `noklyr_delete_panel`.

Quand l'utilisateur dit « (re)lie ce panneau à <url> », utilise
`noklyr_set_panel_source` avec `source_path` si les données sont imbriquées.
''',
    ),
    AppDocSection(
      id: 'nodes',
      title: 'Nodes : serveurs SSH',
      keywords: [
        'node',
        'nodes',
        'ssh',
        'serveur',
        'host',
        'hôte',
        'hote',
        'bastion',
        'jump',
        'tunnel',
        'clé',
        'cle',
        'empreinte',
        'host key',
        'snippet',
      ],
      body: '''
Onglet **Nodes** : hôtes SSH gérés (adresse, port, utilisateur, clé du Vault ou mot
de passe, tags, mode d'accès direct / bastion (`jump_host`) / tunnel, partage MCP).

- `noklyr_add_node`, `noklyr_update_node`, `noklyr_delete_node`, `noklyr_list_nodes`.
- `noklyr_ssh_exec` / `noklyr_ssh_exec_readonly` exécutent une commande sur un node.
- `noklyr_ssh_probe_metrics` remonte CPU/RAM/disque.
- Extraits : `noklyr_add_snippet`, `noklyr_run_snippet`, `noklyr_delete_snippet`.

**Clé d'hôte** : au premier contact, l'outil refuse et renvoie un JSON
`{"error":"host_key_unverified","actual_fingerprint":"SHA256:…",
"accept_with":"noklyr_accept_host_key"}`. Demande l'accord à l'utilisateur, puis
appelle `noklyr_accept_host_key` et relance. Ne contourne jamais ce refus.
''',
    ),
    AppDocSection(
      id: 'storage',
      title: 'Storage : buckets S3 / R2',
      keywords: [
        'storage',
        's3',
        'r2',
        'bucket',
        'objet',
        'object',
        'presign',
        'minio',
        'fichier distant',
        'upload',
      ],
      body: '''
Onglet **Storage** : buckets S3 compatibles (AWS, Cloudflare R2, MinIO).
Comptes : `noklyr_add_s3_bucket`, `noklyr_update_s3_bucket`, `noklyr_delete_s3_bucket`.
Fichiers : la même API que le reste du VFS — `/s3/<profil>/<bucket>/<clé>` avec
`fs_ls`, `fs_read`, `fs_write`, `fs_edit`, `fs_delete` (politiques AUTO/CONFIRM/DENY
du profil appliquées). Seul `noklyr_s3_presign_url` reste propre à S3.
''',
    ),
    AppDocSection(
      id: 'assistants',
      title: 'Assistants et projets',
      keywords: [
        'assistant',
        'assistants',
        'agent',
        'modèle',
        'modele',
        'provider',
        'fournisseur',
        'projet',
        'project',
        'conversation',
        'fil',
      ],
      body: '''
Un **assistant** = un endpoint LLM nommé (fournisseur, URL, modèle, clé). Une
**conversation** appartient à un assistant ; le multi-agent par conversation permet
de changer l'assistant d'un fil. Un **projet** (Cockpit) regroupe des panneaux et
peut recevoir des assistants.

Outils : `noklyr_create_assistant`, `noklyr_update_assistant`,
`noklyr_delete_assistant`, `noklyr_create_project`, `noklyr_rename_project`,
`noklyr_delete_project`, `noklyr_list_projects`.
''',
    ),
    AppDocSection(
      id: 'automations',
      title: 'Automations et rappels',
      keywords: [
        'automation',
        'automations',
        'tâche planifiée',
        'cron',
        'rappel',
        'reminder',
        'planification',
        'minuterie',
      ],
      body: '''
Tâches récurrentes et rappels exécutés en arrière-plan :
`noklyr_schedule_reminder`, `noklyr_schedule_background_check`,
`noklyr_list_automations`, `noklyr_delete_automation`.
''',
    ),
    AppDocSection(
      id: 'memory',
      title: 'Mémoire de l’agent',
      keywords: [
        'mémoire',
        'memoire',
        'memory',
        'souvenir',
        'note persistante',
      ],
      body: '''
Faits durables réutilisables entre les conversations :
`noklyr_memory_set`, `noklyr_memory_get`, `noklyr_memory_list`.
''',
    ),
    AppDocSection(
      id: 'vault',
      title: 'Vault : secrets et connecteurs',
      keywords: [
        'vault',
        'clé ssh',
        'cle ssh',
        'secret',
        'token',
        'connecteur',
        'connector',
        'api',
        'github',
        'mot de passe',
      ],
      body: '''
Onglet **Vault** : clés SSH (`noklyr_save_key`, `noklyr_delete_key`), connecteurs
d'API (`noklyr_add_api_connector`) et appels HTTP authentifiés
(`noklyr_business_api_fetch`, `noklyr_github_*`). Les secrets ne sont jamais
affichés en clair : référence par libellé ou identifiant.
''',
    ),
    AppDocSection(
      id: 'device',
      title: 'Appareil : fichiers, presse-papiers, calendrier',
      keywords: [
        'fichier',
        'file',
        'presse-papiers',
        'clipboard',
        'calendrier',
        'calendar',
        'contact',
        'alarme',
        'minuteur',
        'lampe',
        'volume',
        'position',
        'localisation',
      ],
      body: '''
Accès local au téléphone : `device_files_*` (lister, chercher, lire, écrire),
`device_clipboard_read/write`, `device_calendar_*`, `device_contacts_*`,
`device_set_alarm/timer/flashlight/volume`, `device_location_current`,
`device_open_action`.
''',
    ),
    AppDocSection(
      id: 'mcp_oauth',
      title: 'Serveurs MCP externes et connexion OAuth 2.1',
      keywords: [
        'mcp',
        'serveur mcp',
        'external mcp',
        'oauth',
        'oauth 2.1',
        'se connecter',
        'connexion',
        'reconnexion',
        'reconnecter',
        'jeton',
        'token',
        'bearer',
        'pkce',
        'expiré',
        'expire',
      ],
      body: '''
Un **serveur MCP externe** (Agent → serveurs MCP) est un endpoint Streamable HTTP
appelé directement par le téléphone. S'il répond 401/403, l'app lance la
**connexion OAuth 2.1** : découverte RFC 9728, enregistrement du client public
« Noklyr Mobile », PKCE S256, redirection loopback `127.0.0.1:8420/callback`.

- L'utilisateur appuie sur **« Se connecter »** ; le navigateur affiche la page
  d'autorisation du serveur, jamais les identifiants.
- Les jetons (accès + rafraîchissement) sont stockés dans le **vault** local, sur
  le serveur MCP, et jamais affichés en clair.
- Un jeton expiré est rafraîchi automatiquement ; si le serveur refuse aussi le
  rafraîchissement, l'app demande une **reconnexion** OAuth.
- **« Déconnecter »** efface les jetons stockés ; le serveur redevient non connecté.
''',
    ),
    AppDocSection(
      id: 'web',
      title: 'Web et compagnon PC',
      keywords: [
        'web',
        'internet',
        'recherche',
        'scrape',
        'url',
        'http',
        'compagnon',
        'companion',
        'pc',
        'ordinateur',
      ],
      body: '''
`web_search` et `web_scrape` pour le web. Le **compagnon** (serveur Rust sur le PC,
appairage LAN + QR) expose fichiers et exécution via `companion_service`.
''',
    ),
    AppDocSection(
      id: 'planmode',
      title: 'Mode Plan, questions ask_user et /plan',
      keywords: [
        'plan',
        'mode plan',
        'planmode',
        'plan mode',
        'ask_user',
        'question',
        'qcm',
        'approuver',
        'approve',
        'lecture seule',
        'read only',
        '/plan',
      ],
      body: '''
**Mode Plan** = quatrième mode d'appel d'outils (`ToolCallingMode.plan`), activé par le
sélecteur de mode de l'assistant ou par la commande `/plan <objectif>`.

Garanties :
- Exploration en **lecture seule** : `fs_ls`, `fs_glob`, `fs_read`, `fs_grep` fonctionnent ;
  `fs_write`/`fs_edit` ne sont acceptés QUE sous `/plans/` (`/plans/<slug>.md`), sinon
  l'erreur typée `read_only` / `policy_blocked` est retournée. `sandbox_exec`, SSH, S3 et
  Companion sont refusés dans ce mode.
- Le plan est écrit en Markdown dans `/plans/<slug>.md` (visible dans Workspace → Plans),
  avec objectif, contexte, étapes ordonnées, fichiers concernés, risques et critères de
  vérification.
- `ask_user({prompt, kind: "single_choice"|"multi_choice"|"text", options, allow_other})`
  enregistre la question en base (`plan_questions_table`) : elle survit au redémarrage,
  s'affiche dans la Timeline, et la réponse de l'utilisateur relance la conversation.
- **Aucune exécution** avant le bouton **« Approuver & Exécuter »** : il relit le fichier de
  plan approuvé et relance un tour en mode File, où les outils d'écriture redeviennent
  disponibles.
''',
    ),
  ];

  /// One-line index shown when a search finds nothing, so the model can retry.
  static String get catalog =>
      'Sujets disponibles : ${sections.map((s) => s.id).join(', ')}.';

  /// Compact capability map appended to every system prompt.
  static String get capabilitiesPrompt => '''
## Noklyr — ce que tu peux réellement faire
Application mobile « local-first » à 4 onglets : **Agent** (assistants LLM,
conversations, Timeline, Mode Plan — onglet d'accueil), **Workspace** (files VFS
`/SOUL.md`, `/MEMORY.md`, `/skills`, `/plans`, `/projects`, mini-apps), **Infra**
(`SSH` | `S3` | `Companion`) et **Réglages** (assistants, MCP/OAuth, clés/vault,
automations, runtimes sandbox, thème). Le Cockpit, les projets et les Mini-Tools
vivent directement dans l'onglet Workspace.

Vocabulaire à ne jamais confondre :
- **Artifacts globaux** = bibliothèque réutilisable partout dans l'app (`noklyr_artifacts`,
  portée `"global"` par défaut, SVG/HTML/Markdown/JSON/images prévisualisables dans
  Mini-outils → Artifacts, la barre Agent, les panneaux Cockpit `kind: "artifact"`,
  et importables dans tout mini-jeu via `artifact:@global/<name>`).
- **« Game API » / « mini-jeu »** = la **Mini-Tools** (HTML5/Canvas/JS local créé/patché via
  `noklyr_read_minigame` / `noklyr_patch_minigame` / `noklyr_create_minigame` ;
  **artifacts SVG/JSON/CSS/JS** via `noklyr_minigame_artifacts` / `noklyr_artifacts` + `artifact:<name>` / `artifact:@global/<name>` / `window.NoklyrAssets`,
  empaquetés à l'identique pour l'hôte et les invités LAN/Relais ;
  **rendu visuel WebView** via `noklyr_preview_render` (`noklyr.preview.render`) avec sub-agent Vision configuré ;
  **multijoueur temps réel** possible via `window.NoklyrMultiplayer` en Wi-Fi, hotspot,
  Wi-Fi Direct ou relais ; **configs riches et plusieurs parties** via `window.NoklyrGame.getConfig/saveConfig`,
  `window.NoklyrGame.matches.*`, `noklyr_minigame_matches` et `window.GameAI`), pas une API distante.
- **Panel / panneau** = carte déclarative du Cockpit, possiblement branchée sur une URL JSON.
- **Node** = serveur SSH enregistré ; **Snippet** = commande enregistrée sur un node.
- **Serveur MCP externe** = endpoint MCP distant ; s'il exige OAuth 2.1, le bouton
  **« Se connecter »** stocke les jetons dans le vault et les rafraîchit (reconnexion
  si expirés ou refusés).
- **Assistant** = endpoint LLM ; **Projet** = regroupement de panneaux (`Cockpit`).
- **Code Mode** = tu écris un script qui appelle les outils, au lieu d'appels un par un.
- **Mode Plan** = mode en LECTURE SEULE : tu explores (fs_*), tu écris le plan dans
  `/plans/<slug>.md`, tu poses tes questions avec `ask_user` (QCM / choix multiples /
  texte libre, sauvegardées en base). Rien ne s'exécute tant que l'utilisateur n'a pas
  appuyé sur **« Approuver & Exécuter »**. La commande `/plan <objectif>` démarre un
  plan ; une écriture hors `/plans/` est refusée (`read_only`).
- **Mode File / Code / Classic / Plan** = les quatre architectures d'appel d'outils
  d'un assistant, commutables dans la barre de composition.

Règle : si l'utilisateur emploie un terme daté, ambigu, ou que tu ne connais pas
(un nom de feature, une API interne), appelle **`search_docs`** avec ce terme AVANT de
répondre ou d'appeler un outil. Ne devine jamais un nom d'outil : liste ce qui existe
avec les outils `noklyr_*` disponibles dans ton catalogue.
''';

  /// Final system-prompt suffix: SOUL cascade, Skills index, capability map,
  /// tool host instructions, runtime context, and optional per-turn skill body.
  static String composeSuffix({
    String? soulSuffix,
    String? skillsSuffix,
    String? toolSuffix,
    String? runtimeSuffix,
    String? turnSuffix,
    bool includeCapabilities = true,
  }) {
    final parts = <String>[
      if (soulSuffix != null && soulSuffix.trim().isNotEmpty) soulSuffix.trim(),
      if (skillsSuffix != null && skillsSuffix.trim().isNotEmpty)
        skillsSuffix.trim(),
      if (includeCapabilities) capabilitiesPrompt.trim(),
      if (toolSuffix != null && toolSuffix.trim().isNotEmpty) toolSuffix.trim(),
      if (runtimeSuffix != null && runtimeSuffix.trim().isNotEmpty)
        runtimeSuffix.trim(),
      if (turnSuffix != null && turnSuffix.trim().isNotEmpty) turnSuffix.trim(),
    ];
    return parts.join('\n\n');
  }

  /// Case/accent-insensitive keyword search over [sections].
  static String search(String query, {int limit = 2}) {
    final terms = _normalize(query)
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length > 2)
        .toSet();
    if (terms.isEmpty) return 'Précise ta recherche. $catalog';

    final scored = <MapEntry<AppDocSection, int>>[];
    for (final section in sections) {
      var score = 0;
      for (final keyword in section.keywords) {
        final k = _normalize(keyword);
        for (final term in terms) {
          if (k == term) {
            score += 3;
          } else if (k.contains(term) || term.contains(k)) {
            score += 1;
          }
        }
      }
      if (score > 0) scored.add(MapEntry(section, score));
    }
    if (scored.isEmpty) {
      return 'Aucune documentation pour « $query ». $catalog';
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored
        .take(limit)
        .map((e) => '### ${e.key.title} (${e.key.id})\n${e.key.body.trim()}')
        .join('\n\n---\n\n');
  }

  static String _normalize(String input) {
    const accents = {
      'à': 'a',
      'â': 'a',
      'ä': 'a',
      'á': 'a',
      'ã': 'a',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'î': 'i',
      'ï': 'i',
      'í': 'i',
      'ô': 'o',
      'ö': 'o',
      'ó': 'o',
      'õ': 'o',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ú': 'u',
      'ç': 'c',
      'ñ': 'n',
    };
    final lower = input.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(accents[char] ?? char);
    }
    return buffer.toString();
  }
}