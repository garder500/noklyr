import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/projects/widgets/active_project_pill.dart';

void main() {
  late NoklyrDatabase db;
  late CockpitRepository cockpitRepository;
  late ProjectStore store;

  setUp(() {
    db = NoklyrDatabase.memory();
    cockpitRepository = CockpitRepository(database: db);
    store = ProjectStore(
      agentRepository: AgentRepository(database: db),
      cockpitRepository: cockpitRepository,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpPill(
    WidgetTester tester, {
    required VoidCallback onManage,
    VoidCallback? onChanged,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.topLeft,
              child: ActiveProjectPill(
                store: store,
                onManage: onManage,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('aucun projet actif ⇒ pastille icône seule, feuille explicite', (
    tester,
  ) async {
    await pumpPill(tester, onManage: () {});

    // Compacte dans l'en-tête : icône seule, libellé dans la feuille.
    expect(find.byKey(const Key('project-pill')), findsOneWidget);
    expect(find.text('Aucun projet'), findsNothing);
    expect(find.byIcon(Icons.folder_outlined), findsOneWidget);

    await tester.tap(find.byKey(const Key('project-pill')));
    await tester.pumpAndSettle();
    expect(find.text('Aucun projet'), findsOneWidget);
  });

  testWidgets('sélection ⇒ setActiveProject et pastille à jour', (
    tester,
  ) async {
    final project = await cockpitRepository.createProject(name: 'Alpha');
    var changed = 0;
    await pumpPill(tester, onManage: () {}, onChanged: () => changed++);

    await tester.tap(find.byKey(const Key('project-pill')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('project-option-${project.id}')));
    await tester.pumpAndSettle();

    expect(await store.activeProjectId(), project.id);
    expect(find.text('Alpha'), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('« Gérer les projets… » appelle onManage', (tester) async {
    var managed = 0;
    await pumpPill(tester, onManage: () => managed++);

    await tester.tap(find.byKey(const Key('project-pill')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('project-manage')));
    await tester.pumpAndSettle();

    expect(managed, 1);
  });
}
