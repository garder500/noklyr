import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';

/// The server card painted a black/yellow "OVERFLOWED BY 38 PIXELS" stripe on a
/// 360 dp phone: the action line was a Row with a Spacer that could not shrink.
/// Flutter surfaces an overflow as a test failure, so this test is the proof.
void main() {
  late NoklyrDatabase db;
  late AgentViewModel vm;

  setUp(() async {
    db = NoklyrDatabase.memory();
    final repo = AgentRepository(database: db);
    vm = AgentViewModel(
      repository: repo,
      toolsRegistry: LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: repo,
      ),
    );
    await vm.initialize();
    await repo.createExternalMcpServer(
      label: 'bot-creator-user',
      url: 'https://dev.bot-creator.fr/mcp/user',
    );
    await repo.createExternalMcpServer(
      label: 'Bot-Creator',
      url: 'https://api.bot-creator.fr/mcp',
      authHeader: 'Bearer abc',
    );
    await vm.initialize();
  });

  tearDown(() async {
    vm.dispose();
    await db.close();
  });

  testWidgets('server cards fit a 360 dp screen without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(body: ExternalMcpServersView(viewModel: vm)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('bot-creator-user'), findsOneWidget);
    expect(find.text('Bot-Creator'), findsOneWidget);
    expect(find.text('Decouvrir les outils'), findsNWidgets(2));
    // No "OVERFLOWED BY … PIXELS" exception was thrown during layout.
    expect(tester.takeException(), isNull);
  });
}
