import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_background_service.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/ui/core/shell/noklyr_shell.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_logo.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final notificationService = NotificationService();
  await notificationService.initialize();
  await BackgroundLoopService.registerBackgroundLoop();

  final database = await NoklyrDatabase.openEncrypted();
  final nodesRepository = NodesRepository(database: database);
  final nodesViewModel = NodesViewModel(repository: nodesRepository);
  await nodesViewModel.initialize();

  final storageRepository = StorageRepository(database: database);
  final storageViewModel = StorageViewModel(repository: storageRepository);
  await storageViewModel.initialize();

  final agentRepository = AgentRepository(database: database);
  final automationsRepository = AutomationsRepository(database: database);
  final cockpitRepository = CockpitRepository(database: database);
  final apiConnectorsRepository = ApiConnectorsRepository(database: database);
  final dynamicToolsRepository = DynamicToolsRepository(database);
  final artifactsRepository = ArtifactsRepository(database);
  final miniGamesRepository = MiniGamesRepository(
    database,
    artifactsRepository: artifactsRepository,
  );

  final onDeviceAi = OnDeviceAiService(agentRepository: agentRepository);
  final mlKitToolsService = MlKitToolsService();
  final scriptRunnerService = ScriptRunnerService(
    nodesRepository: nodesRepository,
  );
  final cockpitViewModel = CockpitViewModel(
    repository: cockpitRepository,
    onDeviceAi: onDeviceAi,
  );
  await cockpitViewModel.initialize();

  final backgroundLoopService = BackgroundLoopService(
    automationsRepository: automationsRepository,
    nodesRepository: nodesRepository,
    agentRepository: agentRepository,
    notificationService: notificationService,
  );
  final automationsViewModel = AutomationsViewModel(
    repository: automationsRepository,
    notificationService: notificationService,
    loopService: backgroundLoopService,
  );
  await automationsViewModel.initialize();

  final toolsRegistry = LocalToolsRegistry(
    nodesRepository: nodesRepository,
    storageRepository: storageRepository,
    agentRepository: agentRepository,
    automationsRepository: automationsRepository,
    cockpitRepository: cockpitRepository,
    apiConnectorsRepository: apiConnectorsRepository,
    dynamicToolsRepository: dynamicToolsRepository,
    miniGamesRepository: miniGamesRepository,
    artifactsRepository: artifactsRepository,
    onDeviceAiService: onDeviceAi,
    scriptRunnerService: scriptRunnerService,
    notificationService: notificationService,
    onAppStateChanged: () async {
      await nodesViewModel.reload();
      await storageViewModel.initialize();
      await cockpitViewModel.reload();
      await automationsViewModel.reload();
    },
  );
  final agentBackgroundService = AgentBackgroundService(
    notificationService: notificationService,
  )..attachLifecycleObserver();

  final agentViewModel = AgentViewModel(
    repository: agentRepository,
    toolsRegistry: toolsRegistry,
    backgroundService: agentBackgroundService,
  );
  await agentViewModel.initialize();
  agentBackgroundService.onStopRequested = () {
    agentViewModel.stopStreaming();
  };
  agentBackgroundService.onApprovalDecision = (msgId, approved) {
    return agentViewModel.respondToApprovalById(msgId, approved: approved);
  };
  agentBackgroundService.onAppResumed = () {
    agentViewModel.syncSelectedConversationFromDb();
  };

  final mcpPeersRepository = McpPeersRepository(database: database);
  final vaultViewModel = VaultViewModel(repository: mcpPeersRepository);
  await vaultViewModel.initialize();

  final sessionManager = SshSessionManager();
  final wakeWordService = WakeWordService()..attachChannelHandler();
  final shareIntakeService = ShareIntakeService()..attachChannelHandler();

  runApp(
    NoklyrApp(
      themeController: ThemeController(),
      cockpitViewModel: cockpitViewModel,
      nodesRepository: nodesRepository,
      nodesViewModel: nodesViewModel,
      storageViewModel: storageViewModel,
      agentViewModel: agentViewModel,
      vaultViewModel: vaultViewModel,
      automationsViewModel: automationsViewModel,
      apiConnectorsRepository: apiConnectorsRepository,
      sessionManager: sessionManager,
      dynamicToolsRepository: dynamicToolsRepository,
      miniGamesRepository: miniGamesRepository,
      artifactsRepository: artifactsRepository,
      scriptRunnerService: scriptRunnerService,
      mlKitToolsService: mlKitToolsService,
      wakeWordService: wakeWordService,
      shareIntakeService: shareIntakeService,
    ),
  );
}

class NoklyrApp extends StatelessWidget {
  const NoklyrApp({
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
    this.artifactsRepository,
    this.scriptRunnerService,
    this.mlKitToolsService,
    this.wakeWordService,
    this.shareIntakeService,
    this.skipSplash = false,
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
  final ArtifactsRepository? artifactsRepository;
  final ScriptRunnerService? scriptRunnerService;
  final MlKitToolsService? mlKitToolsService;
  final WakeWordService? wakeWordService;
  final ShareIntakeService? shareIntakeService;
  final bool skipSplash;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final overlay = NoklyrTheme.overlayStyleFor(
          themeController.isDark ? Brightness.dark : Brightness.light,
        );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlay,
          child: MaterialApp(
            title: 'Noklyr',
            debugShowCheckedModeBanner: false,
            theme: NoklyrTheme.light(),
            darkTheme: NoklyrTheme.dark(),
            themeMode: themeController.mode,
            home: NoklyrSplashGate(
              skipSplash: skipSplash,
              child: NoklyrShell(
                themeController: themeController,
                cockpitViewModel: cockpitViewModel,
                nodesRepository: nodesRepository,
                nodesViewModel: nodesViewModel,
                storageViewModel: storageViewModel,
                agentViewModel: agentViewModel,
                vaultViewModel: vaultViewModel,
                automationsViewModel: automationsViewModel,
                apiConnectorsRepository: apiConnectorsRepository,
                sessionManager: sessionManager,
                dynamicToolsRepository: dynamicToolsRepository,
                miniGamesRepository: miniGamesRepository,
                artifactsRepository: artifactsRepository,
                scriptRunnerService: scriptRunnerService,
                mlKitToolsService: mlKitToolsService,
                wakeWordService: wakeWordService,
                shareIntakeService: shareIntakeService,
              ),
            ),
          ),
        );
      },
    );
  }
}
