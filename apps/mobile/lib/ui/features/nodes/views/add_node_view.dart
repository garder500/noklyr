import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/pem_clipboard_probe.dart';
import 'package:noklyr/data/services/ssh_key_generator.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/domain/models/ssh_quick_import.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/guarded_action.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/tofu_dialog.dart';
import 'package:noklyr/ui/features/nodes/widgets/ssh_advanced_settings.dart';

/// Choix d'authentification proposé par la vue (3ᵉ option Termius).
enum _AuthChoice { key, password, keyboardInteractive }

/// Guided SSH Node creator & editor with minimal essential fields, inline
/// Ed25519 key generation/PEM import, step-by-step connection diagnostics with
/// 1-tap TOFU trust, and a collapsed-by-default Private Network / VPN section.
class AddNodeView extends StatefulWidget {
  const AddNodeView({
    super.key,
    required this.viewModel,
    this.initialNode,
  });

  final NodesViewModel viewModel;
  final SshNode? initialNode;

  @override
  State<AddNodeView> createState() => _AddNodeViewState();
}

class _AddNodeViewState extends State<AddNodeView> {
  final _formKey = GlobalKey<FormState>();
  final _quickImportCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '22');
  final _userCtrl = TextEditingController(text: 'root');
  final _passwordCtrl = TextEditingController();
  final _pemCtrl = TextEditingController();
  final _pemPassphraseCtrl = TextEditingController();
  // Owned by the State (not by the Bitwarden sheet) so they outlive the sheet's
  // exit transition, which keeps rebuilding its TextFields after the future
  // completes; disposing them there threw "FocusNode used after being disposed".
  final _pemFocus = FocusNode();
  final _pemPassphraseFocus = FocusNode();
  final _tunnelPortCtrl = TextEditingController(text: '2222');
  final _tagsCtrl = TextEditingController();

  _AuthChoice _authChoice = _AuthChoice.key;
  String? _selectedKeyId;
  bool _obscurePassword = true;
  bool _showPastePem = false;
  bool _importingPem = false;
  bool _generatingKey = false;
  String? _keyActionError;
  String? _newlyGeneratedPubKey;

  SshAccessMode _accessMode = SshAccessMode.direct;
  String? _jumpHostNodeId;
  bool _showAdvancedNetwork = false;
  int _tunnelCmdTab = 0;

  /// Dernier état valide émis par le panneau « Avancé » (proxy, chaîne,
  /// redirections, env, démarrage, TERM, 2FA).
  SshNode? _advancedNode;

  bool _testing = false;
  SshConnectionDiagnosticResult? _diagResult;
  String? _trustedTargetFp;
  String? _trustedJumpFp;
  bool _saving = false;

  bool get _usePrivateKey => _authChoice == _AuthChoice.key;

  bool get _isEdit => widget.initialNode != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialNode;
    final keys = widget.viewModel.keys;
    if (initial != null) {
      _labelCtrl.text = initial.label;
      _hostCtrl.text = initial.host;
      _portCtrl.text = initial.port.toString();
      _userCtrl.text = initial.username;
      _authChoice = switch (initial.authKind) {
        SshAuthKind.password => _AuthChoice.password,
        SshAuthKind.keyboardInteractive => _AuthChoice.keyboardInteractive,
        _ => _AuthChoice.key,
      };
      _selectedKeyId = initial.sshKeyId ?? (keys.isNotEmpty ? keys.first.id : null);
      _passwordCtrl.text = initial.password ?? '';
      _accessMode = initial.accessMode;
      _jumpHostNodeId = initial.jumpHostNodeId;
      _tunnelPortCtrl.text = (initial.tunnelRemotePort ?? 2222).toString();
      _tagsCtrl.text = initial.tags.join(', ');
      _trustedTargetFp = initial.hostKeyFingerprint;
      _showAdvancedNetwork = initial.accessMode != SshAccessMode.direct;
      _advancedNode = initial;
    } else if (keys.isNotEmpty) {
      _selectedKeyId = keys.first.id;
    }
    _advancedNode ??= SshNode(
      id: 'draft',
      label: '',
      host: '',
      username: '',
      authKind: SshAuthKind.ed25519Key,
      createdAt: DateTime.now(),
    );
  }

  @override
  void dispose() {
    _quickImportCtrl.dispose();
    _labelCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _passwordCtrl.dispose();
    _pemCtrl.dispose();
    _pemPassphraseCtrl.dispose();
    _pemFocus.dispose();
    _pemPassphraseFocus.dispose();
    _tunnelPortCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  String _deriveLabel() {
    final explicit = _labelCtrl.text.trim();
    if (explicit.isNotEmpty) return explicit;
    final host = _hostCtrl.text.trim();
    final user = _userCtrl.text.trim();
    if (user.isNotEmpty && host.isNotEmpty) return '$user@$host';
    return host.isNotEmpty ? host : 'ssh-node';
  }

  SshAuthKind _resolvedAuthKind(List<SshKeyRecord> keys) {
    if (_authChoice == _AuthChoice.password) return SshAuthKind.password;
    if (_authChoice == _AuthChoice.keyboardInteractive) {
      return SshAuthKind.keyboardInteractive;
    }
    final key = keys.where((k) => k.id == _selectedKeyId).firstOrNull;
    if (key != null && key.algorithm.toLowerCase().contains('ed25519')) {
      return SshAuthKind.ed25519Key;
    }
    return SshAuthKind.rsaKey;
  }

  SshNode _buildDraftNode(List<SshKeyRecord> keys) {
    final existing = widget.initialNode;
    final port = int.tryParse(_portCtrl.text.trim()) ?? 22;
    final tunnelPort = _accessMode == SshAccessMode.reverseTunnel
        ? (int.tryParse(_tunnelPortCtrl.text.trim()) ?? 2222)
        : null;
    final tags = _tagsCtrl.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    final authKind = _resolvedAuthKind(keys);
    final base = _advancedNode ??
        existing ??
        SshNode(
          id: 'draft',
          label: '',
          host: '',
          username: '',
          authKind: authKind,
          createdAt: DateTime.now(),
        );

    return base.copyWith(
      label: _deriveLabel(),
      host: _hostCtrl.text.trim(),
      port: port,
      username: _userCtrl.text.trim(),
      authKind: authKind,
      sshKeyId: _usePrivateKey ? _selectedKeyId : null,
      clearSshKey: !_usePrivateKey,
      password: _usePrivateKey ? null : _passwordCtrl.text,
      tags: tags,
      hostKeyFingerprint: _trustedTargetFp ?? existing?.hostKeyFingerprint,
      accessMode: _accessMode,
      jumpHostNodeId:
          _accessMode == SshAccessMode.direct ? null : _jumpHostNodeId,
      clearJumpHost: _accessMode == SshAccessMode.direct,
      tunnelRemotePort: tunnelPort,
      clearTunnelRemotePort: _accessMode != SshAccessMode.reverseTunnel,
      clearGroup: false,
    );
  }

  void _applyQuickImport(String raw) {
    final parsed = parseSshQuickImport(raw);
    if (!parsed.hasAnyField) return;
    setState(() {
      if (parsed.label != null && parsed.label!.isNotEmpty) {
        _labelCtrl.text = parsed.label!;
      }
      if (parsed.host != null && parsed.host!.isNotEmpty) {
        _hostCtrl.text = parsed.host!;
      }
      if (parsed.port != null) {
        _portCtrl.text = parsed.port.toString();
      }
      if (parsed.username != null && parsed.username!.isNotEmpty) {
        _userCtrl.text = parsed.username!;
      }
      _diagResult = null;
    });
  }

  Future<void> _openQuickImportSheet() async {
    await showNoklyrSheet<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final cs = Theme.of(sheetCtx).colorScheme;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NoklyrSectionHeader(
                title: sheetCtx.tr(
                  'Importer une commande SSH ou QR',
                  'Import SSH command or QR',
                ),
              ),
              const SizedBox(height: 4),
              Text(
                sheetCtx.tr(
                  'Collez ssh user@host -p 2222 ou un bloc ~/.ssh/config',
                  'Paste ssh user@host -p 2222 or a ~/.ssh/config block',
                ),
                style: Theme.of(sheetCtx)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _quickImportCtrl,
                maxLines: 3,
                autofocus: true,
                style: NoklyrTheme.monoStyle(sheetCtx, fontSize: 12)
                    .copyWith(color: cs.onSurface),
                decoration: const InputDecoration(
                  hintText: 'ssh deploy@100.64.0.12 -p 2222',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final noQrMsg = sheetCtx.tr(
                          'Aucun QR code ni texte détecté dans la photo.',
                          'No QR code or text detected in photo.',
                        );
                        final scanErrPrefix = sheetCtx.tr(
                          'Scan QR / photo impossible',
                          'QR / photo scan failed',
                        );
                        final mlKit = MlKitToolsService();
                        await runGuarded(
                          sheetCtx,
                          () async {
                            final path = await mlKit.capturePhoto();
                            if (path == null) return;
                            final codes =
                                await mlKit.scanBarcodeFromFile(path);
                            String extracted =
                                codes.isNotEmpty ? codes.first.rawValue : '';
                            if (extracted.trim().isEmpty) {
                              final ocr = await mlKit.ocrFromFile(path);
                              extracted = ocr.text;
                            }
                            if (extracted.trim().isEmpty) {
                              if (!sheetCtx.mounted) return;
                              ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                SnackBar(content: Text(noQrMsg)),
                              );
                              return;
                            }
                            _quickImportCtrl.text = extracted.trim();
                            setSheetState(() {});
                          },
                          errorPrefix: scanErrPrefix,
                        );
                      },
                      icon: const Icon(Icons.qr_code_scanner, size: 16),
                      label: Text(
                        sheetCtx.tr('Scanner QR / Photo', 'Scan QR / Photo'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        _applyQuickImport(_quickImportCtrl.text);
                        Navigator.of(sheetCtx).pop();
                      },
                      child: Text(sheetCtx.tr('Appliquer', 'Apply')),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _generateEd25519Key() async {
    if (_generatingKey) return;
    setState(() {
      _generatingKey = true;
      _keyActionError = null;
    });
    try {
      final hostPart =
          _hostCtrl.text.trim().isEmpty ? 'server' : _hostCtrl.text.trim();
      final key = await widget.viewModel.generateEd25519Key(
        label: '$hostPart-ed25519',
        comment: 'noklyr-$hostPart',
      );
      if (mounted) {
        setState(() {
          _selectedKeyId = key.id;
          _showPastePem = false;
          _newlyGeneratedPubKey = key.publicKeyOpenSsh;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _keyActionError = e.toString());
    } finally {
      if (mounted) setState(() => _generatingKey = false);
    }
  }

  /// Imports [pem] through the exact same view-model path as the manual paste
  /// form (`importPrivateKey`, which validates & inspects the key).
  Future<SshKeyRecord> _importPem(String pem, String passphrase) {
    final hostPart =
        _hostCtrl.text.trim().isEmpty ? 'imported' : _hostCtrl.text.trim();
    final pass = passphrase.trim();
    return widget.viewModel.importPrivateKey(
      label: '$hostPart-key',
      privateKeyPem: pem,
      passphrase: pass.isEmpty ? null : pass,
    );
  }

  Future<void> _importPastedPem() async {
    if (_importingPem) return;
    final pemErrPrefix = context.tr(
      'Clé PEM invalide ou protégée',
      'Invalid or encrypted PEM key',
    );
    setState(() {
      _importingPem = true;
      _keyActionError = null;
    });
    try {
      final key = await _importPem(_pemCtrl.text, _pemPassphraseCtrl.text);
      if (mounted) {
        setState(() {
          _selectedKeyId = key.id;
          _showPastePem = false;
          _pemCtrl.clear();
          _pemPassphraseCtrl.clear();
          _newlyGeneratedPubKey = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _keyActionError = '$pemErrPrefix : $e');
      }
    } finally {
      if (mounted) setState(() => _importingPem = false);
    }
  }

  Future<void> _copyText(String text, String toast) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(toast),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Honest Bitwarden import: inspects the LIVE clipboard, imports only on an
  /// explicit « Importer » tap, and never wipes the clipboard silently (the
  /// checkbox is visible and its effect is announced).
  ///
  /// Noklyr has no `launchApp(package)` channel method (the device harness only
  /// exposes url/maps/dial/sms/email/whatsapp intents), so Bitwarden cannot be
  /// launched from here: the sheet guides the user and focuses the paste field.
  Future<void> _openBitwardenImportSheet() async {
    final pasteFirstMsg = context.tr(
      'Collez d’abord une clé privée.',
      'Paste a private key first.',
    );
    final importedWipedMsg = context.tr(
      'Clé importée dans le Vault · presse-papiers effacé',
      'Key imported into Vault · clipboard cleared',
    );
    final importedKeptMsg = context.tr(
      'Clé importée dans le Vault · presse-papiers conservé',
      'Key imported into Vault · clipboard preserved',
    );
    final invalidKeyPrefix = context.tr(
      'Clé invalide ou protégée',
      'Invalid or encrypted key',
    );
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final clipboardText = (clip?.text ?? '').trim();
    final detection = PemClipboardProbe.classify(clipboardText);

    final pemFocus = _pemFocus;
    final passphraseFocus = _pemPassphraseFocus;
    if (detection.pem.isNotEmpty && _pemCtrl.text.trim().isEmpty) {
      _pemCtrl.text = detection.pem;
    }

    var busy = false;
    var clearClipboard = true;
    String? sheetError;

    Future<void> doImport(
      BuildContext sheetCtx,
      StateSetter setSheetState,
    ) async {
      final pem = _pemCtrl.text.trim();
      if (pem.isEmpty) {
        setSheetState(() => sheetError = pasteFirstMsg);
        return;
      }
      setSheetState(() {
        busy = true;
        sheetError = null;
      });
      try {
        final wipe = clearClipboard;
        final key = await _importPem(pem, _pemPassphraseCtrl.text);
        if (wipe) {
          await Clipboard.setData(const ClipboardData(text: ''));
        }
        if (!mounted) return;
        setState(() {
          _selectedKeyId = key.id;
          _showPastePem = false;
          _pemCtrl.clear();
          _pemPassphraseCtrl.clear();
          _newlyGeneratedPubKey = key.publicKeyOpenSsh;
        });
        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(wipe ? importedWipedMsg : importedKeptMsg)),
        );
      } catch (e) {
        if (!sheetCtx.mounted) return;
        setSheetState(() {
          busy = false;
          sheetError = '$invalidKeyPrefix : $e';
        });
      }
    }

    await showNoklyrSheet<void>(
        context: context,
        builder: (sheetCtx) => StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final cs = Theme.of(sheetCtx).colorScheme;
            final sem = NoklyrTheme.semantic(sheetCtx);
            final canImport = detection.canImport;
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 18,
                        color: sem.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sheetCtx.tr(
                            'Importer depuis Bitwarden',
                            'Import from Bitwarden',
                          ),
                          style: Theme.of(sheetCtx).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: canImport ? sem.surfaceElevated : sem.dangerBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: canImport
                            ? sem.borderSubtle
                            : sem.danger.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          canImport
                              ? Icons.check_circle_outline
                              : Icons.info_outline,
                          size: 16,
                          color: canImport ? sem.success : sem.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                detection.label,
                                style: Theme.of(sheetCtx)
                                    .textTheme
                                    .labelMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                detection.detail,
                                style: Theme.of(sheetCtx)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!canImport) ...[
                    const SizedBox(height: 10),
                    Text(
                      sheetCtx.tr(
                        'Ouvrez Bitwarden → l’élément → ⋯ → Copier la clé privée, '
                        'puis revenez ici. Noklyr ne peut pas lancer Bitwarden '
                        'automatiquement : le collage reste manuel.',
                        'Open Bitwarden → item → ⋯ → Copy private key, then '
                        'return here. Noklyr cannot launch Bitwarden '
                        'automatically: pasting stays manual.',
                      ),
                      style: Theme.of(sheetCtx)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pemCtrl,
                    focusNode: pemFocus,
                    maxLines: 4,
                    autofocus: !canImport,
                    onChanged: (_) => setSheetState(() => sheetError = null),
                    style: NoklyrTheme.monoStyle(sheetCtx, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                    decoration: InputDecoration(
                      labelText: sheetCtx.tr(
                        'Clé privée PEM (OpenSSH / RSA / ECDSA)',
                        'PEM Private Key (OpenSSH / RSA / ECDSA)',
                      ),
                      hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _pemPassphraseCtrl,
                    focusNode: passphraseFocus,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: sheetCtx.tr(
                        'Passphrase (optionnel)',
                        'Passphrase (optional)',
                      ),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: clearClipboard,
                    onChanged: busy
                        ? null
                        : (v) =>
                            setSheetState(() => clearClipboard = v ?? false),
                    title: Text(
                      sheetCtx.tr(
                        'Effacer le presse-papiers après l’import',
                        'Clear clipboard after import',
                      ),
                    ),
                    subtitle: Text(
                      sheetCtx.tr(
                        'Recommandé : la clé privée ne reste pas accessible aux '
                        'autres applications.',
                        'Recommended: the private key does not stay readable by '
                        'other apps.',
                      ),
                    ),
                  ),
                  if (sheetError != null) ...[
                    Text(
                      sheetError!,
                      style: Theme.of(sheetCtx)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.error),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      if (canImport)
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () => doImport(sheetCtx, setSheetState),
                            icon: busy
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.vpn_key_rounded, size: 16),
                            label: Text(
                              busy
                                  ? sheetCtx.tr('Import…', 'Importing…')
                                  : sheetCtx.tr('Importer', 'Import'),
                            ),
                          ),
                        )
                      else ...[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () {
                                    if (clipboardText.isEmpty) {
                                      pemFocus.requestFocus();
                                      setSheetState(
                                        () => sheetError = sheetCtx.tr(
                                          'Presse-papiers vide : copiez la clé '
                                          'dans Bitwarden, puis appuyez sur Coller.',
                                          'Clipboard empty: copy the key in '
                                          'Bitwarden, then tap Paste.',
                                        ),
                                      );
                                      return;
                                    }
                                    _pemCtrl.text = clipboardText;
                                    pemFocus.requestFocus();
                                    setSheetState(() => sheetError = null);
                                  },
                            icon: const Icon(Icons.content_paste, size: 16),
                            label: Text(sheetCtx.tr('Coller', 'Paste')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed:
                                busy || _pemCtrl.text.trim().isEmpty
                                    ? null
                                    : () =>
                                        doImport(sheetCtx, setSheetState),
                            child: Text(
                              busy
                                  ? sheetCtx.tr('Import…', 'Importing…')
                                  : sheetCtx.tr('Importer', 'Import'),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );
  }

  Future<void> _installKeyOnServer(String publicKeyOpenSsh) async {
    if (_hostCtrl.text.trim().isEmpty || _userCtrl.text.trim().isEmpty) {
      setState(() {
        _keyActionError = context.tr(
          'Renseignez Hôte et Utilisateur avant d’installer la clé.',
          'Fill in Host and User before installing the key.',
        );
      });
      return;
    }

    final tempPwdCtrl = TextEditingController();
    final pwd = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ctx.tr(
            'Installer la clé sur le serveur',
            'Install key on server',
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctx.tr(
                'Mot de passe SSH temporaire pour ${_userCtrl.text.trim()}@${_hostCtrl.text.trim()} (utilisé une seule fois pour ajouter la clé) :',
                'Temporary SSH password for ${_userCtrl.text.trim()}@${_hostCtrl.text.trim()} (used once to install the key):',
              ),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tempPwdCtrl,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(
                labelText: ctx.tr('Mot de passe SSH', 'SSH password'),
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(tempPwdCtrl.text),
            child: Text(ctx.l10n.actionInstall),
          ),
        ],
      ),
    );
    tempPwdCtrl.dispose();
    if (pwd == null || pwd.isEmpty || !mounted) return;

    await _runRemoteKeyInstall(
      publicKeyOpenSsh: publicKeyOpenSsh,
      temporaryPassword: pwd,
    );
  }

  Future<void> _runRemoteKeyInstall({
    required String publicKeyOpenSsh,
    required String temporaryPassword,
  }) async {
    final installedMsg = context.tr(
      'Clé publique ajoutée dans ~/.ssh/authorized_keys ! Appuyez sur Tester.',
      'Public key added to ~/.ssh/authorized_keys! Tap Test.',
    );
    final notTrustedMsg = context.tr(
      'Empreinte SSH non approuvée.',
      'SSH fingerprint not trusted.',
    );
    final mismatchMsg = context.tr(
      'Bloqué : empreinte SSH différente.',
      'Blocked: SSH fingerprint mismatch.',
    );
    final installErrPrefix = context.tr(
      'Install clé échouée',
      'Key install failed',
    );
    setState(() {
      _testing = true;
      _keyActionError = null;
    });
    try {
      final passwordDraft = _buildDraftNode(widget.viewModel.keys).copyWith(
        authKind: SshAuthKind.password,
        password: temporaryPassword,
      );
      SshNode? jumpNode;
      SshKeyRecord? jumpKey;
      if (passwordDraft.jumpHostNodeId != null) {
        jumpNode = widget.viewModel.allNodes
            .where((n) => n.id == passwordDraft.jumpHostNodeId)
            .firstOrNull;
        if (jumpNode != null) {
          jumpKey = await widget.viewModel.getKeyForNode(jumpNode);
        }
      }

      await widget.viewModel.installPublicKeyOnServer(
        passwordDraft,
        publicKeyOpenSsh: publicKeyOpenSsh,
        trustFingerprint: _trustedTargetFp,
        jumpNode: jumpNode,
        jumpKey: jumpKey,
        jumpTrustFingerprint: _trustedJumpFp ?? jumpNode?.hostKeyFingerprint,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(installedMsg)),
      );
    } on HostKeyFirstSeenException catch (e) {
      if (!mounted) return;
      final trusted = await showTofuFirstSeenDialog(context, e);
      if (trusted && mounted) {
        if (e.isJumpHost) {
          _trustedJumpFp = e.fingerprint;
        } else {
          _trustedTargetFp = e.fingerprint;
        }
        setState(() => _testing = false);
        await _runRemoteKeyInstall(
          publicKeyOpenSsh: publicKeyOpenSsh,
          temporaryPassword: temporaryPassword,
        );
        return;
      }
      setState(() => _keyActionError = notTrustedMsg);
    } on HostKeyMismatchException catch (e) {
      if (!mounted) return;
      final accept = await showTofuMismatchDialog(context, e);
      if (accept && mounted) {
        if (e.isJumpHost) {
          _trustedJumpFp = e.actualFingerprint;
        } else {
          _trustedTargetFp = e.actualFingerprint;
        }
        setState(() => _testing = false);
        await _runRemoteKeyInstall(
          publicKeyOpenSsh: publicKeyOpenSsh,
          temporaryPassword: temporaryPassword,
        );
        return;
      }
      setState(() => _keyActionError = mismatchMsg);
    } catch (e) {
      if (mounted) {
        setState(() => _keyActionError = '$installErrPrefix : $e');
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  bool _validateBeforeAction() {
    if (!_formKey.currentState!.validate()) return false;
    if (_usePrivateKey && (_selectedKeyId == null || _selectedKeyId!.isEmpty)) {
      setState(() {
        _keyActionError = context.tr(
          'Sélectionnez, générez ou collez une clé privée SSH.',
          'Select, generate, or paste an SSH private key.',
        );
      });
      return false;
    }
    if (_accessMode == SshAccessMode.bastion &&
        (_jumpHostNodeId == null || _jumpHostNodeId!.isEmpty)) {
      setState(() {
        _showAdvancedNetwork = true;
        _keyActionError = context.tr(
          'Choisissez un serveur Bastion dans Réseau privé.',
          'Select a Bastion host under Private Network.',
        );
      });
      return false;
    }
    setState(() => _keyActionError = null);
    return true;
  }

  Future<void> _testConnection() async {
    if (_testing || !_validateBeforeAction()) return;
    setState(() {
      _testing = true;
      _diagResult = null;
    });

    try {
      final keys = widget.viewModel.keys;
      final draft = _buildDraftNode(keys);
      final targetKey =
          draft.sshKeyId == null ? null : await widget.viewModel.getKeyForNode(draft);

      SshNode? jumpNode;
      SshKeyRecord? jumpKey;
      if (draft.jumpHostNodeId != null) {
        jumpNode = widget.viewModel.allNodes
            .where((n) => n.id == draft.jumpHostNodeId)
            .firstOrNull;
        if (jumpNode != null) {
          jumpKey = await widget.viewModel.getKeyForNode(jumpNode);
        }
      }

      final res = await widget.viewModel.testNodeConnection(
        draft,
        key: targetKey,
        trustFingerprint: _trustedTargetFp,
        jumpNode: jumpNode,
        jumpKey: jumpKey,
        jumpTrustFingerprint: _trustedJumpFp ?? jumpNode?.hostKeyFingerprint,
      );

      if (mounted) {
        setState(() {
          _diagResult = res;
          if (res.ok && res.observedTargetFingerprint != null) {
            _trustedTargetFp = res.observedTargetFingerprint;
          }
          if (res.ok && res.observedJumpFingerprint != null) {
            _trustedJumpFp = res.observedJumpFingerprint;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _trustDiagnosticFingerprint(SshConnectionDiagnosticResult diag) async {
    final jumpFp =
        diag.pendingTofuJump?.fingerprint ?? diag.mismatchJump?.actualFingerprint;
    final targetFp = diag.pendingTofuTarget?.fingerprint ??
        diag.mismatchTarget?.actualFingerprint;

    if (jumpFp != null && _jumpHostNodeId != null) {
      _trustedJumpFp = jumpFp;
      final jumpNode = widget.viewModel.allNodes
          .where((n) => n.id == _jumpHostNodeId)
          .firstOrNull;
      if (jumpNode != null) {
        await widget.viewModel.updateNode(
          jumpNode.copyWith(hostKeyFingerprint: jumpFp),
        );
      }
    }
    if (targetFp != null) {
      _trustedTargetFp = targetFp;
    }

    await _testConnection();
  }

  Future<void> _submit() async {
    if (_saving || !_validateBeforeAction()) return;
    setState(() => _saving = true);
    try {
      final keys = widget.viewModel.keys;
      final draft = _buildDraftNode(keys);

      if (_isEdit) {
        await widget.viewModel.updateNode(draft);
        if (mounted) Navigator.of(context).pop(draft);
      } else {
        final created = await widget.viewModel.addNode(
          label: draft.label,
          host: draft.host,
          port: draft.port,
          username: draft.username,
          authKind: draft.authKind,
          sshKeyId: draft.sshKeyId,
          password: draft.password,
          tags: draft.tags,
          accessMode: draft.accessMode,
          jumpHostNodeId: draft.jumpHostNodeId,
          tunnelRemotePort: draft.tunnelRemotePort,
          groupId: draft.groupId,
          jumpChainNodeIds: draft.jumpChainNodeIds,
          proxy: draft.proxy,
          forwards: draft.forwards,
          env: draft.env,
          startCommand: draft.startCommand,
          termType: draft.termType,
          keepAliveSeconds: draft.keepAliveSeconds,
          connectTimeoutSeconds: draft.connectTimeoutSeconds,
          agentForwarding: draft.agentForwarding,
          extraPassword: draft.extraPassword,
        );
        final finalNode = _trustedTargetFp != null &&
                _trustedTargetFp!.isNotEmpty
            ? created.copyWith(hostKeyFingerprint: _trustedTargetFp)
            : created;
        if (_trustedTargetFp != null && _trustedTargetFp!.isNotEmpty) {
          await widget.viewModel.updateNode(finalNode);
        }
        if (mounted) Navigator.of(context).pop(finalNode);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final keys = widget.viewModel.keys;
        if (_usePrivateKey &&
            _selectedKeyId != null &&
            keys.every((k) => k.id != _selectedKeyId)) {
          _selectedKeyId = keys.isNotEmpty ? keys.first.id : null;
        }
        final selectedKey =
            keys.where((k) => k.id == _selectedKeyId).firstOrNull;
        final otherNodes = widget.viewModel.allNodes
            .where((n) => n.id != widget.initialNode?.id)
            .toList();
        final isPrivateHost = SshService.isPrivateOrOverlayHost(_hostCtrl.text);

        return Scaffold(
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            title: Text(
              _isEdit
                  ? context.tr('Modifier le serveur', 'Edit server')
                  : context.tr('Nouveau serveur', 'New server'),
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                onPressed: _openQuickImportSheet,
                tooltip: context.tr(
                  'Importer une commande ou un QR',
                  'Import command or QR',
                ),
                icon: const Icon(Icons.qr_code_scanner, size: 20),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(top: BorderSide(color: sem.borderSubtle)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _testing ? null : _testConnection,
                      icon: _testing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.network_check, size: 17),
                      label: Text(
                        _testing
                            ? context.tr('Test...', 'Testing...')
                            : context.tr('Tester', 'Test'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _submit,
                      icon: const Icon(Icons.check, size: 17),
                      label: Text(
                        _isEdit
                            ? context.tr(
                                'Enregistrer les modifs',
                                'Save changes',
                              )
                            : context.l10n.actionSave,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  NoklyrSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NoklyrSectionHeader(
                          title: context.tr('Connexion', 'Connection'),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _hostCtrl,
                                keyboardType: TextInputType.url,
                                style: NoklyrTheme.monoStyle(context, fontSize: 13)
                                    .copyWith(color: cs.onSurface),
                                decoration: InputDecoration(
                                  labelText: context.tr('Hôte / IP', 'Host / IP'),
                                  hintText: context.tr(
                                    '100.64.0.12 ou api.exemple.com',
                                    '100.64.0.12 or api.example.com',
                                  ),
                                ),
                                onChanged: (_) => setState(() => _diagResult = null),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                        ? context.tr('Requis', 'Required')
                                        : null,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _portCtrl,
                                keyboardType: TextInputType.number,
                                style: NoklyrTheme.monoStyle(context, fontSize: 13)
                                    .copyWith(color: cs.onSurface),
                                decoration: const InputDecoration(labelText: 'Port'),
                                validator: (v) {
                                  final p = int.tryParse((v ?? '').trim());
                                  if (p == null || p < 1 || p > 65535) {
                                    return context.tr('Invalide', 'Invalid');
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        if (isPrivateHost) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: sem.accentMuted,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: sem.accent.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.vpn_lock, size: 15, color: sem.accent),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    context.tr(
                                      'IP privée / Overlay VPN détectée : connexion directe possible si Tailscale/WireGuard est actif, sinon utilisez Réseau privé ci-dessous.',
                                      'Private / Overlay VPN IP detected: direct connection works if Tailscale/WireGuard is active, otherwise use Private Network below.',
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: cs.onSurface),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _userCtrl,
                                style: NoklyrTheme.monoStyle(context, fontSize: 13)
                                    .copyWith(color: cs.onSurface),
                                decoration: InputDecoration(
                                  labelText: context.tr('Utilisateur', 'User'),
                                  hintText: 'root / ubuntu / deploy',
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                        ? context.tr('Requis', 'Required')
                                        : null,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _labelCtrl,
                                decoration: InputDecoration(
                                  labelText: context.tr(
                                    'Alias (optionnel)',
                                    'Alias (optional)',
                                  ),
                                  hintText: context.tr(
                                    'Auto si vide',
                                    'Auto if empty',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildAuthSection(context, keys, selectedKey),
                  if (_keyActionError != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: sem.dangerBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: sem.danger.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        _keyActionError!,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: sem.danger),
                      ),
                    ),
                  ],
                  if (_diagResult != null) ...[
                    const SizedBox(height: 12),
                    _buildDiagnosticCard(context, _diagResult!),
                  ],
                  const SizedBox(height: 12),
                  _buildAdvancedNetworkCard(context, otherNodes),
                  const SizedBox(height: 12),
                  SshAdvancedSettings(
                    node: _advancedNode!.copyWith(
                      authKind: _resolvedAuthKind(keys),
                    ),
                    otherNodes: otherNodes,
                    onChanged: (draft) => _advancedNode = draft,
                  ),
                ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAuthSection(
    BuildContext context,
    List<SshKeyRecord> keys,
    SshKeyRecord? selectedKey,
  ) {
    final sem = NoklyrTheme.semantic(context);
    final cs = Theme.of(context).colorScheme;
    final pubKeyPreview = _newlyGeneratedPubKey ?? selectedKey?.publicKeyOpenSsh;

    return NoklyrSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NoklyrSectionHeader(
            title: context.tr('Authentification', 'Authentication'),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_AuthChoice>(
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              segments: [
                ButtonSegment<_AuthChoice>(
                  value: _AuthChoice.key,
                  icon: const Icon(Icons.vpn_key_outlined, size: 16),
                  label: Text(
                    context.tr('Clé privée', 'Private key'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment<_AuthChoice>(
                  value: _AuthChoice.password,
                  icon: const Icon(Icons.password, size: 16),
                  label: Text(
                    context.tr('Mot de passe', 'Password'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const ButtonSegment<_AuthChoice>(
                  value: _AuthChoice.keyboardInteractive,
                  icon: Icon(Icons.keyboard_outlined, size: 16),
                  label: Text(
                    'Keyboard-Interactive',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: {_authChoice},
              onSelectionChanged: (sel) {
                setState(() {
                  _authChoice = sel.first;
                  _keyActionError = null;
                });
              },
            ),
          ),
          if (_authChoice == _AuthChoice.keyboardInteractive) ...[
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Keyboard-Interactive : mot de passe puis code à usage unique '
                '(OTP, RADIUS, Duo). Le 2ᵉ secret se règle dans Avancé.',
                'Keyboard-Interactive: password plus one-time code '
                '(OTP, RADIUS, Duo). Configure the 2nd secret in Advanced.',
              ),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          if (_usePrivateKey) ...[
            if (keys.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: _selectedKeyId ?? keys.first.id,
                decoration: InputDecoration(
                  labelText: context.tr('Clé du Vault', 'Vault key'),
                ),
                items: [
                  for (final k in keys)
                    DropdownMenuItem(
                      value: k.id,
                      child: Text(
                        '${k.label} (${k.algorithm})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  setState(() {
                    _selectedKeyId = v;
                    _newlyGeneratedPubKey = null;
                    _keyActionError = null;
                  });
                },
              )
            else
              Text(
                context.tr(
                  'Aucune clé SSH enregistrée : générez une Ed25519 en 1 tap ou collez votre clé PEM.',
                  'No SSH keys saved: generate an Ed25519 key in 1 tap or paste your PEM key.',
                ),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _generatingKey ? null : _generateEd25519Key,
                  icon: _generatingKey
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_fix_high, size: 15),
                  label: Text(
                    context.tr('Générer Ed25519', 'Generate Ed25519'),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      setState(() => _showPastePem = !_showPastePem),
                  icon: const Icon(Icons.content_paste, size: 15),
                  label: Text(
                    _showPastePem
                        ? context.tr('Fermer import PEM', 'Close PEM import')
                        : context.tr('Coller PEM', 'Paste PEM'),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed:
                      _importingPem ? null : _openBitwardenImportSheet,
                  icon: const Icon(Icons.shield_outlined, size: 15),
                  label: Text(
                    context.tr(
                      'Coller depuis Bitwarden',
                      'Paste from Bitwarden',
                    ),
                  ),
                ),
              ],
            ),
            if (pubKeyPreview != null && pubKeyPreview.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: sem.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: sem.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        'Clé publique à autoriser sur le serveur',
                        'Public key to authorize on the server',
                      ),
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    // Selectable on its own block: a text button sitting on the
                    // first line put the selection handles right on top of it.
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: sem.borderSubtle),
                      ),
                      child: SelectableText(
                        pubKeyPreview,
                        maxLines: 2,
                        style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                            .copyWith(color: cs.onSurface),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _copyText(
                            pubKeyPreview,
                            context.tr(
                              'Clé publique copiée (~/.ssh/authorized_keys)',
                              'Public key copied (~/.ssh/authorized_keys)',
                            ),
                          ),
                          icon: const Icon(Icons.copy, size: 14),
                          label: Text(
                            context.tr('Copier la clé', 'Copy key'),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _copyText(
                            SshKeyGenerator.buildOneClickInstallCommand(
                              pubKeyPreview,
                            ),
                            context.tr(
                              'Commande 1-clic copiée pour le terminal du serveur',
                              '1-click command copied for the server terminal',
                            ),
                          ),
                          icon: const Icon(Icons.terminal, size: 14),
                          label: Text(
                            context.tr('Commande 1-clic', '1-click command'),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _testing
                              ? null
                              : () => _installKeyOnServer(pubKeyPreview),
                          icon: const Icon(Icons.cloud_upload_outlined, size: 14),
                          label: Text(
                            context.tr(
                              'Installer sur serveur',
                              'Install on server',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (_showPastePem) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _pemCtrl,
                maxLines: 4,
                style: NoklyrTheme.monoStyle(context, fontSize: 11)
                    .copyWith(color: cs.onSurface),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Clé privée PEM (OpenSSH / RSA / ECDSA)',
                    'PEM Private Key (OpenSSH / RSA / ECDSA)',
                  ),
                  hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pemPassphraseCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Passphrase (optionnel)',
                          'Passphrase (optional)',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _importingPem ? null : _importPastedPem,
                    child: Text(
                      _importingPem
                          ? '...'
                          : context.tr('Importer clé', 'Import key'),
                    ),
                  ),
                ],
              ),
            ],
          ] else ...[
            TextFormField(
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: _authChoice == _AuthChoice.keyboardInteractive
                    ? context.tr(
                        'Mot de passe SSH (1ᵉʳ secret)',
                        'SSH password (1st secret)',
                      )
                    : context.tr('Mot de passe SSH', 'SSH password'),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (v) {
                if (!_usePrivateKey && (v == null || v.isEmpty)) {
                  return context.tr(
                    'Requis pour connexion par mot de passe',
                    'Required for password login',
                  );
                }
                return null;
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDiagnosticCard(
    BuildContext context,
    SshConnectionDiagnosticResult diag,
  ) {
    final sem = NoklyrTheme.semantic(context);
    final hasTofuPrompt = diag.pendingTofuTarget != null ||
        diag.pendingTofuJump != null ||
        diag.mismatchTarget != null ||
        diag.mismatchJump != null;

    return NoklyrSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NoklyrStatusPill(
                label: diag.ok
                    ? context.tr('Connexion validée', 'Connection verified')
                    : context.tr('Échec diagnostic', 'Diagnostics failed'),
                tone: diag.ok ? NoklyrTone.success : NoklyrTone.danger,
              ),
              const Spacer(),
              if (diag.detectedOs != null)
                Text(
                  diag.detectedOs!,
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (final step in diag.steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    step.passed
                        ? Icons.check_circle_outline
                        : Icons.error_outline,
                    size: 16,
                    color: step.passed ? sem.success : sem.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.label,
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          step.detail,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (hasTofuPrompt) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _testing
                    ? null
                    : () => _trustDiagnosticFingerprint(diag),
                icon: const Icon(Icons.verified_user_outlined, size: 16),
                label: Text(
                  (diag.mismatchTarget != null || diag.mismatchJump != null)
                      ? context.tr(
                          'Accepter la nouvelle empreinte et re-tester',
                          'Accept new fingerprint and re-test',
                        )
                      : context.tr(
                          'Faire confiance à cette empreinte et re-tester',
                          'Trust this fingerprint and re-test',
                        ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAdvancedNetworkCard(
    BuildContext context,
    List<SshNode> otherNodes,
  ) {
    final sem = NoklyrTheme.semantic(context);
    final selectedRelay = otherNodes
        .where((n) => n.id == _jumpHostNodeId)
        .firstOrNull;
    final parsedTunnelPort =
        int.tryParse(_tunnelPortCtrl.text.trim()) ?? 2222;

    return NoklyrSurfaceCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: _showAdvancedNetwork,
          onExpansionChanged: (v) => setState(() => _showAdvancedNetwork = v),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr(
                    'Réseau privé / VPN (Avancé)',
                    'Private Network / VPN (Advanced)',
                  ),
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              NoklyrStatusPill(
                label: _accessMode.label,
                tone: _accessMode == SshAccessMode.direct
                    ? NoklyrTone.neutral
                    : NoklyrTone.accent,
              ),
            ],
          ),
          subtitle: Text(
            context.tr(
              'Tailscale / WireGuard, Bastion / Jump Host ou Tunnel sortant NAT',
              'Tailscale / WireGuard, Bastion / Jump Host or outbound NAT Tunnel',
            ),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          children: [
            RadioGroup<SshAccessMode>(
              groupValue: _accessMode,
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _accessMode = v;
                  _diagResult = null;
                });
              },
              child: Column(
                children: [
                  for (final mode in SshAccessMode.values)
                    RadioListTile<SshAccessMode>(
                      value: mode,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        mode.label,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        switch (mode) {
                          SshAccessMode.direct => context.tr(
                            'Connexion directe ou via VPN actif sur le téléphone (Tailscale, WireGuard, ZeroTier).',
                            'Direct connection or via active phone VPN (Tailscale, WireGuard, ZeroTier).',
                          ),
                          SshAccessMode.bastion => context.tr(
                            'Passe par un nœud Bastion SSH existant via forwardLocal natif.',
                            'Routes through an existing Bastion SSH node via native forwardLocal.',
                          ),
                          SshAccessMode.reverseTunnel => context.tr(
                            'Le serveur privé ouvre un tunnel sortant ssh -R vers un port relai.',
                            'Private server opens an outbound ssh -R tunnel to a relay port.',
                          ),
                        },
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
            if (_accessMode == SshAccessMode.bastion) ...[
              const SizedBox(height: 8),
              if (otherNodes.isEmpty)
                Text(
                  context.tr(
                    'Ajoutez d’abord un premier serveur public/VPN qui servira de Bastion.',
                    'First add a public/VPN server to act as the Bastion.',
                  ),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: sem.warning),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: otherNodes.any((n) => n.id == _jumpHostNodeId)
                      ? _jumpHostNodeId
                      : null,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Nœud Bastion / Jump Host',
                      'Bastion / Jump Host Node',
                    ),
                  ),
                  items: [
                    for (final n in otherNodes)
                      DropdownMenuItem(
                        value: n.id,
                        child: Text('${n.label} (${n.endpointDisplay})'),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _jumpHostNodeId = v;
                    _trustedJumpFp = null;
                    _diagResult = null;
                  }),
                ),
            ],
            if (_accessMode == SshAccessMode.reverseTunnel) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _tunnelPortCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Port du tunnel sur le relai',
                    'Relay tunnel port',
                  ),
                  hintText: '2222',
                ),
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  if (_accessMode != SshAccessMode.reverseTunnel) return null;
                  final p = int.tryParse((v ?? '').trim());
                  if (p == null || p < 1 || p > 65535) {
                    return context.tr('Port invalide', 'Invalid port');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: otherNodes.any((n) => n.id == _jumpHostNodeId)
                    ? _jumpHostNodeId
                    : null,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Passer par un nœud Relai SSH (recommandé)',
                    'Route through an SSH Relay node (recommended)',
                  ),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      context.tr(
                        'Connexion directe à Hôte:PortTunnel',
                        'Direct connection to Host:TunnelPort',
                      ),
                    ),
                  ),
                  for (final n in otherNodes)
                    DropdownMenuItem<String?>(
                      value: n.id,
                      child: Text('${n.label} (${n.endpointDisplay})'),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _jumpHostNodeId = v;
                  _trustedJumpFp = null;
                  _diagResult = null;
                }),
              ),
              if (selectedRelay != null) ...[
                const SizedBox(height: 10),
                _buildReverseTunnelGuide(
                  context,
                  relayNode: selectedRelay,
                  remotePort: parsedTunnelPort,
                ),
              ],
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _tagsCtrl,
              decoration: InputDecoration(
                labelText: context.tr(
                  'Tags (optionnel, séparés par virgule)',
                  'Tags (optional, comma-separated)',
                ),
                hintText: 'homelab, eu-west',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReverseTunnelGuide(
    BuildContext context, {
    required SshNode relayNode,
    required int remotePort,
  }) {
    final sem = NoklyrTheme.semantic(context);
    final cmds = SshReverseTunnelHelper.buildCommands(
      relayNode: relayNode,
      remotePort: remotePort,
      localTargetPort: int.tryParse(_portCtrl.text.trim()) ?? 22,
    );
    final selectedText = switch (_tunnelCmdTab) {
      1 => cmds.autosshCmd,
      2 => cmds.systemdUnit,
      _ => cmds.forwardCmd,
    };

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: sem.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sem.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(
              'À lancer sur la machine isolée :',
              'Run on the isolated machine:',
            ),
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: const Text('ssh -R'),
                selected: _tunnelCmdTab == 0,
                onSelected: (_) => setState(() => _tunnelCmdTab = 0),
              ),
              ChoiceChip(
                label: const Text('autossh'),
                selected: _tunnelCmdTab == 1,
                onSelected: (_) => setState(() => _tunnelCmdTab = 1),
              ),
              ChoiceChip(
                label: const Text('systemd'),
                selected: _tunnelCmdTab == 2,
                onSelected: (_) => setState(() => _tunnelCmdTab = 2),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            selectedText,
            style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                .copyWith(color: Theme.of(context).colorScheme.onSurface),
          ),
          const SizedBox(height: 8),
          // Below the selectable block, not above it: a button on the first
          // line ends up underneath the selection handles.
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _copyText(
                selectedText,
                context.tr(
                  'Commande tunnel copiée',
                  'Tunnel command copied',
                ),
              ),
              icon: const Icon(Icons.copy, size: 14),
              label: Text(
                context.tr('Copier la commande', 'Copy command'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
