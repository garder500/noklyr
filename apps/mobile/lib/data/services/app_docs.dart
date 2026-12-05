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
      ],
      body: '''
**« Game API » = la Mini-Tools de Noklyr** (onglet Cockpit → Mini-outils). C'est un
bac à sable HTML5/Canvas/JS : l'agent génère un mini-jeu ou une mini-app
mono-fichier, jouable sur téléphone, stocké localement.

Outils : `noklyr_create_minigame` (title, description, category game|app, html_code),
`noklyr_update_minigame`, `noklyr_list_minigames`, `noklyr_delete_minigame`.

Contrat du code généré (obligatoire, sinon le jeu casse) :
- plein écran `100dvh`, contrôles tactiles ≥ 48 px, `touch-action: none`, aucun hover,
  aucune dépendance clavier ;
- couleurs via les tokens `var(--noklyr-bg)`, `var(--noklyr-surface)`,
  `var(--noklyr-text)`, `var(--noklyr-accent)` ;
- IA optionnelle : `window.GameAI.ask(prompt)` / `window.GameAI.askJson(prompt)`
  avec repli hors-ligne ;
- score persistant : initialiser depuis `window.NOKLYR_HIGH_SCORE || 0`, appeler
  `window.NoklyrGame.reportScore(score)` et `window.NoklyrGame.saveScore(best)`,
  écouter l'événement `noklyr:highscore`.

Le reste de la Mini-Tools est on-device (ML Kit) : `device_vision_ocr`,
`device_vision_scan_qr`, `device_vision_generate_qr`, `local_translate`,
`device_vision_extract_entities`.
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
`noklyr_add_s3_bucket`, `noklyr_update_s3_bucket`, `noklyr_delete_s3_bucket`,
`noklyr_list_buckets`, `noklyr_s3_list`, `noklyr_s3_read_text`, `noklyr_s3_write_text`,
`noklyr_s3_patch_text`, `noklyr_s3_presign_url`, `noklyr_s3_delete`.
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
  ];

  /// One-line index shown when a search finds nothing, so the model can retry.
  static String get catalog =>
      'Sujets disponibles : ${sections.map((s) => s.id).join(', ')}.';

  /// Compact capability map appended to every system prompt.
  static String get capabilitiesPrompt => '''
## Noklyr — ce que tu peux réellement faire
Application mobile « local-first » à 5 onglets : **Cockpit** (projets, panneaux,
Mini-outils), **Nodes** (serveurs SSH), **Storage** (buckets S3/R2), **Agent**
(assistants LLM, conversations, Code Mode) et **Vault** (clés, secrets).

Vocabulaire à ne jamais confondre :
- **« Game API » / « mini-jeu »** = la **Mini-Tools** (HTML5/Canvas local généré par toi,
  score persistant via `window.NoklyrGame`), pas une API distante.
- **Panel / panneau** = carte déclarative du Cockpit, possiblement branchée sur une URL JSON.
- **Node** = serveur SSH enregistré ; **Snippet** = commande enregistrée sur un node.
- **Serveur MCP externe** = endpoint MCP distant ; s'il exige OAuth 2.1, le bouton
  **« Se connecter »** stocke les jetons dans le vault et les rafraîchit (reconnexion
  si expirés ou refusés).
- **Assistant** = endpoint LLM ; **Projet** = regroupement de panneaux (`Cockpit`).
- **Code Mode** = tu écris un script qui appelle les outils, au lieu d'appels un par un.

Règle : si l'utilisateur emploie un terme daté, ambigu, ou que tu ne connais pas
(un nom de feature, une API interne), appelle **`search_docs`** avec ce terme AVANT de
répondre ou d'appeler un outil. Ne devine jamais un nom d'outil : liste ce qui existe
avec les outils `noklyr_*` disponibles dans ton catalogue.
''';

  /// Final system-prompt suffix: the capability map first, then whatever the
  /// tool host and the runtime add. Never empty, so the model always receives the
  /// app's vocabulary.
  static String composeSuffix({String? toolSuffix, String? runtimeSuffix}) {
    final parts = <String>[
      capabilitiesPrompt.trim(),
      if (toolSuffix != null && toolSuffix.trim().isNotEmpty) toolSuffix.trim(),
      if (runtimeSuffix != null && runtimeSuffix.trim().isNotEmpty)
        runtimeSuffix.trim(),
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
