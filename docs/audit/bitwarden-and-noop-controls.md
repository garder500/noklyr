# Audit — bouton « Depuis Bitwarden » + contrôles sans effet

Statut : analyse statique, chaque point listé a été lu dans le code. Aucun fichier source modifié.

---

## 1. « Depuis Bitwarden » — comportement réel

`apps/mobile/lib/ui/features/nodes/views/add_node_view.dart:326-377`

```dart
Future<void> _importFromBitwardenClipboard() async {
  final clip = await Clipboard.getData(Clipboard.kTextPlain);
  final raw = (clip?.text ?? '').trim();
  if (raw.isEmpty || !raw.contains('BEGIN ')) {
    setState(() {
      _showPastePem = true;                    // ← même état que « Coller PEM »
      _keyActionError = 'Copiez votre clé privée depuis Bitwarden puis ...';
    });
    return;
  }
  ...
  await Clipboard.setData(const ClipboardData(text: ''));   // ← efface TOUT le presse-papiers
}
```

**Il n'y a aucune intégration Bitwarden.** Le bouton lit le presse-papiers ; si le texte ne contient
pas `BEGIN `, il bascule `_showPastePem` sur `true` — exactement l'état produit par le bouton
« Coller PEM » (`:965-972`). Les deux boutons sont donc visuellement interchangeables, ce qui explique
l'impression de « switch et rien de plus ».

Trois défauts distincts :

1. **Aucune action Bitwarden** : pas d'intent vers l'app, pas d'API, pas d'autofill. Le libellé
   promet une intégration qui n'existe pas.
2. **Effacement du presse-papiers sans consentement** (`:352`) : tout le contenu est remplacé par une
   chaîne vide, pas seulement la clé.
3. **La passphrase est validée puis jetée** : `nodes_view_model.dart:204-219` appelle
   `SshKeyGenerator.inspectPem(privateKeyPem, passphrase:)` puis `addKey(...)` **sans** passer la
   passphrase. Et `ssh_service.dart:450` fait `SSHKeyPair.fromPem(key.privateKeyPem)` sans passphrase.
   → Une clé chiffrée est importée « avec succès », puis échoue à la connexion SSH. **P0.**

## 2. Options d'intégration Bitwarden — verdict

| Option | Faisabilité | Verdict |
|---|---|---|
| **(a) Autofill Android** | Bitwarden autofill ne remplit que identifiant / mot de passe / TOTP, pas les champs personnalisés | ❌ Ne peut pas remplir un PEM |
| **(b) Intent / deep link vers l'app Bitwarden** | Aucune API publique d'export d'item ; seulement `bitwarden://my_vault` (ouverture du coffre) | ⚠️ Utile comme raccourci, pas comme import |
| **(c) API directe Bitwarden / Vaultwarden** | Techniquement possible : `/identity/connect/token` → `/api/sync` → `/api/ciphers`, dérivation PBKDF2/Argon2id → HKDF, AES-256-CBC + HMAC côté client (`pointycastle`, `cryptography`, `argon2`) | ⚠️ 3-5 j, exige email + mot de passe maître + URL serveur + TOTP, surface de sécurité réelle. Pas pour la v1 |
| **(d) Correctif honnête** | Renommer le bouton, feuille de guidance avec état du presse-papiers en direct, « Ouvrir Bitwarden », focus du champ PEM, confirmation avant purge | ✅ **Recommandé** |

### Flux recommandé pour (d)

1. CTA renommé : **« Coller depuis Bitwarden »** (ou « Importer une clé… » avec choix explicite).
2. Ouverture d'une feuille qui :
   - vérifie le presse-papiers en direct et affiche l'état : `PEM détecté` / `Aucun PEM dans le presse-papiers` ;
   - si PEM : bouton **« Importer »** actif ;
   - si absent : bouton **« Ouvrir Bitwarden »** (intent `com.x8bit.bitwarden` + repli Play Store),
     étapes numérotées (copier la clé privée), et champ PEM visible/focus ;
   - si la clé est chiffrée : champ passphrase obligatoire, **stockée** avec la clé.
3. Case à cocher « Vider le presse-papiers après import » — jamais implicite.
4. Accepter les clés `OPENSSH PRIVATE KEY` **et** `RSA/EC PRIVATE KEY` via `SshKeyGenerator.inspectPem`.

Fichiers à modifier : `add_node_view.dart`, `ssh_key_generator.dart` (normalisation/extraction),
`nodes_view_model.dart` + `nodes_repository.dart` + table Drift (persister la passphrase, idéalement
via `flutter_secure_storage` et non en clair en base), `ssh_service.dart` (l'utiliser),
`vault_view.dart` (router l'import par le même chemin validé), `AndroidManifest.xml`
(`<queries><package android:name="com.x8bit.bitwarden"/></queries>`).

## 3. Contrôles sans effet / trompeurs

| # | Fichier:ligne | Contrôle | Comportement réel | Sév. |
|---|---|---|---|---|
| 1 | `add_node_view.dart:326,973` | « Depuis Bitwarden » | Aucune intégration ; bascule le panneau PEM ; vide le presse-papiers | **P0** |
| 2 | `nodes_view_model.dart:204-219` + `ssh_service.dart:450` | Import de clé chiffrée | Passphrase validée puis jetée → succès affiché, échec SSH plus tard | **P0** |
| 3 | `vault_view.dart:43-115` | « + Import » (Vault) | Aucune validation : `addKey` direct, dropdown d'algorithme purement cosmétique, clé malformée/publique acceptée | P1 |
| 4 | `ssh_terminal_view.dart:132-134, 324, 352+` | Barre d'accessoires (Esc/Tab/flèches) + snippets | `_sendRaw` retourne silencieusement si `sessionFor()` est nul ; les touches paraissent actives hors session | P1 |
| 5 | `add_node_view.dart:222-231` | « Scanner QR / Photo » | `catch (_) {}` : toute erreur (caméra refusée, OCR vide) est avalée, aucun retour | P1 |
| 6 | `vault_view.dart:595-614` | Domaine / « Configurer » assistant / Wake Word | `catch (_) {}` sur les trois : échec = aucune réaction visible | P1 |
| 7 | `node_metrics_dashboard.dart:63-69` | Pilule « Auto 5s » | Le polling est **inactif** mais le libellé suggère un rafraîchissement automatique ; il faut taper pour démarrer | P2 |
| 8 | `qr_hub_view.dart:99-101` | « Generate QR Code » | Champ vide → `return` silencieux, aucun feedback | P2 |
| 9 | `automations_view.dart:90-145` | « Dictate » / « Auto-Date » | `catch (_) {}` : micro refusé ou extraction vide = rien | P2 |
| 10 | `mini_games_view.dart:376-379`, `mini_map_view.dart` | Suppression | Suppression immédiate sans confirmation ni annulation | P2 |

### Recommandation transversale

Les six `catch (_) {}` (points 5, 6, 9) et les `return` silencieux (8) sont la même classe de défaut :
**l'utilisateur ne peut pas distinguer « rien à faire » de « ça a échoué »**. Un helper commun
`runGuarded(context, action)` qui affiche un `NoklyrErrorBanner`/SnackBar sur exception réglerait
l'ensemble d'un coup, plutôt que six correctifs isolés.
