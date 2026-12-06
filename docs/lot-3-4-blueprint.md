# Lots 3 & 4 — Blueprint d'exécution (contrats figés)

Décisions d'architecture et contrats déjà mergés dans l'arbre au moment du découpage.
Tout agent qui touche ces contrats doit les **consommer**, jamais les redéfinir.

## Fondations livrées (commit de ce lot, avant délégation)

| Contrat | Fichier | État |
| --- | --- | --- |
| 4ᵉ mode `ToolCallingMode.plan` (+ cycle `File → Code → Classic → Plan`) | `lib/domain/models/noklyr_models.dart` | ✅ |
| `SshAuthKind.keyboardInteractive` | idem | ✅ |
| `SshProxyKind`, `SshProxyConfig`, `SshForwardType`, `SshPortForward` | idem | ✅ |
| `SshNode` : `groupId`, `jumpChainNodeIds`, `proxy`, `forwards`, `env`, `startCommand`, `termType`, `keepAliveSeconds`, `connectTimeoutSeconds`, `agentForwarding`, `extraPassword` | idem | ✅ |
| `SshGroup`, `SshGroupDefaults` (héritage nearest-wins) | idem | ✅ |
| `PlanQuestion`, `PlanQuestionKind`, `PlanQuestionStatus` | idem | ✅ |
| Drift **v27** : `ssh_groups_table`, `plan_questions_table`, 11 colonnes `ssh_nodes_table` | `lib/data/services/noklyr_database.dart` + `.g.dart` | ✅ régénéré |
| `VfsAccessLock.readOnlyExcept(allowedWritePrefixes: ['/plans/'])` | `lib/data/vfs/vfs_models.dart` | ✅ |
| Timeline : `RunToolExecution(ToolExecutionMetadata)` (statut, diff, screenshot, runtime, erreurs typées) | `lib/data/harness/harness_engine.dart` | ✅ (Lot 2) |
| `AppDocs` : vocabulaire 4 onglets + section `planmode` + `ask_user` | `lib/data/services/app_docs.dart` | ✅ (gelé pour les agents) |

## Découpage de la suite

| Workstream | Contenu | État |
| --- | --- | --- |
| **WS-A — Lot 3.1 Mode Plan** | `plan_service`, `plan_question_repository`, `ask_user` persisté, verrou `/plans/`, fin de tour `awaitingUserInput`, `/plan <objectif>`, carte de question, CTA « Approuver & Exécuter », 4ᵉ segment | ✅ livré — `test/plan_mode_test.dart` (6), `test/plan_question_repository_test.dart` (5) |
| **WS-B — Lot 3.2 Timeline** | cartes d'étape indépendantes + Tout déplier/replier + diff coloré / screenshot / logs / erreurs typées | ✅ livré — `test/timeline_steps_test.dart` (5) |
| **WS-C — Lot 3.3 Navigation 4 onglets** | `Agent` · `Workspace` · `Infra` · `Réglages` + onboarding 3 étapes | ✅ livré — `test/shell_navigation_test.dart` (8), e2e `widget_test.dart` réécrit |
| **WS-D — Lot 4.1 Socle SSH** | proxy HTTP/SOCKS5, chaîne multi-sauts, keepalive/timeout, keyboard-interactive, agent forwarding, forwarding `-L/-R/-D`, groupes + héritage, persistance, **parité outils IA** | ✅ livré — `test/local_tools_ssh_test.dart` (8) |
| **WS-E — Lot 4.2 UI SSH** | arbre de groupes, panneaux avancés du node, explorateur SFTP, import/export `~/.ssh/config` | ✅ livré — `test/ssh_nodes_ui_test.dart` (3), `ssh_config_io_test` (12), `sftp_browser_service_test` (11) |

### Ce qui a été mesuré

- `flutter analyze --no-pub` : **0 issue**.
- `flutter test` complet : **550 passed / 6 skipped**, y compris les migrations v12→v27 et les
  simulations legacy mises à jour pour les colonnes v27.
- Non-vacuité Mode Plan : forcer `planAccessLock()` en `unrestricted()` fait échouer **6 tests**
  (verrou, catalogue, refus `fs_write`, `ask_user`, fin de tour) ; restauration vérifiée.


## Limite connue (à ne pas maquiller)

`dartssh2 4.2.0` ne sait pas présenter de **certificat OpenSSH** (`*-cert.pub`) : l'auth
par certificat de la spec Termius n'est **pas** implémentée. Ne pas simuler un succès ;
l'auth disponible est clé (+passphrase), mot de passe, keyboard-interactive/2FA.

## Règles d'exécution

- UI en **français**, `package:material_ui/material_ui.dart` (jamais `flutter/material.dart`).
- ≤ 300 lignes par fichier quand c'est possible, zéro `TODO`, imports triés.
- Aucune dépendance ajoutée, aucun `pubspec` modifié, pas de `build_runner` (schéma déjà généré).
- Aucun `git commit` par les agents ; l'orchestrateur relit les diffs.
- Preuve obligatoire : `flutter analyze --no-pub` **0 issue** + tests ciblés verts + mutation de
  non-vacuité sur le nouveau garde-fou.
