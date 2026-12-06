import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/minitools/views/mini_games_view.dart';

class _FakePreferences extends AgentPreferences {
  String? value;

  @override
  Future<String?> defaultEndpointId() async => value;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async {
    value = endpointId;
  }
}

void main() {
  late NoklyrDatabase db;
  late MiniGamesRepository gamesRepo;
  late AgentViewModel agentVm;

  setUp(() async {
    db = NoklyrDatabase.memory();
    final agentRepo = AgentRepository(database: db);
    gamesRepo = MiniGamesRepository(db);
    agentVm = AgentViewModel(
      repository: agentRepo,
      preferences: _FakePreferences(),
      toolsRegistry: LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
      ),
    );
    await agentVm.initialize();

    final game = await gamesRepo.createGame(
      title: 'Empire Incrémental Chronos & Énergie Galactique',
      description:
          'Jeu incrémental solo longue durée : 12 générations de réacteurs quantiques et prestiges.',
      category: 'game',
      htmlCode: '<!doctype html><html><body>OK</body></html>',
      createdBy: 'Agent',
    );
    await gamesRepo.updateHighScore(game.id, 1117);
    for (var i = 0; i < 33; i++) {
      await gamesRepo.upsertArtifact(
        gameId: game.id,
        name: 'sprite_$i.svg',
        content: '<svg viewBox="0 0 10 10"></svg>',
      );
    }
    for (var i = 0; i < 12; i++) {
      await gamesRepo.createMatch(gameId: game.id, name: 'Partie ${i + 1}');
    }
  });

  tearDown(() async {
    agentVm.dispose();
    await db.close();
  });

  testWidgets(
    'MiniGamesView renders card with 33 assets, 12 matches, long title and 1.3x text scale without overflow on 360dp width',
    (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: MiniGamesView(
            repository: gamesRepo,
            agentViewModel: agentVm,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(
        find.text('Empire Incrémental Chronos & Énergie Galactique'),
        findsOneWidget,
      );
      expect(find.text('33 assets'), findsOneWidget);
      expect(find.text('12 parties'), findsOneWidget);
      expect(find.text('TOP 1117'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
