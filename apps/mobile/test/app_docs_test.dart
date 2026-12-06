import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/app_docs.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// The model used to answer "Game API" with a generic guess and burn tokens.
/// The prompt map and the search tool are the fix; both are asserted here.
void main() {
  test('the prompt map defines the app vocabulary', () {
    final prompt = AppDocs.capabilitiesPrompt;
    expect(prompt, contains('Game API'));
    expect(prompt, contains('Mini-Tools'));
    expect(prompt, contains('search_docs'));
    expect(prompt, contains('multijoueur'));
    expect(prompt, contains('noklyr_patch_minigame'));
    expect(prompt, contains('matches'));
    for (final tab in ['Agent', 'Workspace', 'Infra', 'Réglages']) {
      expect(prompt, contains(tab), reason: 'missing tab $tab');
    }
    expect(prompt, contains('Mode Plan'));
    expect(prompt, contains('ask_user'));
  });

  group('search', () {
    test('"Game API" resolves to the Mini-Tools documentation with patch, matches & multiplayer', () {
      final result = AppDocs.search('Game API');
      expect(result, contains('minigames'));
      expect(result, contains('NoklyrGame.reportScore'));
      expect(result, contains('noklyr_create_minigame'));
      expect(result, contains('noklyr_read_minigame'));
      expect(result, contains('noklyr_patch_minigame'));
      expect(result, contains('noklyr_minigame_matches'));
      expect(result, contains('NoklyrGame.getConfig'));
      expect(result, contains('NoklyrMultiplayer'));
    });

    test('multiplayer queries resolve to the multiplayer section', () {
      for (final q in ['multijoueur', 'multiplayer', 'relais']) {
        final result = AppDocs.search(q);
        expect(result, contains('multiplayer'));
        expect(result, contains('window.NoklyrMultiplayer'));
        expect(result, contains('Wi-Fi partagé'));
        expect(result, contains('Hotspot'));
        expect(result, contains('Wi-Fi Direct'));
      }
    });

    test('accents and case do not matter', () {
      expect(AppDocs.search('CLE HOTE'), contains('host_key_unverified'));
      expect(AppDocs.search('panneaux'), contains('noklyr_create_panel'));
    });

    test('panel kinds are documented with their payloads', () {
      final result = AppDocs.search('panneau statusList');
      expect(result, contains('statusList'));
      expect(result, contains('services'));
      expect(result, contains('refreshSeconds'));
    });

    test('an unknown term returns the topic index, not an empty string', () {
      final result = AppDocs.search('quantum flux capacitor');
      expect(result, contains('Aucune documentation'));
      expect(result, contains('Sujets disponibles'));
      expect(result, contains('minigames'));
    });
  });

  test('the composed suffix always starts with the capability map', () {
    final alone = AppDocs.composeSuffix();
    expect(alone, contains('Game API'));

    final composed = AppDocs.composeSuffix(
      toolSuffix: 'CODE MODE',
      runtimeSuffix: 'RUNTIME',
    );
    expect(
      composed.indexOf('Game API'),
      lessThan(composed.indexOf('CODE MODE')),
    );
    expect(
      composed.indexOf('CODE MODE'),
      lessThan(composed.indexOf('RUNTIME')),
    );
    expect(composed, contains('RUNTIME'));
  });

  test(
    'search_docs is exposed as a tool and answers through the registry',
    () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: AgentRepository(database: db),
      );

      final tools = await registry.buildToolCatalog(
        AgentEndpoint(
          id: 'e1',
          label: 'Test',
          baseUrl: 'https://api.test',
          kind: AgentBackendKind.openAiCompatible,
          model: 'm',
          createdAt: DateTime(2026),
        ),
      );
      expect(tools.map((t) => t.name), contains('search_docs'));

      final answer = await registry.executeTool(
        tools.firstWhere((t) => t.name == 'search_docs'),
        {'query': 'Game API'},
      );
      expect(answer, contains('NoklyrGame'));
    },
  );
}
