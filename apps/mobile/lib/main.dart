import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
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
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/agent_background_service.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/app_update_service.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/onboarding_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/link_intake_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/services/visual_preview_service.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/vfs/mounts/companion_vfs_mount.dart';
import 'package:noklyr/data/vfs/mounts/nodes_vfs_mount.dart';
import 'package:noklyr/data/vfs/mounts/s3_vfs_mount.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/shell/noklyr_shell.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_logo.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/onboarding/onboarding_view.dart';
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
  final appSupportDir = await getApplicationSupportDirectory();
  final onboardingService = OnboardingService(supportDir: appSupportDir);
  final onboardingCompleted = await onboardingService.isCompleted();
  final artifactsRepository = ArtifactsRepository(
    database,
    blobDirectory: Directory('${appSupportDir.path}/artifacts'),
  );
  unawaited(artifactsRepository.migrateInlineBinaryArtifacts());
  final miniGamesRepository = MiniGamesRepository(
    database,
    artifactsRepository: artifactsRepository,
  );
  final workspaceStore = WorkspaceStore(
    rootDir: Directory('${appSupportDir.path}/workspace'),
  );
  await workspaceStore.ensureInitialized();
  unawaited(
    workspaceStore.migrateFromDriftOnce(
      agentRepository: agentRepository,
      artifactsRepository: artifactsRepository,
      miniGamesRepository: miniGamesRepository,
    ),
  );
  // Compagnon PC : les PC appairés vivent dans le KV chiffré et alimentent le
  // mount `/companion`. Sans provider, le mount est toujours vide — c'était le
  // cas avant que `CompanionStore` n'existe.
  final companionStore = CompanionStore(agentRepository: agentRepository);
  final noklyrVfs = NoklyrVfs(
    workspace: workspaceStore,
    s3Mount: S3VfsMount(storageRepository: storageRepository),
    nodesMount: NodesVfsMount(nodesRepository: nodesRepository),
    companionMount: CompanionVfsMount(
      companionsProvider: companionStore.mountedCompanions,
    ),
  );

  final onDeviceAi = OnDeviceAiService(agentRepository: agentRepository);
  final mlKitToolsService = MlKitToolsService();
  final sandboxRuntimeManager = SandboxRuntimeManager(
    runtimesRoot: Directory('${appSupportDir.path}/runtimes'),
  );
  final packageManagerService = PackageManagerService(
    runtimeManager: sandboxRuntimeManager,
  );
  final extensionsService = ExtensionsService(
    workspace: workspaceStore,
    packageManager: packageManagerService,
  );
  final scriptRunnerService = ScriptRunnerService(
    nodesRepository: nodesRepository,
    workspaceStore: workspaceStore,
    runtimeManager: sandboxRuntimeManager,
  );
  final visualPreviewService = VisualPreviewService();
  final sandboxService = SandboxService(
    workspace: workspaceStore,
    scriptRunner: scriptRunnerService,
    visualPreview: visualPreviewService,
    runtimeManager: sandboxRuntimeManager,
    miniGamesRepository: miniGamesRepository,
    artifactsRepository: artifactsRepository,
    agentRepository: agentRepository,
  );
  final soulService = SoulService(
    workspace: workspaceStore,
    cockpitRepository: cockpitRepository,
  );
  final skillsService = SkillsService(
    workspace: workspaceStore,
    extensionsService: extensionsService,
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

  final mcpOAuthSession = McpOAuthSession(repository: agentRepository);
  final externalMcpClient = ExternalMcpClient(oauth: mcpOAuthSession);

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
    visualPreviewService: visualPreviewService,
    packageManager: packageManagerService,
    extensionsService: extensionsService,
    mcpClient: externalMcpClient,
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
    oauthSession: mcpOAuthSession,
    mcpClient: externalMcpClient,
    vfs: noklyrVfs,
    sandboxService: sandboxService,
    sandboxRuntimeManager: sandboxRuntimeManager,
    soulService: soulService,
    skillsService: skillsService,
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
    unawaited(agentViewModel.refreshExpiringMcpTokens());
  };

  final mcpPeersRepository = McpPeersRepository(database: database);
  final vaultViewModel = VaultViewModel(repository: mcpPeersRepository);
  await vaultViewModel.initialize();

  final sessionManager = SshSessionManager();
  final wakeWordService = WakeWordService()..attachChannelHandler();
  final shareIntakeService = ShareIntakeService()..attachChannelHandler();
  // Appairage compagnon par USB : `adb shell am start -d "noklyr://pair?..."`.
  final linkIntakeService = LinkIntakeService();
  await linkIntakeService.attachChannelHandler();
  final appUpdateService = AppUpdateService();
  final localeController = await LocaleController.load(AgentPreferences());

  runApp(
    NoklyrApp(
      themeController: ThemeController(),
      localeController: localeController,
      appUpdateService: appUpdateService,
      cockpitViewModel: cockpitViewModel,
      nodesRepository: nodesRepository,
      nodesViewModel: nodesViewModel,
      storageViewModel: storageViewModel,
      agentViewModel: agentViewModel,
      vaultViewModel: vaultViewModel,
      automationsViewModel: automationsViewModel,
      apiConnectorsRepository: apiConnectorsRepository,
      sessionManager: sessionManager,
      vfs: noklyrVfs,
      companionStore: companionStore,
      dynamicToolsRepository: dynamicToolsRepository,
      miniGamesRepository: miniGamesRepository,
      artifactsRepository: artifactsRepository,
      scriptRunnerService: scriptRunnerService,
      mlKitToolsService: mlKitToolsService,
      wakeWordService: wakeWordService,
      shareIntakeService: shareIntakeService,
      soulService: soulService,
      skillsService: skillsService,
      sandboxRuntimeManager: sandboxRuntimeManager,
      packageManagerService: packageManagerService,
      extensionsService: extensionsService,
      sandboxService: sandboxService,
      cockpitRepository: cockpitRepository,
      onboardingService: onboardingService,
      onboardingCompleted: onboardingCompleted,
    ),
  );
}

class NoklyrApp extends StatelessWidget {
  const NoklyrApp({
    super.key,
    required this.themeController,
    this.localeController,
    this.appUpdateService,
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
    this.linkIntakeService,
    this.soulService,
    this.skillsService,
    this.sandboxRuntimeManager,
    this.packageManagerService,
    this.extensionsService,
    this.sandboxService,
    this.cockpitRepository,
    this.companionStore,
    this.onboardingService,
    this.onboardingCompleted = false,
    this.skipSplash = false,
  });

  final ThemeController themeController;
  final LocaleController? localeController;
  final AppUpdateService? appUpdateService;
  final CockpitViewModel cockpitViewModel;
  final NodesRepository nodesRepository;
  final NodesViewModel nodesViewModel;
  final StorageViewModel storageViewModel;
  final AgentViewModel agentViewModel;
  final VaultViewModel vaultViewModel;
  final AutomationsViewModel automationsViewModel;
  final ApiConnectorsRepository apiConnectorsRepository;
  final SshSessionManager sessionManager;
  final NoklyrVfs? vfs;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final ScriptRunnerService? scriptRunnerService;
  final MlKitToolsService? mlKitToolsService;
  final WakeWordService? wakeWordService;
  final ShareIntakeService? shareIntakeService;
  final LinkIntakeService? linkIntakeService;
  final SoulService? soulService;
  final SkillsService? skillsService;
  final SandboxRuntimeManager? sandboxRuntimeManager;
  final PackageManagerService? packageManagerService;
  final ExtensionsService? extensionsService;
  final SandboxService? sandboxService;
  final CockpitRepository? cockpitRepository;
  final CompanionStore? companionStore;

  /// Marqueur d'onboarding ; `null` désactive complètement l'écran d'accueil
  /// guidé (tests, builds embarqués).
  final OnboardingService? onboardingService;
  final bool onboardingCompleted;
  final bool skipSplash;

  @override
  Widget build(BuildContext context) {
    final effectiveLocaleController = localeController;
    final listenables = <Listenable>[
      themeController,
      ?effectiveLocaleController,
    ];
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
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
            localizationsDelegates: LocaleController.localizationsDelegates,
            supportedLocales: LocaleController.supportedLocales,
            locale: effectiveLocaleController?.locale,
            localeResolutionCallback: LocaleController.localeResolutionCallback,
            home: NoklyrSplashGate(
              skipSplash: skipSplash,
              child: _OnboardingGate(
                service: onboardingService,
                completed: onboardingCompleted,
                child: NoklyrShell(
                  themeController: themeController,
                  localeController: effectiveLocaleController,
                  appUpdateService: appUpdateService,
                  cockpitViewModel: cockpitViewModel,
                  nodesRepository: nodesRepository,
                  nodesViewModel: nodesViewModel,
                  storageViewModel: storageViewModel,
                  agentViewModel: agentViewModel,
                  vaultViewModel: vaultViewModel,
                  automationsViewModel: automationsViewModel,
                  apiConnectorsRepository: apiConnectorsRepository,
                  sessionManager: sessionManager,
                  vfs: vfs,
                  dynamicToolsRepository: dynamicToolsRepository,
                  miniGamesRepository: miniGamesRepository,
                  artifactsRepository: artifactsRepository,
                  scriptRunnerService: scriptRunnerService,
                  mlKitToolsService: mlKitToolsService,
                  wakeWordService: wakeWordService,
                  shareIntakeService: shareIntakeService,
                  linkIntakeService: linkIntakeService,
                  soulService: soulService,
                  skillsService: skillsService,
                  sandboxRuntimeManager: sandboxRuntimeManager,
                  packageManagerService: packageManagerService,
                  extensionsService: extensionsService,
                  sandboxService: sandboxService,
                  cockpitRepository: cockpitRepository,
                  companionStore: companionStore,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Affiche l'onboarding au premier lancement, puis le shell.
///
/// Le marqueur est écrit avant de révéler le shell : un kill pendant la
/// transition ne rejoue pas les 3 étapes au démarrage suivant.
class _OnboardingGate extends StatefulWidget {
  const _OnboardingGate({
    required this.service,
    required this.completed,
    required this.child,
  });

  final OnboardingService? service;
  final bool completed;
  final Widget child;

  @override
  State<_OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<_OnboardingGate> {
  late bool _completed = widget.completed || widget.service == null;

  Future<void> _complete() async {
    await widget.service?.markCompleted();
    if (!mounted) return;
    setState(() => _completed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) return widget.child;
    return OnboardingView(onFinish: _complete, onSkip: _complete);
  }
}
