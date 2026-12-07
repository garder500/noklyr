import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/main.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/add_external_mcp_view.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/projects/views/projects_view.dart';
import 'package:noklyr/ui/features/settings/views/settings_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_view.dart';

class _InMemoryPrefs extends AgentPreferences {
  String? storedDefaultEndpoint;
  String? storedLocale;

  @override
  Future<String?> defaultEndpointId() async => storedDefaultEndpoint;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async {
    storedDefaultEndpoint = endpointId;
  }

  @override
  Future<String?> localeCode() async => storedLocale;

  @override
  Future<void> setLocaleCode(String? code) async {
    storedLocale = code;
  }
}

class _TestHarness {
  _TestHarness._({
    required this.db,
    required this.nodesRepo,
    required this.nodesVm,
    required this.storageRepo,
    required this.storageVm,
    required this.agentRepo,
    required this.cockpitRepo,
    required this.apiConnectorsRepo,
    required this.cockpitVm,
    required this.automationsVm,
    required this.toolsRegistry,
    required this.agentVm,
    required this.vaultVm,
    required this.sessionManager,
    required this.projectStore,
  });

  final NoklyrDatabase db;
  final NodesRepository nodesRepo;
  final NodesViewModel nodesVm;
  final StorageRepository storageRepo;
  final StorageViewModel storageVm;
  final AgentRepository agentRepo;
  final CockpitRepository cockpitRepo;
  final ApiConnectorsRepository apiConnectorsRepo;
  final CockpitViewModel cockpitVm;
  final AutomationsViewModel automationsVm;
  final LocalToolsRegistry toolsRegistry;
  final AgentViewModel agentVm;
  final VaultViewModel vaultVm;
  final SshSessionManager sessionManager;
  final ProjectStore projectStore;

  static Future<_TestHarness> create(WidgetTester tester) async {
    final db = NoklyrDatabase.memory();
    addTearDown(db.close);

    final nodesRepo = NodesRepository(database: db);
    final nodesVm = NodesViewModel(repository: nodesRepo);
    await nodesVm.initialize();

    final storageRepo = StorageRepository(database: db);
    final storageVm = StorageViewModel(repository: storageRepo);
    await storageVm.initialize();

    final agentRepo = AgentRepository(database: db);
    final automationsRepo = AutomationsRepository(database: db);
    final cockpitRepo = CockpitRepository(database: db);
    final apiConnectorsRepo = ApiConnectorsRepository(database: db);
    final notifications = NotificationService(enabled: false);

    final cockpitVm = CockpitViewModel(
      repository: cockpitRepo,
      onDeviceAi: OnDeviceAiService(agentRepository: agentRepo),
    );
    await cockpitVm.initialize();
    addTearDown(cockpitVm.dispose);

    final loopService = BackgroundLoopService(
      automationsRepository: automationsRepo,
      nodesRepository: nodesRepo,
      agentRepository: agentRepo,
      notificationService: notifications,
    );
    final automationsVm = AutomationsViewModel(
      repository: automationsRepo,
      notificationService: notifications,
      loopService: loopService,
    );
    await automationsVm.initialize();

    final toolsRegistry = LocalToolsRegistry(
      nodesRepository: nodesRepo,
      storageRepository: storageRepo,
      agentRepository: agentRepo,
      automationsRepository: automationsRepo,
      cockpitRepository: cockpitRepo,
      apiConnectorsRepository: apiConnectorsRepo,
      notificationService: notifications,
    );
    final agentVm = AgentViewModel(
      repository: agentRepo,
      toolsRegistry: toolsRegistry,
      preferences: _InMemoryPrefs(),
    );
    await agentVm.initialize();
    addTearDown(agentVm.dispose);

    final vaultVm = VaultViewModel(repository: McpPeersRepository(database: db));
    await vaultVm.initialize();

    final sessionManager = SshSessionManager();
    addTearDown(sessionManager.dispose);

    final projectStore = ProjectStore(
      agentRepository: agentRepo,
      cockpitRepository: cockpitRepo,
    );

    return _TestHarness._(
      db: db,
      nodesRepo: nodesRepo,
      nodesVm: nodesVm,
      storageRepo: storageRepo,
      storageVm: storageVm,
      agentRepo: agentRepo,
      cockpitRepo: cockpitRepo,
      apiConnectorsRepo: apiConnectorsRepo,
      cockpitVm: cockpitVm,
      automationsVm: automationsVm,
      toolsRegistry: toolsRegistry,
      agentVm: agentVm,
      vaultVm: vaultVm,
      sessionManager: sessionManager,
      projectStore: projectStore,
    );
  }
}

void _setNarrowViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _localizedApp(Locale locale, Widget child) => MaterialApp(
  theme: NoklyrTheme.dark(),
  localizationsDelegates: LocaleController.localizationsDelegates,
  supportedLocales: LocaleController.supportedLocales,
  locale: locale,
  home: child,
);

void main() {
  group('LocaleController', () {
    test('loads, persists and clears preferred locale', () async {
      final prefs = _InMemoryPrefs();
      final ctrl = await LocaleController.load(prefs);
      expect(ctrl.locale, isNull);

      var notified = 0;
      ctrl.addListener(() => notified++);

      await ctrl.setLocale(const Locale('en'));
      expect(ctrl.locale, const Locale('en'));
      expect(prefs.storedLocale, 'en');
      expect(notified, 1);

      await ctrl.setLocale(const Locale('fr'));
      expect(ctrl.locale, const Locale('fr'));
      expect(prefs.storedLocale, 'fr');
      expect(notified, 2);

      // Unsupported locale normalizes to null (system default).
      await ctrl.setLocale(const Locale('de'));
      expect(ctrl.locale, isNull);
      expect(prefs.storedLocale, isNull);
      expect(notified, 3);

      // Reload reflects persisted value.
      prefs.storedLocale = 'en';
      final reloaded = await LocaleController.load(prefs);
      expect(reloaded.locale, const Locale('en'));
    });

    test('localeResolutionCallback matches fr/en or falls back cleanly', () {
      expect(
        LocaleController.localeResolutionCallback(
          const Locale('fr', 'CA'),
          LocaleController.supportedLocales,
        ),
        const Locale('fr'),
      );
      expect(
        LocaleController.localeResolutionCallback(
          const Locale('en', 'GB'),
          LocaleController.supportedLocales,
        ),
        const Locale('en'),
      );
      expect(
        LocaleController.localeResolutionCallback(
          const Locale('es'),
          LocaleController.supportedLocales,
        ),
        const Locale('en'),
      );
      expect(
        LocaleController.localeResolutionCallback(
          null,
          LocaleController.supportedLocales,
        ),
        const Locale('fr'),
      );
    });
  });

  group('Zero-overflow i18n rendering at 360x780', () {
    for (final locale in const [Locale('fr'), Locale('en')]) {
      final tag = locale.languageCode;
      final isEn = tag == 'en';

      testWidgets('NoklyrShell renders in $tag without overflow', (
        tester,
      ) async {
        _setNarrowViewport(tester);
        final h = await _TestHarness.create(tester);
        final localeCtrl = LocaleController(initialLocale: locale);

        await tester.pumpWidget(
          NoklyrApp(
            themeController: ThemeController(initialMode: ThemeMode.dark),
            localeController: localeCtrl,
            cockpitViewModel: h.cockpitVm,
            nodesRepository: h.nodesRepo,
            nodesViewModel: h.nodesVm,
            storageViewModel: h.storageVm,
            agentViewModel: h.agentVm,
            vaultViewModel: h.vaultVm,
            automationsViewModel: h.automationsVm,
            apiConnectorsRepository: h.apiConnectorsRepo,
            sessionManager: h.sessionManager,
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(isEn ? 'No assistant configured' : 'Aucun assistant configuré'),
          findsOneWidget,
        );
        expect(find.text(isEn ? 'Settings' : 'Réglages'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('WorkspaceView & SettingsView render in $tag without overflow', (
        tester,
      ) async {
        _setNarrowViewport(tester);
        final h = await _TestHarness.create(tester);
        final localeCtrl = LocaleController(initialLocale: locale);

        await tester.pumpWidget(
          _localizedApp(
            locale,
            WorkspaceView(
              cockpitViewModel: h.cockpitVm,
              cockpitRepository: h.cockpitRepo,
              nodesRepository: h.nodesRepo,
              storageRepository: h.storageRepo,
              projectStore: h.projectStore,
              agentViewModel: h.agentVm,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(isEn ? 'Files' : 'Fichiers'), findsOneWidget);
        expect(find.text(isEn ? 'Projects' : 'Projets'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _localizedApp(
            locale,
            SettingsView(
              themeController: ThemeController(initialMode: ThemeMode.dark),
              localeController: localeCtrl,
              agentViewModel: h.agentVm,
              nodesViewModel: h.nodesVm,
              storageViewModel: h.storageVm,
              vaultViewModel: h.vaultVm,
              automationsViewModel: h.automationsVm,
              apiConnectorsRepository: h.apiConnectorsRepo,
              cockpitRepository: h.cockpitRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(isEn ? 'Language' : 'Langue'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(isEn ? 'Language' : 'Langue'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'ProjectsView, AddAgentEndpointView & AddExternalMcpView render in $tag without overflow',
        (tester) async {
          _setNarrowViewport(tester);
          final h = await _TestHarness.create(tester);

          await tester.pumpWidget(
            _localizedApp(
              locale,
              ProjectsView(
                store: h.projectStore,
                nodesRepository: h.nodesRepo,
                storageRepository: h.storageRepo,
                agentRepository: h.agentRepo,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(isEn ? 'Projects' : 'Projets'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _localizedApp(locale, AddAgentEndpointView(viewModel: h.agentVm)),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _localizedApp(locale, AddExternalMcpView(viewModel: h.agentVm)),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(isEn ? 'Add MCP Server' : 'Ajouter un serveur MCP'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
