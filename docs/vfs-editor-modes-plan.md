# Noklyr — éditeur VFS, VFS unifié, Agent épuré

Plan d'exécution (3 lots indépendants). Base : `main` @ `c72b7a8`.

## Lot A — Éditeur de code + lint + normalisation au save

**Nouveau service (pur Dart, zéro dépendance)**
`lib/data/workspace/code_formatter.dart`
- `CodeLanguage detectLanguage(path, content)` : json, yaml, toml, markdown, html, css, js, plain (extension + sniffing).
- `LintReport lint(path:, content:)` → `List<LintFinding(line, severity, code, message)>` : JSON invalide (position), espaces de fin de ligne, tabulations mélangées, CRLF, lignes > 200 car., fences Markdown non fermées, indentation impaire à l'intérieur de blocs.
- `String format(path:, content:)` : JSON via `JsonEncoder.withIndent('  ')`, Markdown (espaces de fin, blocs vides > 2, fences), HTML/CSS/JS/YAML/TOML par réindentation déterministe (tokenizer bracelet/chaîne, pas de parseur complet) ; **jamais d'échec silencieux** : en cas d'entrée invalide, renvoie l'entrée inchangée et le lint porte l'erreur.
- `String normalizeForSave(path:, content:)` : LF obligatoire, suppression des espaces de fin, tabulations → 2 espaces pour les formats structurés, un seul saut de ligne final, suppression des lignes vides en fin de fichier, puis **recompression** (`CodeSaveProfiles.of(path).compact`) sur les artefacts/minigames : JSON/`*.lock` compactés, CSS/JS/HTML minifiés sans toucher aux chaînes ni aux littéraux de gabarit.

**Widget partagé**
`lib/ui/core/widgets/noklyr_code_editor.dart` — `NoklyrCodeEditor(path, initialText, readOnly, onSave)`
- Barre : nom du fichier + langage détecté, bouton **`Lint / Formater`** (manuel uniquement — aucun formatage pendant la frappe), compteur de diagnostics, `Enregistrer`.
- Le bouton formate **l'affichage seulement** (aucune écriture) ; `Enregistrer` passe par `normalizeForSave` puis `onSave`.
- Feuille de diagnostics (tap → ligne concernée), bandeau « normalisé » après save.

**Câblage**
- `workspace_files_view.dart` : un fichier texte s'ouvre dans l'éditeur ; écriture via `NoklyrVfs.write` (donc `AUTO/CONFIRM/DENY` et verrou Plan Mode respectés) ; `readOnly` si la politique de write est `deny`.
- `soul_editor_view.dart` et `skills_view.dart` réutilisent `NoklyrCodeEditor`.

**Tests** : `test/code_formatter_test.dart` (format/lint/normalize/minify, JSON invalide intact),
`test/code_editor_widget_test.dart` (Lint ne sauve pas ; Save normalise : espaces de fin + CRLF),
`test/workspace_editor_policy_test.dart` (Plan Mode → write refusé, fichier `/plans/x.md` accepté).

## Lot B — Une seule API fichiers (`fs_*`) sur tous les modes

| Mode | Avant | Après |
|---|---|---|
| `File` | `fs_*` + outils choisis | inchangé |
| `Code` | `execute_code` + `search_tools` ; SDK sans `noklyr.fs` | catalogue **toujours figé à 2** ; SDK expose `noklyr.fs.{ls,glob,read,write,edit,grep,delete}` |
| `Classic` | 101 outils, pas de `fs_*` | `fs_*` + outils métier ; doublons S3 retirés (102) |

- `FileDrivenToolHost.catalog` : `_fsTools` exposés en `File` et `Classic` (tri alphabétique conservé) ;
  en `Code` le catalogue reste `execute_code` + `search_tools` et les primitives passent par le SDK.
- `CodeModeCatalog._builtinRoutes` : `fs_ls → noklyr.fs.ls`, `fs_glob → …glob`, `fs_read`, `fs_write`, `fs_edit`, `fs_grep`, `fs_delete`. Le catalogue externe reste figé à `execute_code` + `search_tools` (prompt caching intact).
- **Doublons supprimés** (couverts par `fs_*` sur `/s3/…`, même moteur de politiques) :
  `noklyr_s3_list`, `noklyr_s3_read_text`, `noklyr_s3_write_text`, `noklyr_s3_patch_text`,
  `noklyr_s3_delete`, `noklyr_list_buckets` → **-6**, `+7` = **102 outils**.
  Conservés car non représentables en VFS : `noklyr_s3_presign_url`, `noklyr_add_s3_bucket`,
  `noklyr_update_s3_bucket`, `noklyr_delete_s3_bucket`, `device_files_*` (stockage du téléphone, pas de mount `/device`), `noklyr_artifacts` (scopes BDD), minigames (validation), memory (clé/valeur chiffré).
- Tous les chemins passent par `NoklyrVfs` → mêmes règles `AUTO/CONFIRM/DENY`, verrou Plan Mode identique.
- **Tests** : `test/vfs_mode_parity_test.dart` (les 3 modes listent `fs_*`, bindings Code contiennent `noklyr.fs.*`, write refusé en Plan Mode sur les 3 chemins, `/plans/x.md` accepté), mise à jour des tests S3 existants.

## Lot C — Écran Agent épuré

```
┌──────────────────────────────────────────────┐
│ ☰   ‹DeepSeek · deepseek-flash ›   1%·13k/1M ⋮│   header 1 ligne (pill + jauge)
├──────────────────────────────────────────────┤
│                                              │
│              timeline (max de hauteur)       │
│                                              │
├──────────────────────────────────────────────┤
│ ✚   Votre message…                      ➤    │   composer 1 ligne au repos
└──────────────────────────────────────────────┘
```
- **Header fusionné** : plus de double rangée de cartes d'endpoints. Pill assistant/modèle (tap → sélecteur), jauge contexte `N% · used/window` (tap → feuille contexte : fenêtre, cache hit, compaction manuelle/auto), menu `⋮` (conversations, nouveau fil, réglages).
- **Composer 1 ligne** : `+` ouvre une feuille regroupant *Pièces jointes* (image/fichier, micro), *Mode d'exécution* (`Auto/Policy/Ask/Plan`), *Mode d'outils* (`File/Code/Classic`), *MCP*. Champ extensible à la frappe (1→5 lignes), bouton Envoyer/Stop.
- **Plus de rangée permanente** `deepseek-flash · Auto · File · 1% · 📎 · 🎤`.
- Clés stables conservées : `composer-send`, `composer-attach`, `composer-model`, `composer-context` ; nouvelles : `composer-plus`, `agent-header-context`.
- **Tests** : `test/agent_header_test.dart` (header = 1 rangée, jauge `N%` cohérente avec `ContextMeter`, tap → feuille), `composer_layout_test.dart` (1 rangée au repos quel que soit l'écran, `+` ouvre la feuille), mise à jour de `widget_test.dart` / `safe_area_and_theme_test.dart`.

## Vérification commune

`export PATH=/home/jeremy/development/flutter/bin:/run/current-system/sw/bin:$PATH`
`flutter analyze --no-pub` → `No issues found!` · `flutter test --reporter failures-only --timeout 120s` → 0 échec.
Aucune mutation laissée sur disque (`grep -rn MUTATION lib test` vide), pas de `dart format` global.