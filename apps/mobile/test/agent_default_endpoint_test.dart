import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/device_harness_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// Remplace le magasin chiffré : on teste la persistance, pas le keystore.
class _FakePreferences extends AgentPreferences {
  String? value;

  @override
  Future<String?> defaultEndpointId() async => value;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async {
    final trimmed = endpointId?.trim();
    value = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

AgentViewModel _buildVm(
  NoklyrDatabase db,
  AgentRepository repo,
  LocalToolsRegistry registry,
  AgentPreferences prefs,
) =>
    AgentViewModel(
      repository: repo,
      toolsRegistry: registry,
      preferences: prefs,
    );

void main() {
  group('Assistant par défaut', () {
    late NoklyrDatabase db;
    late AgentRepository repo;
    late LocalToolsRegistry registry;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = AgentRepository(database: db);
      registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: repo,
        deviceHarnessService: DeviceHarnessService(
          invoker: (_, _) async => const <String, dynamic>{},
        ),
      );
    });

    tearDown(() => db.close());

    test('restaure l’assistant mémorisé, pas le premier de la liste', () async {
      final prefs = _FakePreferences();
      final first = _buildVm(db, repo, registry, prefs);
      addTearDown(first.dispose);
      await first.initialize();
      final a = await first.addEndpoint(
        label: 'A · premier',
        baseUrl: 'https://a.example/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'a-model',
      );
      final b = await first.addEndpoint(
        label: 'B · défaut',
        baseUrl: 'https://b.example/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'b-model',
      );
      expect(b.id, isNot(a.id));

      await first.setDefaultEndpoint(b.id);
      expect(prefs.value, b.id, reason: 'le défaut doit être persisté');
      expect(first.isDefaultEndpoint(b.id), isTrue);
      expect(first.isDefaultEndpoint(a.id), isFalse);

      // Simule un redémarrage : nouveau ViewModel, même préférences.
      final restarted = _buildVm(db, repo, registry, prefs);
      addTearDown(restarted.dispose);
      await restarted.initialize();

      expect(restarted.endpoints.length, 2);
      expect(
        restarted.selectedEndpoint?.id,
        b.id,
        reason: 'sans restauration, le VM retombe sur endpoints.first',
      );
      expect(restarted.defaultEndpoint?.id, b.id);
    });

    test('changer d’assistant met à jour le défaut persistant', () async {
      final prefs = _FakePreferences();
      final vm = _buildVm(db, repo, registry, prefs);
      addTearDown(vm.dispose);
      await vm.initialize();
      final a = await vm.addEndpoint(
        label: 'A',
        baseUrl: 'https://a.example/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'a',
      );
      final b = await vm.addEndpoint(
        label: 'B',
        baseUrl: 'https://b.example/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'b',
      );
      expect(prefs.value, b.id, reason: 'le dernier créé devient le défaut');

      await vm.selectEndpoint(a.id);
      expect(prefs.value, a.id);
      expect(vm.isDefaultEndpoint(a.id), isTrue);
    });

    test('supprimer l’assistant par défaut purge la préférence', () async {
      final prefs = _FakePreferences();
      final vm = _buildVm(db, repo, registry, prefs);
      addTearDown(vm.dispose);
      await vm.initialize();
      final a = await vm.addEndpoint(
        label: 'A',
        baseUrl: 'https://a.example/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'a',
      );
      expect(prefs.value, a.id);

      await vm.deleteSelectedEndpoint();

      expect(vm.endpoints, isEmpty);
      expect(prefs.value, isNull);
      expect(vm.defaultEndpoint, isNull);
    });
  });
}
