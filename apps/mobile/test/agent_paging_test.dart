import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// A long thread must be paged: a wide context for the agent, a narrow window
/// for the renderer.
void main() {
  late NoklyrDatabase db;
  late AgentRepository repo;

  setUp(() {
    db = NoklyrDatabase.memory();
    repo = AgentRepository(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<AgentEndpoint> seed({required int count}) async {
    final endpoint = await repo.createEndpoint(
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-chat',
    );
    final conversation = await repo.createConversation(
      endpointId: endpoint.id,
      title: 'Long',
    );
    for (var i = 1; i <= count; i++) {
      await repo.saveMessage(
        endpointId: endpoint.id,
        conversationId: conversation.id,
        role: AgentMessageRole.user,
        content: 'message $i',
      );
    }
    return endpoint;
  }

  AgentViewModel buildViewModel() => AgentViewModel(
        repository: repo,
        toolsRegistry: LocalToolsRegistry(
          nodesRepository: NodesRepository(database: db),
          storageRepository: StorageRepository(database: db),
          agentRepository: repo,
        ),
      );

  test('listMessages keeps only the newest page, in chronological order',
      () async {
    final endpoint = await seed(count: 45);
    final conversation = (await repo.listConversations(endpoint.id)).single;

    final page = await repo.listMessages(conversation.id, limit: 10);
    expect(page.length, 10);
    expect(page.first.content, 'message 36');
    expect(page.last.content, 'message 45');

    expect(await repo.countMessages(conversation.id), 45);
  });

  test('the renderer gets a narrow window of the loaded context', () async {
    await seed(count: 250);
    final vm = buildViewModel();
    await vm.initialize();

    // 250 fit in the 400-message context page, but only 60 are rendered.
    expect(vm.visibleMessages.length, 60);
    expect(vm.visibleMessages.first.content, 'message 191');
    expect(vm.visibleMessages.last.content, 'message 250');
    expect(vm.hasHiddenLoaded, isTrue);
    expect(vm.hasOlderInDb, isFalse);
    expect(vm.hasOlderMessages, isTrue);

    await vm.loadOlderMessages();
    expect(vm.visibleMessages.length, 120);
    expect(vm.visibleMessages.first.content, 'message 131');

    vm.dispose();
  });

  test('scrolling past the loaded buffer pulls another database page',
      () async {
    await seed(count: 450);
    final vm = buildViewModel();
    await vm.initialize();

    // The context page holds the newest 400: messages 51..450.
    expect(vm.visibleMessages.last.content, 'message 450');
    expect(vm.hasOlderInDb, isTrue);

    // Reveal the loaded buffer: the 6th step exhausts it and pulls the next
    // database page (450 rows loaded), so the window shows messages 31..450.
    for (var i = 0; i < 6; i++) {
      await vm.loadOlderMessages();
    }
    expect(vm.visibleMessages.length, 420);
    expect(vm.visibleMessages.first.content, 'message 31');
    expect(vm.hasOlderInDb, isFalse);
    expect(vm.hasHiddenLoaded, isTrue);

    // One more step reaches the very first message.
    await vm.loadOlderMessages();
    expect(vm.visibleMessages.first.content, 'message 1');
    expect(vm.visibleMessages.last.content, 'message 450');
    expect(vm.hasOlderMessages, isFalse);

    vm.dispose();
  });
}
