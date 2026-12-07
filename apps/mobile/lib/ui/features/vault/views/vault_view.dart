import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/device_harness_service.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/ssh_key_generator.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/guarded_action.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/sandbox/views/sandbox_runtimes_view.dart';
import 'package:noklyr/ui/features/skills/views/skills_view.dart';
import 'package:noklyr/ui/features/soul/views/soul_editor_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';
import 'package:noklyr/ui/features/vault/views/api_connectors_view.dart';
import 'package:noklyr/ui/features/vault/views/automations_view.dart';
import 'package:noklyr/ui/features/vault/views/dynamic_tools_view.dart';

/// Vault tab: encrypted storage status, SSH keys manager, paired MCP nodes & E2E sync, Business APIs, Dynamic Tools, reminders/loops, and theme settings.
class VaultView extends StatelessWidget {
  const VaultView({
    super.key,
    required this.themeController,
    required this.nodesViewModel,
    required this.storageViewModel,
    required this.vaultViewModel,
    required this.automationsViewModel,
    required this.apiConnectorsRepository,
    this.dynamicToolsRepository,
    this.scriptRunnerService,
    this.wakeWordService,
    this.soulService,
    this.skillsService,
    this.sandboxRuntimeManager,
    this.packageManagerService,
    this.agentViewModel,
    this.cockpitRepository,
  });

  final ThemeController themeController;
  final NodesViewModel nodesViewModel;
  final StorageViewModel storageViewModel;
  final VaultViewModel vaultViewModel;
  final AutomationsViewModel automationsViewModel;
  final ApiConnectorsRepository apiConnectorsRepository;
  final DynamicToolsRepository? dynamicToolsRepository;
  final ScriptRunnerService? scriptRunnerService;
  final WakeWordService? wakeWordService;
  final SoulService? soulService;
  final SkillsService? skillsService;
  final SandboxRuntimeManager? sandboxRuntimeManager;
  final PackageManagerService? packageManagerService;
  final AgentViewModel? agentViewModel;
  final CockpitRepository? cockpitRepository;

  Future<void> _showImportKeyDialog(BuildContext context) async {
    final labelCtrl = TextEditingController();
    final pemCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? detectedAlgorithm;
    String? dialogError;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          // The algorithm is no longer a cosmetic dropdown: it is derived from
          // the key itself once a complete PEM block is present.
          void detect() {
            final pem = pemCtrl.text.trim();
            if (!pem.contains('-----END ')) {
              if (detectedAlgorithm != null) {
                setModalState(() => detectedAlgorithm = null);
              }
              return;
            }
            try {
              final inspected = SshKeyGenerator.inspectPem(
                pem,
                passphrase:
                    passCtrl.text.trim().isEmpty ? null : passCtrl.text.trim(),
              );
              setModalState(
                () => detectedAlgorithm =
                    '${inspected.algorithm} · ${inspected.fingerprint}',
              );
            } catch (_) {
              setModalState(() => detectedAlgorithm = null);
            }
          }

          Future<void> save() async {
            final label = labelCtrl.text.trim();
            final pem = pemCtrl.text.trim();
            final reqErr = ctx.tr(
              'Renseignez un nom de clé et une clé privée PEM.',
              'Enter a key name and PEM private key.',
            );
            final importErr = ctx.tr(
              'Import impossible',
              'Import failed',
            );
            if (label.isEmpty || pem.isEmpty) {
              setModalState(() => dialogError = reqErr);
              return;
            }
            setModalState(() {
              busy = true;
              dialogError = null;
            });
            try {
              await nodesViewModel.importPrivateKey(
                label: label,
                privateKeyPem: pem,
                passphrase:
                    passCtrl.text.trim().isEmpty ? null : passCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
            } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
                busy = false;
                dialogError = '$importErr : $e';
              });
            }
          }

          return AlertDialog(
            title: Text(
              ctx.tr('Importer une clé SSH privée', 'Import Private SSH Key'),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: labelCtrl,
                    decoration: InputDecoration(
                      labelText: ctx.tr('Nom de la clé', 'Key name'),
                      hintText: 'id_ed25519_noklyr',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    onChanged: (_) => detect(),
                    decoration: InputDecoration(
                      labelText: ctx.tr(
                        'Passphrase (si la clé est protégée)',
                        'Passphrase (if key is encrypted)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pemCtrl,
                    maxLines: 6,
                    onChanged: (_) => detect(),
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                    decoration: InputDecoration(
                      labelText: ctx.tr(
                        'Clé privée (OpenSSH / PEM)',
                        'Private key (OpenSSH / PEM)',
                      ),
                      hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    detectedAlgorithm == null
                        ? ctx.tr(
                            'Algorithme détecté automatiquement à l’import '
                            '(Ed25519 / RSA / ECDSA).',
                            'Algorithm auto-detected on import '
                            '(Ed25519 / RSA / ECDSA).',
                          )
                        : ctx.tr(
                            'Algorithme détecté : $detectedAlgorithm',
                            'Detected algorithm: $detectedAlgorithm',
                          ),
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: Text(ctx.l10n.actionCancel),
              ),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(
                  busy
                      ? ctx.tr('Import…', 'Importing…')
                      : ctx.tr('Importer', 'Import'),
                ),
              ),
            ],
          );
        },
      ),
    );

    labelCtrl.dispose();
    pemCtrl.dispose();
    passCtrl.dispose();
  }

  Future<void> _showPairMcpDialog(BuildContext context) async {
    final labelCtrl = TextEditingController();
    final uriCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ctx.tr('Appairer un nœud noklyr-mcp', 'Pair a noklyr-mcp Node'),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                ctx.tr(
                  'Exécutez `noklyr-mcp pair --endpoint http://<ip>:8787` sur votre VPS/Pi puis collez l’URI d’appairage :',
                  'Run `noklyr-mcp pair --endpoint http://<ip>:8787` on your VPS/Pi and paste the pairing URI:',
                ),
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: labelCtrl,
                decoration: InputDecoration(
                  labelText: ctx.tr(
                    'Libellé du nœud (optionnel)',
                    'Node label (optional)',
                  ),
                  hintText: 'vps-prod-mcp',
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    final noQrMsg = ctx.tr(
                      'Aucun QR code lisible sur la photo.',
                      'No readable QR code in photo.',
                    );
                    final scanErrPrefix = ctx.tr(
                      'Scan QR impossible',
                      'QR scan failed',
                    );
                    runGuarded(
                      ctx,
                      () async {
                        final mlKit = MlKitToolsService();
                        final photo = await mlKit.capturePhoto();
                        if (photo == null) return;
                        final codes = await mlKit.scanBarcodeFromFile(photo);
                        final raw = codes.isEmpty
                            ? ''
                            : codes.first.rawValue.trim();
                        if (raw.isEmpty) {
                          throw FormatException(noQrMsg);
                        }
                        uriCtrl.text = raw;
                      },
                      errorPrefix: scanErrPrefix,
                    );
                  },
                  icon: const Icon(Icons.qr_code_scanner, size: 16),
                  label: Text(
                    ctx.tr('Scanner un QR (ML Kit)', 'Scan QR (ML Kit)'),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: uriCtrl,
                maxLines: 3,
                style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                decoration: InputDecoration(
                  labelText: ctx.tr('URI d’appairage', 'Pairing URI'),
                  hintText: 'noklyr://pair?v=1&ep=...&pk=...&tok=...',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () async {
              final raw = uriCtrl.text.trim();
              if (raw.isEmpty) return;
              try {
                await vaultViewModel.pairFromUri(
                  rawUri: raw,
                  customLabel: labelCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
              } catch (_) {
                if (ctx.mounted) Navigator.of(ctx).pop();
              }
            },
            child: Text(ctx.tr('Appairer (X25519)', 'Pair (X25519)')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.settingsVaultTitle),
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            themeController,
            nodesViewModel,
            storageViewModel,
            vaultViewModel,
            automationsViewModel,
          ]),
          builder: (context, _) {
            final keys = nodesViewModel.keys;
            final peers = vaultViewModel.peers;
            final sharedSshCount =
                nodesViewModel.allNodes.where((n) => n.shareWithMcp).length;
            final sharedS3Count =
                storageViewModel.profiles.where((p) => p.shareWithMcp).length;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.lock_outline,
                              size: 20,
                              color: colorScheme.onSurface,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              context.tr('Vault local-first', 'Local-first Vault'),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            Text(
                              'SQLCipher + Keystore',
                              style: NoklyrTheme.monoStyle(context, fontSize: 11),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr(
                            'Tous les profils, clés SSH, tokens S3 et journaux restent chiffrés sur cet appareil. Zéro cloud central.',
                            'All profiles, SSH keys, S3 tokens, and chat logs remain encrypted on this device. Zero central cloud.',
                          ),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                height: 1.4,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),
                _PhoneHarnessCard(wakeWordService: wakeWordService),

                if (soulService != null ||
                    skillsService != null ||
                    sandboxRuntimeManager != null) ...[
                  const SizedBox(height: 14),
                  NoklyrSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.folder_special_outlined, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                context.tr(
                                  'Workspace IA (SOUL · Skills · Sandbox)',
                                  'AI Workspace (SOUL · Skills · Sandbox)',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          context.tr(
                            'Configurez le pré-prompt /SOUL.md, vos Skills Claude Code (/skills/) et les runtimes locaux (JS, WebView, Pyodide Python).',
                            'Configure the /SOUL.md pre-prompt, your Claude Code Skills (/skills/) and local runtimes (JS, WebView, Pyodide Python).',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (soulService != null)
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => SoulEditorView(
                                        soulService: soulService!,
                                        skillsService: skillsService,
                                        cockpitRepository:
                                            cockpitRepository ??
                                            soulService!.cockpitRepository,
                                        agentViewModel: agentViewModel,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.psychology_outlined, size: 16),
                                label: const Text('SOUL'),
                              ),
                            if (skillsService != null)
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => SkillsView(
                                        skillsService: skillsService!,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.auto_fix_high_outlined, size: 16),
                                label: const Text('Skills'),
                              ),
                            if (sandboxRuntimeManager != null)
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => SandboxRuntimesView(
                                        runtimeManager: sandboxRuntimeManager!,
                                        scriptRunner: scriptRunnerService,
                                        packageManager:
                                            packageManagerService ??
                                            agentViewModel?.toolsRegistry
                                                .packageManager,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.terminal_rounded, size: 16),
                                label: const Text('Sandbox'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                if (vaultViewModel.statusMessage != null) ...[
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        vaultViewModel.statusMessage!,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(color: NoklyrTheme.semantic(context).success),
                      ),
                    ),
                  ),
                ],

                if (vaultViewModel.error != null) ...[
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        vaultViewModel.error!,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(color: colorScheme.error),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.key_outlined),
                        title: Text(context.tr('Clés SSH', 'SSH Keys')),
                        subtitle: Text(
                          context.tr(
                            '${keys.length} clé(s) dans le vault chiffré',
                            '${keys.length} key(s) in encrypted vault',
                          ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                        trailing: OutlinedButton(
                          onPressed: () => _showImportKeyDialog(context),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(context.tr('+ Importer', '+ Import')),
                        ),
                      ),
                      for (final key in keys) ...[
                        const Divider(),
                        ListTile(
                          dense: true,
                          title: Text(
                            key.label,
                            style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                .copyWith(color: colorScheme.onSurface),
                          ),
                          subtitle: Text(
                            key.algorithm,
                            style: NoklyrTheme.monoStyle(context, fontSize: 10),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => nodesViewModel.deleteKey(key.id),
                          ),
                        ),
                      ],
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.qr_code_scanner_outlined),
                        title: Text(
                          context.tr(
                            'Nœuds MCP appairés',
                            'Paired MCP Nodes',
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            '${peers.length} appairé(s) · $sharedSshCount SSH, $sharedS3Count S3 partagés',
                            '${peers.length} paired · $sharedSshCount SSH, $sharedS3Count S3 shared',
                          ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                        trailing: OutlinedButton(
                          onPressed: vaultViewModel.isBusy
                              ? null
                              : () => _showPairMcpDialog(context),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(context.tr('+ Appairer', '+ Pair')),
                        ),
                      ),
                      for (final peer in peers) ...[
                        const Divider(),
                        ListTile(
                          dense: true,
                          title: Text(
                            peer.label,
                            style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                .copyWith(color: colorScheme.onSurface),
                          ),
                          subtitle: Text(
                            '${peer.endpoint}\n${peer.publicKeyFingerprint}',
                            style: NoklyrTheme.monoStyle(context, fontSize: 10),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilledButton(
                                onPressed: vaultViewModel.isBusy
                                    ? null
                                    : () => vaultViewModel.syncPeer(
                                          peer: peer,
                                          sshNodes: nodesViewModel.allNodes,
                                          sshKeys: nodesViewModel.keys,
                                          s3Profiles: storageViewModel.profiles,
                                        ),
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                ),
                                child: Text(
                                  context.tr('Synchroniser', 'Sync'),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: () =>
                                    vaultViewModel.deletePeer(peer.id),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.api_outlined),
                        title: Text(
                          context.tr(
                            'APIs business & dev',
                            'Business & Dev APIs',
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            'GitHub CI/code, Stripe, PayPal, REST sur mesure',
                            'GitHub CI/code, Stripe, PayPal, custom REST',
                          ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ApiConnectorsView(
                                repository: apiConnectorsRepository,
                              ),
                            ),
                          );
                        },
                      ),
                      if (dynamicToolsRepository != null &&
                          scriptRunnerService != null) ...[
                        const Divider(),
                        ListTile(
                          leading: const Icon(Icons.code_outlined),
                          title: Text(
                            context.tr(
                              'Outils script dynamiques',
                              'Dynamic Script Tools',
                            ),
                          ),
                          subtitle: Text(
                            context.tr(
                              'Outils JS / SH / SSH réutilisables créés par l’IA',
                              'Reusable JS / SH / SSH tools created by AI',
                            ),
                            style: NoklyrTheme.monoStyle(context, fontSize: 11),
                          ),
                          trailing: const Icon(Icons.chevron_right, size: 18),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => DynamicToolsView(
                                  repository: dynamicToolsRepository!,
                                  scriptRunner: scriptRunnerService!,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.notifications_active_outlined),
                        title: Text(
                          context.tr(
                            'Rappels & boucles de fond',
                            'Reminders & Background Loops',
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            '${automationsViewModel.tasks.where((t) => t.enabled).length} active(s) · WorkManager + notification locale',
                            '${automationsViewModel.tasks.where((t) => t.enabled).length} active · WorkManager + local notification',
                          ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AutomationsView(
                                viewModel: automationsViewModel,
                                nodesViewModel: nodesViewModel,
                              ),
                            ),
                          );
                        },
                      ),
                      const Divider(),
                      SwitchListTile(
                        secondary: Icon(
                          themeController.isDark
                              ? Icons.dark_mode_outlined
                              : Icons.light_mode_outlined,
                        ),
                        title: Text(context.tr('Mode sombre', 'Dark Mode')),
                        subtitle: Text(
                          themeController.isDark
                              ? context.tr(
                                  'Ardoise sombre (#0A0B0E)',
                                  'Dark slate (#0A0B0E)',
                                )
                              : context.tr(
                                  'Ardoise claire (#F7F8FA)',
                                  'Light slate (#F7F8FA)',
                                ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                        value: themeController.isDark,
                        onChanged: (_) => themeController.toggle(),
                      ),
                    ],
                  ),
                ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PhoneHarnessCard extends StatefulWidget {
  const _PhoneHarnessCard({this.wakeWordService});

  final WakeWordService? wakeWordService;

  @override
  State<_PhoneHarnessCard> createState() => _PhoneHarnessCardState();
}

class _PhoneHarnessCardState extends State<_PhoneHarnessCard>
    with WidgetsBindingObserver {
  final DeviceHarnessService _service = DeviceHarnessService();
  DevicePermissionsStatus? _status;
  WakeWordConfig _wakeConfig = const WakeWordConfig();

  WakeWordService get _wakeService =>
      widget.wakeWordService ?? WakeWordService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    try {
      final status = await _service.getPermissionsStatus();
      final wake = await _wakeService.getConfig();
      if (!mounted) return;
      setState(() {
        _status = status;
        _wakeConfig = wake;
      });
    } catch (_) {
      // Ignore in widget tests / non-Android runtimes.
    }
  }

  Future<void> _pickSafFolder() async {
    final next = await _service.pickSafFolder();
    if (!mounted) return;
    setState(() => _status = next);
  }

  Future<void> _removeSafFolder(String uri) async {
    final next = await _service.removeSafFolder(uri);
    if (!mounted) return;
    setState(() => _status = next);
  }

  Future<void> _requestDomainPermission(DeviceHarnessDomain domain) async {
    await runGuarded(
      context,
      () async {
        switch (domain) {
          case DeviceHarnessDomain.files:
            await _pickSafFolder();
            return;
          case DeviceHarnessDomain.calendar:
            await _service.requestCalendarPermissions();
          case DeviceHarnessDomain.contacts:
            await _service.requestContactsPermissions();
          case DeviceHarnessDomain.location:
            await _service.requestLocationPermission();
          case DeviceHarnessDomain.audit:
          case DeviceHarnessDomain.system:
          case DeviceHarnessDomain.vision:
            break;
        }
      },
      errorPrefix: context.tr(
        'Demande de permission « ${domain.label} » impossible',
        'Permission request "${domain.label}" failed',
      ),
    );
    await _refresh();
  }

  Future<void> _toggleDomain(DeviceHarnessDomain domain) async {
    final status = _status ?? const DevicePermissionsStatus();
    if (!status.hasPermissionFor(domain)) {
      await _requestDomainPermission(domain);
      return;
    }
    final nextEnabled = !status.isUserEnabled(domain);
    await runGuarded(
      context,
      () async {
        final next = await _service.setDomainEnabled(domain, nextEnabled);
        if (!mounted) return;
        setState(() => _status = next);
      },
      errorPrefix: context.tr(
        'Activation « ${domain.label} » impossible',
        'Toggle "${domain.label}" failed',
      ),
    );
  }

  Future<void> _openAssistantSettings() async {
    await runGuarded(
      context,
      () => _service.openDefaultAssistantSettings(),
      errorPrefix: context.tr(
        'Ouverture des réglages d’assistant impossible',
        'Failed to open assistant settings',
      ),
    );
  }

  Future<void> _toggleWakeWord() async {
    await runGuarded(
      context,
      () async {
        final next = await _wakeService.setEnabled(!_wakeConfig.enabled);
        if (!mounted) return;
        setState(() => _wakeConfig = next);
      },
      errorPrefix: context.tr(
        'Activation du mot-clé d’éveil impossible',
        'Wake word activation failed',
      ),
    );
  }

  Future<void> _editWakePhrase() async {
    final ctrl = TextEditingController(text: _wakeConfig.phrase);
    try {
      final saved = await showNoklyrDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            ctx.tr('Mot-clé d’éveil (« Hey … »)', 'Wake Word ("Hey …")'),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: ctx.tr('Expression vocale', 'Voice phrase'),
              hintText: 'Hey Noklyr',
              helperText: ctx.tr(
                'Ex. « Hey Noklyr », « Hey Jarvis »',
                'e.g. "Hey Noklyr", "Hey Jarvis"',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(ctx.l10n.actionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: Text(ctx.l10n.actionSave),
            ),
          ],
        ),
      );
      if (saved == null || saved.isEmpty) return;
      final next = await _wakeService.setPhrase(saved);
      if (!mounted) return;
      setState(() => _wakeConfig = next);
    } finally {
      ctrl.dispose();
    }
  }

  IconData _iconForDomain(DeviceHarnessDomain d) => switch (d) {
        DeviceHarnessDomain.audit => Icons.monitor_heart_outlined,
        DeviceHarnessDomain.files => Icons.folder_open_rounded,
        DeviceHarnessDomain.calendar => Icons.calendar_month_rounded,
        DeviceHarnessDomain.contacts => Icons.contacts_outlined,
        DeviceHarnessDomain.location => Icons.my_location_rounded,
        DeviceHarnessDomain.system => Icons.tune_rounded,
        DeviceHarnessDomain.vision => Icons.qr_code_scanner_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final status = _status ?? const DevicePermissionsStatus();
    final assistantActive = status.isDefaultAssistant;
    final wakeActive = _wakeConfig.enabled || _wakeConfig.running;

    return NoklyrSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.phonelink_setup_rounded, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr(
                    'Téléphone & permissions',
                    'Phone & Permissions',
                  ),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                tooltip: context.tr(
                  'Actualiser les permissions',
                  'Refresh permissions',
                ),
                visualDensity: VisualDensity.compact,
                onPressed: _refresh,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            context.tr(
              'Cockpit modulaire 100% Play Store : seuls les domaines actifs et autorisés sont exposés au LLM.',
              'Modular 100% Play Store Cockpit: only active and permitted domains are exposed to the LLM.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),

          // SAF Multi-Folder Picker section
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr(
                    'Dossiers SAF autorisés (${status.safFolders.length})',
                    'Authorized SAF folders (${status.safFolders.length})',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              NoklyrStatusPill(
                label: context.tr('+ Ajouter un dossier', '+ Add Folder'),
                tone: NoklyrTone.accent,
                onTap: () => runGuarded(
                  context,
                  _pickSafFolder,
                  errorPrefix: context.tr(
                    'Ajout du dossier impossible',
                    'Add folder failed',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (status.safFolders.isEmpty)
            Text(
              context.tr(
                'Aucun dossier autorisé — ajoutez Documents ou Download pour activer les outils fichiers.',
                'No folders authorized — add Documents or Downloads to enable file tools.',
              ),
              style: NoklyrTheme.monoStyle(context, fontSize: 11),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final folder in status.safFolders)
                  InputChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      folder.writable
                          ? Icons.folder_open_rounded
                          : Icons.lock_outline_rounded,
                      size: 14,
                    ),
                    label: Text(
                      folder.writable
                          ? folder.label
                          : '${folder.label} (RO)',
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                    ),
                    onDeleted: () => runGuarded(
                      context,
                      () => _removeSafFolder(folder.uri),
                      errorPrefix: context.tr(
                        'Retrait du dossier impossible',
                        'Remove folder failed',
                      ),
                    ),
                  ),
              ],
            ),
          const Divider(height: 20),

          // Modular Domain Kill-Switches
          for (var i = 0; i < DeviceHarnessDomain.values.length; i++) ...[
            if (i > 0) const Divider(height: 14),
            Builder(
              builder: (context) {
                final domain = DeviceHarnessDomain.values[i];
                final hasPerm = status.hasPermissionFor(domain);
                final active = status.isDomainActive(domain);
                final label = !hasPerm
                    ? (domain == DeviceHarnessDomain.files
                        ? context.tr('+ Dossier', '+ Folder')
                        : context.l10n.actionAllow)
                    : active
                        ? context.tr('Actif', 'Active')
                        : context.tr('Coupé', 'Off');
                final tone = !hasPerm
                    ? NoklyrTone.warning
                    : active
                        ? NoklyrTone.success
                        : NoklyrTone.neutral;
                return _PermissionActionRow(
                  icon: _iconForDomain(domain),
                  title: domain.label,
                  subtitle: domain.description,
                  granted: active,
                  pillToneOverride: tone,
                  actionLabel: label,
                  onAction: () => _toggleDomain(domain),
                );
              },
            ),
          ],

          const Divider(height: 16),
          _PermissionActionRow(
            icon: Icons.assistant_rounded,
            title: context.tr('Assistant Android', 'Android Assistant'),
            subtitle: context.tr(
              'Définir Noklyr comme assistant numérique',
              'Set Noklyr as digital assistant',
            ),
            granted: assistantActive,
            actionLabel: assistantActive
                ? context.tr('Actif', 'Active')
                : context.tr('Configurer', 'Setup'),
            onAction: _openAssistantSettings,
          ),
          const Divider(height: 16),
          Row(
            children: [
              const Icon(Icons.record_voice_over_rounded, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        'Wake Word (« ${_wakeConfig.phrase} »)',
                        'Wake Word ("${_wakeConfig.phrase}")',
                      ),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      context.tr(
                        'Service micro en arrière-plan (notification persistante Android)',
                        'Background mic service (persistent Android notification)',
                      ),
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: context.tr(
                  'Modifier le mot-clé',
                  'Edit wake word',
                ),
                visualDensity: VisualDensity.compact,
                onPressed: _editWakePhrase,
              ),
              NoklyrStatusPill(
                label: wakeActive
                    ? context.tr('Actif', 'Active')
                    : context.tr('Inactif', 'Inactive'),
                tone: wakeActive ? NoklyrTone.success : NoklyrTone.neutral,
                showDot: true,
                onTap: _toggleWakeWord,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PermissionActionRow extends StatelessWidget {
  const _PermissionActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.actionLabel,
    required this.onAction,
    this.pillToneOverride,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;
  final String actionLabel;
  final VoidCallback onAction;
  final NoklyrTone? pillToneOverride;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: NoklyrTheme.monoStyle(context, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        NoklyrStatusPill(
          label: actionLabel,
          tone:
              pillToneOverride ??
              (granted ? NoklyrTone.success : NoklyrTone.warning),
          showDot: true,
          onTap: onAction,
        ),
      ],
    );
  }
}