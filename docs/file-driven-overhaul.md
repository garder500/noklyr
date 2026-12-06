# Noklyr — Refonte File-Driven, Sandbox, S3, Nodes Termius & UX (Spécification 4 Lots)

Ce document consigne les décisions d'architecture validées lors de l'entretien `/grill-me` et découpe la mise en œuvre en **4 lots livrables et testés**.

---

## 1. Principes & Décisions d'Architecture

### 1.1 Architecture « File-Driven » (VFS Hybride Unifié)
Inspirée de *File Systems for Agents* (Amplify Partners), Noklyr remplace la multiplication d'outils ad-hoc adossés à Drift par un **Virtual File System (VFS) hybride unifié** :
- **Workspace disque réel** (`${appSupportDir}/workspace/`) :
  - `/SOUL.md` : identité & pré-prompt système global
  - `/MEMORY.md` : mémoire persistante lisible/éditable directement
  - `/skills/<nom>/SKILL.md` (+ `scripts/`, `references/`) : Skills format Claude Code
  - `/plans/<slug>.md` : plans rédigés en Mode Plan
  - `/projects/<projet>/` : fichiers & `SOUL.md` par projet
  - `/minigames/<slug>/` : `index.html`, `meta.json`, assets
  - `/artifacts/` : SVG, HTML, Markdown, JSON réutilisables
- **Montages virtuels dans le même arbre** :
  - `/s3/<compte>/<bucket>/<key>` (S3/R2/MinIO/OVH/Scaleway)
  - `/nodes/<node>/<path>` (système de fichiers distant via SFTP / SSH)
  - `/companion/<pc>/<projet>/<path>` (fichiers locaux exposés par `noklyr-companion`)
- **Rôle de SQLCipher / Drift** : conserve les secrets chiffrés (clés SSH, tokens OAuth2, credentials S3, clés API LLM), les politiques `AUTO`/`CONFIRM`/`DENY`, et l'index des conversations.
- **Primitives LLM natives (`ToolCallingMode.fileDriven`, défaut pour les nouveaux assistants)** :
  - `fs_ls`, `fs_glob`, `fs_read`, `fs_write`, `fs_edit`, `fs_grep`, `fs_delete`
  - Outils d'exécution / test (`sandbox_exec` / `invoke_script`, `noklyr_ssh_exec*`, `noklyr_preview_render`) + `ask_user` (Mode Plan) + outils MCP externes activés.
  - `Code Mode` (`execute_code` + `search_tools`) et `Classic` restent disponibles par assistant.

### 1.2 Découpage en 4 Lots

1. **Lot 1 — Correctifs rapides + Fondations (ce lot)**
   - Documentation de la spec globale (`docs/file-driven-overhaul.md`).
   - Corrections UX & Overflows (carte `MiniGamesView`, barre Storage, audit 360dp / font scale ×1.3).
   - Refonte MCP OAuth2 : instance `McpOAuthSession` unique partagée, verrou single-flight anti-rotation concurrente, refresh silencieux (démarrage, reprise, avant appel, écran serveurs), détection `offline_access`, fallback refresh sans `resource` / Basic auth, 4ᵉ état UI `refreshable`, et saisie manuelle `Client ID` / `Client Secret` / `Scopes` quand DCR (RFC 7591) n'est pas supporté.
   - Refonte S3 complète : `bucket` optionnel, discovery `ListAllMyBuckets`, navigation 2 niveaux Compte → Buckets → Objets, pagination `ContinuationToken`, création bucket/dossier, téléchargement/partage, édition profil, outils agent + miroir Rust dans `server/noklyr-mcp`.
   - Fondation VFS hybride (`WorkspaceStore`, montages `/s3/`, `/nodes/`, `/companion/`, routeur `NoklyrVfs`, migration idempotente depuis Drift, `FileDrivenToolHost` + mode `ToolCallingMode.fileDriven`).

2. **Lot 2 — Sandbox, Auto-test, SOUL & Skills**
   - Sandbox unifié sur le workspace : QuickJS / JavaScriptEngine natif + runtime Python **Pyodide WASM téléchargeable à la demande** (0 Mo dans l'AAB Play Store, compatible AGP 9.3.1, 100 % hors-ligne une fois téléchargé avec VFS monté) + WebView headless refondu (scénarios async clic/attente/assert, capture complète de `console.log`/`warn`/`error`, service des fichiers locaux sur `https://noklyr.local/`, retour direct du screenshot à l'agent multimodal) + shell `sh` ancré dans le workspace + délégation SSH/Companion.
   - **SOUL** cascade à 3 niveaux (`/SOUL.md` global → `/projects/<projet>/SOUL.md` → supplément assistant), éditeur dédié, presets, aperçu du prompt assemblé, édition agent sous confirmation.
   - **Skills** format Claude Code (`/skills/<nom>/SKILL.md` avec frontmatter YAML, chargement progressif, import URL GitHub / ZIP / `.md` local, éditeur intégré, catalogue starter, invocation `/nom-skill`).

3. **Lot 3 — Mode Plan, Timeline & Navigation 4 onglets**
   - **Mode Plan** (4ᵉ mode `Plan` + `/plan`) : lecture seule sauf écriture dans `/plans/<slug>.md`, outil interactif `ask_user` persistant en base (QCM / choix multiples / texte libre), bouton « Approuver & Exécuter ».
   - **Timeline chronologique étape par étape** : cartes individuelles repliables (plus tout replier/déplier) avec previews inline riches (diffs colorés, HTML/SVG/Mini-Games/screenshots sandbox, logs/JSON en streaming).
   - **Navigation simplifiée en 4 onglets** : `Agent` (accueil par défaut) · `Workspace` (fichiers VFS, SOUL, Skills, Plans, Mini-Apps & Cockpit/Mini-Tools) · `Infra` (`SSH` | `S3` | `Companion`) · `Réglages` (Assistants, MCP/OAuth, Clés/Vault, Automations, Runtimes Sandbox, Thème) + onboarding guidé en 3 étapes.

4. **Lot 4 — Nodes SSH Parité Termius (sans Mosh) & SFTP**
   - Groupes/dossiers avec héritage de config.
   - Auth multi-méthodes (clé + passphrase + mot de passe + Keyboard-Interactive/2FA + certificats).
   - Chaîne de bastions multi-sauts + proxy HTTP/SOCKS5.
   - Port Forwarding actif (`-L` Local, `-R` Remote, `-D` SOCKS5).
   - SSH Agent Forwarding, KeepAlive & timeout, variables d'environnement, commande/snippet de démarrage.
   - Options terminal (`TERM`, thème, police, encodage), explorateur SFTP UI + montage VFS `/nodes/<node>/` complet, import/export `~/.ssh/config`.
