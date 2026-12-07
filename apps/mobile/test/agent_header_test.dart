import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/agent_view.dart';

/// En-tête de l'écran Agent : une seule rangée (pastille assistant + jauge de
/// contexte toujours visible), la jauge reflétant `ContextMeter`.
class _FakePreferences extends AgentPreferences {
  String? value;

  @override
  Future<String?> defaultEndpointId() async => value;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async =>
      value = endpointId;
}

void main() {
  late NoklyrDatabase db;
  late AgentRepository repo;
  late AgentViewModel vm;

  setUp(() async {
    db = NoklyrDatabase.memory();
    repo = AgentRepository(database: db);
    vm = AgentViewModel(
      repository: repo,
      toolsRegistry: LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: repo,
      ),
      preferences: _FakePreferences(),
    );
    await vm.initialize();
  });

  tearDown(() async {
    vm.dispose();
    await db.close();
  });

  Future<void> pumpAgent(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: AgentView(viewModel: vm),
      ),
    );
    // Pompage borné : un endpoint vivant garde un spinner, pumpAndSettle
    // attendrait son timeout complet.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('la jauge de contexte affiche N% et le couple used/window', (
    tester,
  ) async {
    await vm.addEndpoint(
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-chat',
    );
    await tester.pumpAndSettle();

    // 13 000 jetons consommés sur la fenêtre deepseek (1M) ⇒ « 1% · 13k/1M ».
    final conv = vm.selectedConversation!;
    await repo.updateConversation(conv.copyWith(contextPromptTokens: 13000));
    await vm.selectEndpoint(vm.selectedEndpoint!.id);

    await pumpAgent(tester);

    expect(ContextMeter.percent(vm.selectedConversation, vm.selectedEndpoint), 1);
    expect(find.byKey(const Key('agent-header-context')), findsOneWidget);
    expect(find.text('1% · 13k/1M'), findsOneWidget);
  });

  testWidgets('toucher la jauge ouvre la feuille de contexte', (tester) async {
    await vm.addEndpoint(
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-chat',
    );
    await tester.pumpAndSettle();
    await pumpAgent(tester);

    await tester.tap(find.byKey(const Key('composer-context')));
    await tester.pumpAndSettle();

    expect(find.text('Enregistrer'), findsWidgets);
  });

  testWidgets('le + du composer ouvre la feuille et applique le mode choisi', (
    tester,
  ) async {
    await vm.addEndpoint(
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-chat',
    );
    await tester.pumpAndSettle();
    await pumpAgent(tester);

    final before = vm.selectedEndpoint!.executionMode;

    await tester.tap(find.byKey(const Key('composer-plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demander').last);
    await tester.pumpAndSettle();

    expect(vm.selectedEndpoint!.executionMode, isNot(before));
  });

  testWidgets(
    'sur 360dp avec un projet actif, assistant + projet + jauge tiennent sans overflow',
    (tester) async {
      final cockpitRepo = CockpitRepository(database: db);
      final projectStore = ProjectStore(
        agentRepository: repo,
        cockpitRepository: cockpitRepo,
      );
      final registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: repo,
        cockpitRepository: cockpitRepo,
        projectStore: projectStore,
      );
      final vmWithProjects = AgentViewModel(
        repository: repo,
        toolsRegistry: registry,
        preferences: _FakePreferences(),
      );
      addTearDown(vmWithProjects.dispose);
      await vmWithProjects.initialize();

      final proj = await cockpitRepo.createProject(name: 'Ketsuna');
      await projectStore.saveProject(ProjectConfig.forProject(proj));
      await projectStore.setActiveProject(proj.id);

      await vmWithProjects.addEndpoint(
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
      );
      await tester.pumpAndSettle();

      final conv = vmWithProjects.selectedConversation!;
      await repo.updateConversation(conv.copyWith(contextPromptTokens: 8600));
      await vmWithProjects.selectEndpoint(vmWithProjects.selectedEndpoint!.id);

      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: AgentView(viewModel: vmWithProjects),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }

      expect(tester.takeException(), isNull);
      expect(find.text('DeepSeek'), findsOneWidget);
      expect(find.text('Ketsuna'), findsOneWidget);
      expect(find.byKey(const Key('agent-header-context')), findsOneWidget);
    },
  );
}