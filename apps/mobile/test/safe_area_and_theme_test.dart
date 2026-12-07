import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/add_external_mcp_view.dart';
import 'package:noklyr/ui/features/agent/views/agent_view.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';

/// Le keystore ne répond jamais sous fake async : sans ce double,
/// `await vm.initialize()` reste bloqué sur le canal de plateforme.
class _FakePreferences extends AgentPreferences {
  String? value;

  @override
  Future<String?> defaultEndpointId() async => value;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async => value = endpointId;
}

void main() {
  test('NoklyrTheme.dark and light expose distinct WCAG AA semantic tokens', () {
    final dark = NoklyrTheme.dark();
    final light = NoklyrTheme.light();

    final darkSem = dark.extension<NoklyrSemanticColors>();
    final lightSem = light.extension<NoklyrSemanticColors>();

    expect(darkSem, isNotNull);
    expect(lightSem, isNotNull);
    expect(darkSem!.success, isNot(equals(lightSem!.success)));
    expect(darkSem.warning, isNot(equals(lightSem.warning)));
    expect(darkSem.danger, isNot(equals(lightSem.danger)));
    expect(darkSem.accent, isNot(equals(lightSem.accent)));

    // Light theme foregrounds remain dark enough for white cards.
    expect(lightSem.success.computeLuminance(), lessThan(0.25));
    expect(lightSem.warning.computeLuminance(), lessThan(0.25));
    expect(lightSem.danger.computeLuminance(), lessThan(0.25));
  });

  group('Agent views and sheets respect Android SafeArea and keyboard insets', () {
    late NoklyrDatabase db;
    late AgentRepository repo;
    late AgentViewModel vm;

    setUp(() async {
      db = NoklyrDatabase.memory();
      repo = AgentRepository(database: db);
      final nodesRepo = NodesRepository(database: db);
      final storageRepo = StorageRepository(database: db);
      final registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: repo,
      );
      vm = AgentViewModel(
        repository: repo,
        toolsRegistry: registry,
        preferences: _FakePreferences(),
      );
      await vm.initialize();
    });

    tearDown(() async {
      vm.dispose();
      await db.close();
    });

    Widget wrapWithAndroidInsets(
      Widget child, {
      ThemeMode mode = ThemeMode.dark,
      double viewInsetsBottom = 0,
    }) {
      return MaterialApp(
        theme: NoklyrTheme.light(),
        darkTheme: NoklyrTheme.dark(),
        themeMode: mode,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            padding: const EdgeInsets.only(top: 40, bottom: 48),
            viewPadding: const EdgeInsets.only(top: 40, bottom: 48),
            viewInsets: EdgeInsets.only(bottom: viewInsetsBottom),
          ),
          child: child,
        ),
      );
    }

    testWidgets('AgentView composer & sheets clear bottom Android system bar', (
      tester,
    ) async {
      await vm.addEndpoint(
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
      );

      await tester.pumpWidget(
        wrapWithAndroidInsets(AgentView(viewModel: vm), mode: ThemeMode.light),
      );
      // Bounded pumps: pumpAndSettle waits for quiescence, and an endpoint view
      // keeps a spinner alive, so it would wait its full 10-minute timeout.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }

      // Composer send button sits strictly above the 48px Android nav inset.
      final sendRect = tester.getRect(find.byKey(const Key('composer-send')));
      expect(sendRect.bottom, lessThanOrEqualTo(844 - 48));

      // Open Conversations sheet & check SafeArea clearance.
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();
      final newThreadRect = tester.getRect(find.text('+ Nouveau fil'));
      expect(newThreadRect.bottom, lessThanOrEqualTo(844 - 48));
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Open Context sheet (jauge de l'en-tête) & verify Save button stays
      // above the bottom inset.
      await tester.tap(find.byKey(const Key('composer-context')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final saveRect = tester.getRect(find.text('Enregistrer'));
      expect(saveRect.bottom, lessThanOrEqualTo(844 - 48));
    });

    testWidgets('Agent sub-routes wrap body in SafeArea without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithAndroidInsets(
          AddAgentEndpointView(viewModel: vm),
          viewInsetsBottom: 280,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nouvel assistant'), findsOneWidget);

      await tester.pumpWidget(
        wrapWithAndroidInsets(
          ExternalMcpServersView(viewModel: vm),
          mode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Serveurs MCP externes'), findsOneWidget);

      await tester.pumpWidget(
        wrapWithAndroidInsets(
          AddExternalMcpView(viewModel: vm),
          viewInsetsBottom: 280,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ajouter un serveur MCP'), findsOneWidget);
    });
  });
}