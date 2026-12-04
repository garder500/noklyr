import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/main.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';

void main() {
  testWidgets(
    'Noklyr 4-tab navigation, Quick Import node creation, Fiche Noeud snippets & Dark/Light toggle work',
    (WidgetTester tester) async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);

      final repo = NodesRepository(database: db);
      final nodesVm = NodesViewModel(repository: repo);
      await nodesVm.initialize();

      final storageRepo = StorageRepository(database: db);
      final storageVm = StorageViewModel(repository: storageRepo);
      await storageVm.initialize();

      final agentRepo = AgentRepository(database: db);
      final automationsRepo = AutomationsRepository(database: db);
      final notifications = NotificationService(enabled: false);
      final loopService = BackgroundLoopService(
        automationsRepository: automationsRepo,
        nodesRepository: repo,
        agentRepository: agentRepo,
        notificationService: notifications,
      );
      final automationsVm = AutomationsViewModel(
        repository: automationsRepo,
        notificationService: notifications,
        loopService: loopService,
      );
      await automationsVm.initialize();

      final toolsRegistry = LocalToolsRegistry(
        nodesRepository: repo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        automationsRepository: automationsRepo,
        notificationService: notifications,
      );
      final agentVm = AgentViewModel(
        repository: agentRepo,
        toolsRegistry: toolsRegistry,
      );
      await agentVm.initialize();
      addTearDown(agentVm.dispose);

      final mcpRepo = McpPeersRepository(database: db);
      final vaultVm = VaultViewModel(repository: mcpRepo);
      await vaultVm.initialize();

      final sessionManager = SshSessionManager();
      addTearDown(sessionManager.dispose);

      final themeController = ThemeController(initialMode: ThemeMode.dark);

      await tester.pumpWidget(
        NoklyrApp(
          themeController: themeController,
          nodesRepository: repo,
          nodesViewModel: nodesVm,
          storageViewModel: storageVm,
          agentViewModel: agentVm,
          vaultViewModel: vaultVm,
          automationsViewModel: automationsVm,
          sessionManager: sessionManager,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Initial empty state on Nodes tab
      expect(find.text('No SSH nodes yet'), findsOneWidget);

      // 2. Add a node via Quick Import
      await tester.tap(find.text('+ Node'));
      await tester.pumpAndSettle();
      expect(find.text('New SSH Node'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Paste: ssh deploy@100.64.0.12 -p 2222',
        ),
        'ssh deploy@100.64.0.12 -p 2222',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Node card should now appear in Nodes list
      expect(find.text('deploy@100.64.0.12:2222'), findsOneWidget);

      // 3. Tap node card -> opens Node Cockpit (Fiche Noeud)
      await tester.tap(find.text('deploy@100.64.0.12:2222'));
      await tester.pumpAndSettle();
      expect(find.text('Open Terminal'), findsOneWidget);
      expect(find.text('+ Snippet'), findsOneWidget);

      // 4. Add a custom snippet inline
      await tester.tap(find.text('+ Snippet'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Logs Caddy',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Command'),
        'journalctl -u caddy -n 20',
      );
      await tester.ensureVisible(find.text('Add Snippet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Snippet'));
      await tester.pumpAndSettle();
      expect(find.text('Logs Caddy'), findsOneWidget);

      // Go back to main shell
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 5. Switch tabs & toggle Dark Mode in Vault
      await tester.tap(find.text('Storage'));
      await tester.pumpAndSettle();
      expect(find.text('No storage buckets configured'), findsOneWidget);

      await tester.tap(find.text('Agent'));
      await tester.pumpAndSettle();
      expect(find.text('No assistant configured'), findsOneWidget);

      await tester.tap(find.text('Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Local-First Vault'), findsOneWidget);
      expect(themeController.isDark, isTrue);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(themeController.isDark, isFalse);
      expect(find.text('#FAFAFA'), findsOneWidget);
    },
  );
}
