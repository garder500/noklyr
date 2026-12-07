import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/projects/views/projects_view.dart';

class _SpyProjectStore extends ProjectStore {
  _SpyProjectStore({
    required super.agentRepository,
    required super.cockpitRepository,
  });

  int saveCalls = 0;

  @override
  Future<ProjectConfig> saveProject(ProjectConfig config) {
    saveCalls++;
    return super.saveProject(config);
  }
}

void main() {
  late NoklyrDatabase db;
  late AgentRepository agentRepository;
  late CockpitRepository cockpitRepository;
  late NodesRepository nodesRepository;
  late StorageRepository storageRepository;
  late ProjectStore store;

  setUp(() {
    db = NoklyrDatabase.memory();
    agentRepository = AgentRepository(database: db);
    cockpitRepository = CockpitRepository(database: db);
    nodesRepository = NodesRepository(database: db);
    storageRepository = StorageRepository(database: db);
    store = ProjectStore(
      agentRepository: agentRepository,
      cockpitRepository: cockpitRepository,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpProjects(WidgetTester tester, {ProjectStore? custom}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: ProjectsView(
          store: custom ?? store,
          nodesRepository: nodesRepository,
          storageRepository: storageRepository,
          agentRepository: agentRepository,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openNewProject(WidgetTester tester) async {
    await tester.tap(find.text('+ Nouveau projet'));
    await tester.pumpAndSettle();
  }

  Future<void> expandSection(WidgetTester tester, String title) async {
    final finder = find.text(title);
    await tester.scrollUntilVisible(
      finder,
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    await tester.scrollUntilVisible(
      finder,
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> saveProjectForm(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('project-editor-save')));
    await tester.pumpAndSettle();
  }

  Future<void> selectDropdown(
    WidgetTester tester,
    Key key,
    String label,
  ) async {
    await tapVisible(tester, key);
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('liste vide ⇒ état vide en français', (tester) async {
    await pumpProjects(tester);

    expect(find.text('Aucun projet'), findsOneWidget);
    expect(find.text('+ Nouveau projet'), findsOneWidget);
  });

  testWidgets('création puis sauvegarde : aller-retour des champs', (
    tester,
  ) async {
    final node = await nodesRepository.createNode(
      label: 'VPS Paris',
      host: 'paris.example.net',
      username: 'root',
      authKind: SshAuthKind.password,
      password: 'secret',
    );
    final profile = await storageRepository.createProfile(
      label: 'Backups R2',
      provider: S3ProviderPreset.r2,
      endpoint: 'https://r2.example.net',
      region: 'auto',
      bucket: 'backups',
      accessKeyId: 'key',
      secretAccessKey: 'secret',
    );

    await pumpProjects(tester);
    await openNewProject(tester);

    await tester.enterText(
      find.byKey(const Key('project-name-field')),
      'Refonte Éclair',
    );
    await tester.pump();
    expect(find.text('refonte-eclair'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('project-slug-field')),
      'refonte-eclair',
    );
    await tester.enterText(
      find.byKey(const Key('project-description-field')),
      'Migration du back-office',
    );
    await tester.enterText(
      find.byKey(const Key('project-soul-field')),
      'Tu es un assistant de projet.',
    );

    await expandSection(tester, 'ACCÈS');
    await tapVisible(tester, Key('project-ssh-${node.id}'));
    await tapVisible(tester, Key('project-s3-${profile.id}'));

    await saveProjectForm(tester);

    final configs = await store.listProjects();
    expect(configs, hasLength(1));
    final config = configs.single;
    expect(config.name, 'Refonte Éclair');
    expect(config.slug, 'refonte-eclair');
    expect(config.soul, 'Tu es un assistant de projet.');
    expect(config.sshNodeIds, contains(node.id));
    expect(config.s3ProfileIds, contains(profile.id));
  });

  testWidgets('slug invalide ⇒ erreur visible et aucune sauvegarde', (
    tester,
  ) async {
    final spy = _SpyProjectStore(
      agentRepository: agentRepository,
      cockpitRepository: cockpitRepository,
    );
    await pumpProjects(tester, custom: spy);
    await openNewProject(tester);
    spy.saveCalls = 0;

    await tester.enterText(
      find.byKey(const Key('project-slug-field')),
      'Slug Invalide',
    );
    await saveProjectForm(tester);

    expect(
      find.text('Slug invalide : minuscules, chiffres et tirets uniquement.'),
      findsOneWidget,
    );
    expect(spy.saveCalls, 0);
  });

  testWidgets('suppression avec confirmation', (tester) async {
    final project = await cockpitRepository.createProject(name: 'Alpha');
    await store.listProjects();
    await pumpProjects(tester);

    expect(find.byKey(Key('project-tile-${project.id}')), findsOneWidget);
    await tester.tap(find.byKey(Key('project-delete-${project.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer le projet ?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('project-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(Key('project-tile-${project.id}')), findsNothing);
    expect(await store.listProjects(), isEmpty);
  });

  testWidgets('PopScope avertit puis abandonne les modifications', (
    tester,
  ) async {
    await cockpitRepository.createProject(name: 'Alpha');
    await pumpProjects(tester);
    await openNewProject(tester);
    await tester.enterText(
      find.byKey(const Key('project-name-field')),
      'Brouillon',
    );
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    await tester.tap(find.byKey(const Key('project-editor-stay')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('project-name-field')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('project-editor-discard')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('project-name-field')), findsNothing);
  });

  testWidgets('catégories Lecture / Écriture / Exécution persistées', (
    tester,
  ) async {
    await pumpProjects(tester);
    await openNewProject(tester);

    await selectDropdown(tester, const Key('project-policy-read'), 'Auto');
    await selectDropdown(
      tester,
      const Key('project-policy-write'),
      'Refuser',
    );
    await selectDropdown(tester, const Key('project-policy-exec'), 'Auto');
    await saveProjectForm(tester);

    final config = (await store.listProjects()).single;
    expect(config.policyForCategory(ToolAccessCategory.read), ToolPolicy.auto);
    expect(
      config.policyForCategory(ToolAccessCategory.write),
      ToolPolicy.deny,
    );
    expect(config.policyForCategory(ToolAccessCategory.exec), ToolPolicy.auto);
  });

  testWidgets('allowlist MCP vide ⇒ tous les outils autorisés', (
    tester,
  ) async {
    final server = await agentRepository.createExternalMcpServer(
      label: 'Serveur Docs',
      url: 'https://mcp.example.net',
    );
    await pumpProjects(tester);
    await openNewProject(tester);

    await expandSection(tester, 'MCP');
    await tapVisible(tester, Key('project-mcp-${server.id}'));
    await saveProjectForm(tester);

    final config = (await store.listProjects()).single;
    expect(config.mcpServerIds, contains(server.id));
    expect(config.mcpToolAllowlist[server.id], isEmpty);
    expect(config.allowsMcpTool(server.id, 'n_importe_quel_outil'), isTrue);
  });

  testWidgets('annuler un nouveau projet ne crée aucun brouillon orphelin', (
    tester,
  ) async {
    await pumpProjects(tester);
    await openNewProject(tester);
    expect(await store.listProjects(), isEmpty);

    await tester.enterText(
      find.byKey(const Key('project-name-field')),
      'Brouillon annulé',
    );
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('project-editor-discard')));
    await tester.pumpAndSettle();

    expect(await store.listProjects(), isEmpty);
    expect(find.text('Aucun projet'), findsOneWidget);
  });

  testWidgets('activation en 1 clic depuis la liste + sélecteur MCP visuel + outils natifs', (
    tester,
  ) async {
    final existing = await cockpitRepository.createProject(name: 'Prod');
    final server = await agentRepository.createExternalMcpServer(
      label: 'GitHub',
      url: 'https://mcp.example.net',
    );
    await agentRepository.updateExternalMcpServer(
      server.copyWith(
        cachedToolsJson: jsonEncode([
          {'name': 'list_issues', 'description': 'List issues'},
          {'name': 'delete_repo', 'description': 'Delete repo'},
        ]),
      ),
    );

    await pumpProjects(tester);

    // 1-click activate toggle on existing project card.
    await tester.tap(find.byKey(Key('project-activate-${existing.id}')));
    await tester.pumpAndSettle();
    expect(await store.activeProjectId(), existing.id);
    expect(find.text('Actif'), findsOneWidget);

    // Open existing project editor: test visual MCP tool selector & native group toggles.
    await tester.tap(find.byKey(Key('project-tile-${existing.id}')));
    await tester.pumpAndSettle();

    await expandSection(tester, 'MCP');
    await tapVisible(tester, Key('project-mcp-${server.id}'));
    await tapVisible(tester, Key('project-mcp-custom-${server.id}'));
    // Uncheck destructive tool.
    await tapVisible(
      tester,
      Key('project-mcp-tool-${server.id}-delete_repo'),
    );

    await expandSection(tester, 'OUTILS NATIFS');
    await tapVisible(tester, const Key('project-native-web'));

    await saveProjectForm(tester);

    final updated = (await store.getProject(existing.id))!;
    expect(updated.mcpToolAllowlist[server.id], ['list_issues']);
    expect(updated.allowsMcpTool(server.id, 'delete_repo'), isFalse);
    expect(updated.disabledNativeToolGroups, contains(NativeToolGroup.web));
    expect(updated.allowsNativeTool('web_search'), isFalse);
  });
}
