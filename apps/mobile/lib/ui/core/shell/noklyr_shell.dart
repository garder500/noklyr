import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/agent_view.dart';
import 'package:noklyr/ui/features/agent/views/assistant_overlay.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/infra/views/infra_view.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/settings/views/settings_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_view.dart';

/// Racine de navigation Noklyr — 4 destinations :
/// `Agent` (accueil, index 0), `Workspace` (fichiers & identité),
/// `Infra` (SSH | S3 | Companion) et `Réglages` (configuration).
///
/// L'[IndexedStack] conserve l'état de chaque page ; les vues lourdes
/// (terminal SSH, navigateur VFS) restent montées quand on change d'onglet.
class NoklyrShell extends StatefulWidget {
  const NoklyrShell({
    super.key,
    required this.themeController,
    required this.cockpitViewModel,
    required this.nodesRepository,
    required this.nodesViewModel,
    required this.storageViewModel,
    required this.agentViewModel,
    required this.vaultViewModel,
    required this.automationsViewModel,
    required this.apiConnectorsRepository,
    required this.sessionManager,
    this.vfs,
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.scriptRunnerService,
    this.mlKitToolsService,
    this.wakeWordService,
    this.shareIntakeService,
    this.soulService,
    this.skillsService,
    this.sandboxRuntimeManager,
    this.cockpitRepository,
    this.companionStore,
  });

  final ThemeController themeController;
  final CockpitViewModel cockpitViewModel;
  final NodesRepository nodesRepository;
  final NodesViewModel nodesViewModel;
  final StorageViewModel storageViewModel;
  final AgentViewModel agentViewModel;
  final VaultViewModel vaultViewModel;
  final AutomationsViewModel automationsViewModel;
  final ApiConnectorsRepository apiConnectorsRepository;
  final SshSessionManager sessionManager;

  /// VFS partagé (workspace + mounts s3/nodes/companion).
  final NoklyrVfs? vfs;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final ScriptRunnerService? scriptRunnerService;
  final MlKitToolsService? mlKitToolsService;
  final WakeWordService? wakeWordService;
  final ShareIntakeService? shareIntakeService;
  final SoulService? soulService;
  final SkillsService? skillsService;
  final SandboxRuntimeManager? sandboxRuntimeManager;
  final CockpitRepository? cockpitRepository;

  /// Compagnon PC : appairage et liste des PC exposés (`Infra › Companion`).
  final CompanionStore? companionStore;

  /// Index de l'onglet Agent : cible des triggers wake-word et des partages.
  static const int agentIndex = 0;
  static const int workspaceIndex = 1;
  static const int infraIndex = 2;
  static const int settingsIndex = 3;

  @override
  State<NoklyrShell> createState() => _NoklyrShellState();
}

class _NoklyrShellState extends State<NoklyrShell> {
  int _selectedIndex = NoklyrShell.agentIndex;
  bool _assistantOpen = false;

  @override
  void initState() {
    super.initState();
    widget.wakeWordService?.pendingTrigger.addListener(_onAssistTrigger);
    widget.shareIntakeService?.pendingShare.addListener(_onShareReceived);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Cold start: the pending payload may have been pushed before the shell
      // (and AgentView) subscribed, so a listener alone would miss it forever.
      // The explicit re-check below also covers a value set before subscription.
      await widget.wakeWordService?.checkPendingLaunch();
      if (!mounted) return;
      _onAssistTrigger();
      await widget.shareIntakeService?.checkPendingShare();
      if (!mounted) return;
      _onShareReceived();
    });
  }

  @override
  void didUpdateWidget(covariant NoklyrShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wakeWordService != widget.wakeWordService) {
      oldWidget.wakeWordService?.pendingTrigger.removeListener(_onAssistTrigger);
      widget.wakeWordService?.pendingTrigger.addListener(_onAssistTrigger);
    }
    if (oldWidget.shareIntakeService != widget.shareIntakeService) {
      oldWidget.shareIntakeService?.pendingShare.removeListener(_onShareReceived);
      widget.shareIntakeService?.pendingShare.addListener(_onShareReceived);
    }
  }

  @override
  void dispose() {
    widget.wakeWordService?.pendingTrigger.removeListener(_onAssistTrigger);
    widget.shareIntakeService?.pendingShare.removeListener(_onShareReceived);
    super.dispose();
  }

  void _onAssistTrigger() {
    if (!mounted) return;
    // Claim the event: the overlay owns the microphone for this trigger, so
    // AgentView must not start a second recognizer behind the sheet.
    final event = widget.wakeWordService?.takePendingTrigger();
    if (event == null) return;
    final command = event.command.trim();
    _openAssistant(command.isEmpty ? null : command);
  }

  void _onShareReceived() {
    if (!mounted) return;
    final service = widget.shareIntakeService;
    final payload = service?.pendingShare.value;
    if (payload == null || payload.isEmpty) return;
    final text = payload.composedText.trim();
    if (payload.files.isNotEmpty || text.isEmpty) {
      // Attachments stay with AgentView, which owns the composer.
      if (_selectedIndex != NoklyrShell.agentIndex) {
        setState(() => _selectedIndex = NoklyrShell.agentIndex);
      }
      return;
    }
    service?.takePendingShare();
    _openAssistant(text);
  }

  /// Opens the assistant sheet, then reveals the Agent hub as the fallback:
  /// the full thread, history and composer stay one tap away.
  Future<void> _openAssistant(String? prompt) async {
    if (!mounted || _assistantOpen) return;
    _assistantOpen = true;
    try {
      await showAssistantOverlay(
        context,
        viewModel: widget.agentViewModel,
        wakeWordService: widget.wakeWordService,
        mlKitToolsService: widget.mlKitToolsService,
        initialPrompt: prompt,
      );
    } finally {
      _assistantOpen = false;
    }
    if (!mounted) return;
    setState(() => _selectedIndex = NoklyrShell.agentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final borderColor = cs.outline;

    final pages = <Widget>[
      AgentView(
        viewModel: widget.agentViewModel,
        mlKitToolsService: widget.mlKitToolsService,
        wakeWordService: widget.wakeWordService,
        shareIntakeService: widget.shareIntakeService,
        artifactsRepository: widget.artifactsRepository,
      ),
      WorkspaceView(
        cockpitViewModel: widget.cockpitViewModel,
        vfs: widget.vfs,
        soulService: widget.soulService,
        skillsService: widget.skillsService,
        cockpitRepository: widget.cockpitRepository,
        nodesRepository: widget.nodesRepository,
        dynamicToolsRepository: widget.dynamicToolsRepository,
        miniGamesRepository: widget.miniGamesRepository,
        artifactsRepository: widget.artifactsRepository,
        agentViewModel: widget.agentViewModel,
        mlKitToolsService: widget.mlKitToolsService,
      ),
      InfraView(
        nodesViewModel: widget.nodesViewModel,
        nodesRepository: widget.nodesRepository,
        sessionManager: widget.sessionManager,
        storageViewModel: widget.storageViewModel,
        vfs: widget.vfs,
        companionStore: widget.companionStore,
        mlKitToolsService: widget.mlKitToolsService,
      ),
      SettingsView(
        themeController: widget.themeController,
        agentViewModel: widget.agentViewModel,
        nodesViewModel: widget.nodesViewModel,
        storageViewModel: widget.storageViewModel,
        vaultViewModel: widget.vaultViewModel,
        automationsViewModel: widget.automationsViewModel,
        apiConnectorsRepository: widget.apiConnectorsRepository,
        dynamicToolsRepository: widget.dynamicToolsRepository,
        scriptRunnerService: widget.scriptRunnerService,
        wakeWordService: widget.wakeWordService,
        soulService: widget.soulService,
        skillsService: widget.skillsService,
        sandboxRuntimeManager: widget.sandboxRuntimeManager,
        cockpitRepository: widget.cockpitRepository,
      ),
    ];

    // SafeArea-exempt: le shell superpose des pages qui protegent chacune leur propre body
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(top: BorderSide(color: borderColor, width: 1)),
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.hub_outlined),
                selectedIcon: Icon(Icons.hub),
                label: 'Agent',
              ),
              NavigationDestination(
                icon: Icon(Icons.folder_outlined),
                selectedIcon: Icon(Icons.folder),
                label: 'Workspace',
              ),
              NavigationDestination(
                icon: Icon(Icons.terminal_outlined),
                selectedIcon: Icon(Icons.terminal),
                label: 'Infra',
              ),
              NavigationDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune),
                label: 'Réglages',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
