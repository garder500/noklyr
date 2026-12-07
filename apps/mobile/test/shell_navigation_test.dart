import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
import 'package:noklyr/data/services/onboarding_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/main.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/editor/code_editor_view.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/onboarding/onboarding_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart';

/// Le keystore ne répond jamais sous fake async : sans ce double,
/// `await vm.initialize()` reste bloqué sur le canal de plateforme.
class _FakePreferences extends AgentPreferences {
  String? value;

  @override
  Future<String?> defaultEndpointId() async => value;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async =>
      value = endpointId;
}

/// VFS déterministe : aucune I/O disque, donc aucun risque de blocage sous
/// fake async. Le parcours réel (NoklyrVfs + WorkspaceStore) est couvert par
/// le test unitaire `NoklyrVfs liste un workspace réel` plus bas.
class _FakeVfs extends NoklyrVfs {
  _FakeVfs()
    : super(workspace: WorkspaceStore(rootDir: Directory('/nonexistent')));

  final Map<String, List<VfsEntry>> listings = {};
  final Map<String, String> files = {};

  @override
  Future<List<VfsEntry>> list(
    String rawPath, {
    int depth = 1,
    bool includeHidden = false,
  }) async => listings[rawPath] ?? const <VfsEntry>[];

  @override
  Future<VfsReadResult> read(
    String rawPath, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final content = files[rawPath] ?? '';
    return VfsReadResult(
      path: rawPath,
      content: content,
      totalLines: content.split('\n').length,
    );
  }
}

Widget _wrap(Widget child) => MaterialApp(
  theme: NoklyrTheme.dark(),
  home: child,
);

Future<void> _pumpShell(WidgetTester tester) async {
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

  final registry = LocalToolsRegistry(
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
    toolsRegistry: registry,
    preferences: _FakePreferences(),
  );
  await agentVm.initialize();
  addTearDown(agentVm.dispose);

  final vaultVm = VaultViewModel(repository: McpPeersRepository(database: db));
  await vaultVm.initialize();

  final sessionManager = SshSessionManager();
  addTearDown(sessionManager.dispose);

  await tester.pumpWidget(
    NoklyrApp(
      themeController: ThemeController(initialMode: ThemeMode.dark),
      localeController: LocaleController(initialLocale: const Locale('fr')),
      cockpitViewModel: cockpitVm,
      nodesRepository: nodesRepo,
      nodesViewModel: nodesVm,
      storageViewModel: storageVm,
      agentViewModel: agentVm,
      vaultViewModel: vaultVm,
      automationsViewModel: automationsVm,
      apiConnectorsRepository: apiConnectorsRepo,
      sessionManager: sessionManager,
      skipSplash: true,
    ),
  );
  await tester.pumpAndSettle();
}

int _selectedTab(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

Finder _tab(String label) => find.descendant(
  of: find.byType(NavigationBar),
  matching: find.text(label),
);

Finder _appBarTitle(String title) => find.descendant(
  of: find.byType(AppBar),
  matching: find.text(title),
);

void main() {
  group('Shell 4 onglets', () {
    testWidgets(
      'Agent est l’accueil, Workspace/Infra/Réglages naviguent sans overflow',
      (tester) async {
        // Écran étroit (360 × 666 dp) : c'est là que les libellés débordent.
        tester.view.physicalSize = const Size(1080, 2000);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await _pumpShell(tester);

        // 1. Les 4 destinations existent et Agent (index 0) est l'accueil.
        final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(nav.destinations.length, 4);
        expect(nav.selectedIndex, 0);
        expect(find.text('Aucun assistant configuré'), findsOneWidget);
        final labels = nav.destinations
            .whereType<NavigationDestination>()
            .map((d) => d.label)
            .toList();
        expect(labels, ['Agent', 'Workspace', 'Infra', 'Réglages']);
        expect(tester.takeException(), isNull);

        // 2. Workspace : titre visible, 3 sections & mini-outils directs.
        await tester.tap(_tab('Workspace'));
        await tester.pumpAndSettle();
        expect(_selectedTab(tester), 1);
        expect(_appBarTitle('Workspace'), findsOneWidget);
        expect(find.text('Fichiers'), findsOneWidget);
        expect(find.text('Projets'), findsOneWidget);
        expect(find.text('Cockpit'), findsOneWidget);
        expect(find.text('Plans'), findsOneWidget);
        expect(find.text('SOUL'), findsOneWidget);
        expect(find.text('Skills'), findsOneWidget);
        expect(find.text('Cockpit & Mini-Tools'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Translate Pro'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Translate Pro'), findsOneWidget);
        expect(find.text('OCR Scanner'), findsOneWidget);
        expect(find.text('QR & Barcode'), findsOneWidget);
        expect(find.text('Dev & Entities'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2b. Cockpit poussé : plus de switcher Mini-outils ni Quick Translate.
        await tester.scrollUntilVisible(
          find.text('Cockpit'),
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Cockpit'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cockpit'));
        await tester.pumpAndSettle();
        expect(_appBarTitle('Cockpit'), findsOneWidget);
        expect(find.text('Mini-outils'), findsNothing);
        expect(find.text('Quick Translate'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Retour'));
        await tester.pumpAndSettle();

        // 3. Infra : SSH par défaut, puis S3 (la sélection est mémorisée).
        await tester.tap(_tab('Infra'));
        await tester.pumpAndSettle();
        expect(_selectedTab(tester), 2);
        expect(find.text('SSH'), findsOneWidget);
        expect(find.text('S3'), findsOneWidget);
        expect(find.text('Companion'), findsOneWidget);
        expect(find.text('Aucun nœud SSH'), findsOneWidget);

        await tester.tap(find.text('S3'));
        await tester.pumpAndSettle();
        expect(find.text('Aucun compte S3 configuré'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 4. Réglages : index des écrans de configuration.
        await tester.tap(_tab('Réglages'));
        await tester.pumpAndSettle();
        expect(_selectedTab(tester), 3);
        expect(_appBarTitle('Réglages'), findsOneWidget);
        expect(find.text('Assistants'), findsOneWidget);
        expect(find.text('Clés & secrets'), findsOneWidget);
        // L'index des réglages s'allonge (Projets…) : on déroule la liste
        // avant d'exiger une entrée du bas.
        await tester.scrollUntilVisible(
          find.text('Runtimes sandbox'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Runtimes sandbox'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Workspace › Fichiers', () {
    testWidgets('descend dans un dossier et prévisualise un fichier texte', (
      tester,
    ) async {
      final vfs = _FakeVfs();
      vfs.listings['/'] = [
        const VfsEntry(path: '/plans', name: 'plans', isDir: true),
        const VfsEntry(path: '/notes.md', name: 'notes.md', isDir: false),
      ];
      vfs.listings['/plans'] = [
        const VfsEntry(
          path: '/plans/jour-1.md',
          name: 'jour-1.md',
          isDir: false,
          sizeBytes: 2048,
        ),
      ];
      vfs.files['/plans/jour-1.md'] = '# Plan\n\nligne 2 du plan';

      await tester.pumpWidget(_wrap(WorkspaceFilesView(vfs: vfs)));
      await tester.pumpAndSettle();

      expect(find.text('plans'), findsOneWidget);
      expect(find.text('notes.md'), findsOneWidget);

      await tester.tap(find.text('plans'));
      await tester.pumpAndSettle();
      expect(find.text('jour-1.md'), findsOneWidget);

      await tester.tap(find.text('jour-1.md'));
      await tester.pumpAndSettle();

      expect(find.byType(CodeEditorView), findsOneWidget);
      // Fichier court : il s'ouvre dans l'éditeur plein écran.
      expect(find.text('Lint'), findsOneWidget);
      final editor = tester.widget<TextField>(
        find.byKey(const ValueKey('editor-field')),
      );
      expect(editor.controller!.text, contains('ligne 2 du plan'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('tronque l’aperçu à 200 lignes et le signale', (tester) async {
      final vfs = _FakeVfs();
      vfs.listings['/'] = [
        const VfsEntry(path: '/log.txt', name: 'log.txt', isDir: false),
      ];
      final lines = List<String>.generate(250, (i) => 'ligne ${i + 1}');
      vfs.files['/log.txt'] = lines.join('\n');

      await tester.pumpWidget(_wrap(WorkspaceFilesView(vfs: vfs)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('log.txt'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Aperçu limité à 200 lignes'),
        findsOneWidget,
      );
      final preview = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(preview.data!.split('\n').length, 200);
      expect(preview.data, isNot(contains('ligne 201')));
    });

    testWidgets('état vide explicite en français', (tester) async {
      final vfs = _FakeVfs();
      await tester.pumpWidget(_wrap(WorkspaceFilesView(vfs: vfs)));
      await tester.pumpAndSettle();
      expect(find.text('Dossier vide'), findsOneWidget);
    });
  });

  group('Onboarding', () {
    test('le marqueur est injectable et persiste', () async {
      final dir = await Directory.systemTemp.createTemp('noklyr_onboarding');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final service = OnboardingService(supportDir: dir);

      expect(await service.isCompleted(), isFalse);
      await service.markCompleted();
      expect(await service.isCompleted(), isTrue);
      expect(
        File('${dir.path}/onboarding_v1.done').existsSync(),
        isTrue,
        reason: 'marqueur dans le dossier support de l’app',
      );

      await service.reset();
      expect(await service.isCompleted(), isFalse);
    });

    testWidgets('3 étapes, Suivant puis Terminer', (tester) async {
      var finished = 0;
      await tester.pumpWidget(
        _wrap(OnboardingView(onFinish: () async => finished++)),
      );

      expect(find.text('Noklyr, ton cockpit local-first'), findsOneWidget);
      expect(find.text('Étape 1 / 3'), findsOneWidget);
      expect(find.text('Retour'), findsNothing);

      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(find.text('Connecte ton premier assistant'), findsOneWidget);
      expect(find.text('Étape 2 / 3'), findsOneWidget);
      expect(find.text('Retour'), findsOneWidget);

      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(find.text('Workspace & Infra'), findsOneWidget);
      expect(find.text('Étape 3 / 3'), findsOneWidget);

      await tester.tap(find.text('Terminer'));
      await tester.pumpAndSettle();
      expect(finished, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('« Passer » termine aussi l’onboarding', (tester) async {
      var finished = 0;
      await tester.pumpWidget(
        _wrap(OnboardingView(onFinish: () async => finished++)),
      );
      await tester.tap(find.text('Passer'));
      await tester.pumpAndSettle();
      expect(finished, 1);
    });
  });

  group('NoklyrVfs réel', () {
    test('liste un workspace réel et lit un fichier', () async {
      final dir = await Directory.systemTemp.createTemp('noklyr_ws');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = WorkspaceStore(rootDir: dir);
      await store.ensureInitialized();
      final vfs = NoklyrVfs(workspace: store);
      await vfs.write('/plans/demo.md', '# Demo\ncontenu');

      final root = await vfs.list('/');
      expect(root.map((e) => e.name), contains('plans'));

      final plans = await vfs.list('/plans');
      expect(plans.map((e) => e.name), contains('demo.md'));

      final read = await vfs.read('/plans/demo.md');
      expect(read.content, contains('contenu'));
    });
  });
}
