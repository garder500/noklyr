import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/agent_view.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/cockpit/views/cockpit_view.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/nodes_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/storage/views/storage_view.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';
import 'package:noklyr/ui/features/vault/views/vault_view.dart';

/// Main 5-tab cockpit navigation shell for Noklyr:
/// Cockpit (AI Panels, Projects & Mini-Tools), Nodes (SSH), Storage (S3), Agent (AI Harness), Vault.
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
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.scriptRunnerService,
    this.mlKitToolsService,
    this.wakeWordService,
    this.shareIntakeService,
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
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ScriptRunnerService? scriptRunnerService;
  final MlKitToolsService? mlKitToolsService;
  final WakeWordService? wakeWordService;
  final ShareIntakeService? shareIntakeService;

  @override
  State<NoklyrShell> createState() => _NoklyrShellState();
}

class _NoklyrShellState extends State<NoklyrShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.wakeWordService?.pendingTrigger.addListener(_onAssistTrigger);
    widget.shareIntakeService?.pendingShare.addListener(_onShareReceived);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.wakeWordService?.checkPendingLaunch();
      widget.shareIntakeService?.checkPendingShare();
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
    if (widget.wakeWordService?.pendingTrigger.value != null &&
        _selectedIndex != 3) {
      setState(() => _selectedIndex = 3);
    }
  }

  void _onShareReceived() {
    if (!mounted) return;
    if (widget.shareIntakeService?.pendingShare.value != null &&
        _selectedIndex != 3) {
      setState(() => _selectedIndex = 3);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final borderColor = cs.outline;

    final pages = <Widget>[
      CockpitView(
        viewModel: widget.cockpitViewModel,
        dynamicToolsRepository: widget.dynamicToolsRepository,
        miniGamesRepository: widget.miniGamesRepository,
        agentViewModel: widget.agentViewModel,
        mlKitToolsService: widget.mlKitToolsService,
      ),
      NodesView(
        viewModel: widget.nodesViewModel,
        repository: widget.nodesRepository,
        sessionManager: widget.sessionManager,
      ),
      StorageView(viewModel: widget.storageViewModel),
      AgentView(
        viewModel: widget.agentViewModel,
        mlKitToolsService: widget.mlKitToolsService,
        wakeWordService: widget.wakeWordService,
        shareIntakeService: widget.shareIntakeService,
      ),
      VaultView(
        themeController: widget.themeController,
        nodesViewModel: widget.nodesViewModel,
        storageViewModel: widget.storageViewModel,
        vaultViewModel: widget.vaultViewModel,
        automationsViewModel: widget.automationsViewModel,
        apiConnectorsRepository: widget.apiConnectorsRepository,
        dynamicToolsRepository: widget.dynamicToolsRepository,
        scriptRunnerService: widget.scriptRunnerService,
        wakeWordService: widget.wakeWordService,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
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
                icon: Icon(Icons.insights_outlined),
                selectedIcon: Icon(Icons.insights),
                label: 'Cockpit',
              ),
              NavigationDestination(
                icon: Icon(Icons.terminal_outlined),
                selectedIcon: Icon(Icons.terminal),
                label: 'Nodes',
              ),
              NavigationDestination(
                icon: Icon(Icons.dns_outlined),
                selectedIcon: Icon(Icons.dns),
                label: 'Storage',
              ),
              NavigationDestination(
                icon: Icon(Icons.hub_outlined),
                selectedIcon: Icon(Icons.hub),
                label: 'Agent',
              ),
              NavigationDestination(
                icon: Icon(Icons.shield_outlined),
                selectedIcon: Icon(Icons.shield),
                label: 'Vault',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
