import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/main.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';

void main() {
  testWidgets(
    'Noklyr 4 onglets (Agent, Workspace, Infra, Réglages) : ajout d’un nœud, S3, thème',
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
      final cockpitRepo = CockpitRepository(database: db);
      final apiConnectorsRepo = ApiConnectorsRepository(database: db);
      final notifications = NotificationService(enabled: false);
      final onDeviceAi = OnDeviceAiService(agentRepository: agentRepo);
      final cockpitVm = CockpitViewModel(
        repository: cockpitRepo,
        onDeviceAi: onDeviceAi,
      );
      await cockpitVm.initialize();
      addTearDown(cockpitVm.dispose);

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
        cockpitRepository: cockpitRepo,
        apiConnectorsRepository: apiConnectorsRepo,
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
          localeController: LocaleController(initialLocale: const Locale('fr')),
          cockpitViewModel: cockpitVm,
          nodesRepository: repo,
          nodesViewModel: nodesVm,
          storageViewModel: storageVm,
          agentViewModel: agentVm,
          vaultViewModel: vaultVm,
          automationsViewModel: automationsVm,
          apiConnectorsRepository: apiConnectorsRepo,
          sessionManager: sessionManager,
          skipSplash: true,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Agent est l'onglet d'accueil (plus de Cockpit en 1er : la refonte
      // 4 onglets place l'agent devant, le Cockpit vit dans Workspace).
      expect(find.text('Aucun assistant configuré'), findsOneWidget);

      // 2. Infra › SSH : ajout d'un nœud via l'import rapide + snippet.
      await tester.tap(find.text('Infra'));
      await tester.pumpAndSettle();
      expect(find.text('Aucun nœud SSH'), findsOneWidget);

      await tester.tap(find.text('+ Nœud'));
      await tester.pumpAndSettle();
      // L'import rapide est passé en action d'AppBar (icône QR).
      await tester.tap(find.byTooltip('Importer une commande ou un QR'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        ),
        'ssh deploy@100.64.0.12 -p 2222',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appliquer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Générer Ed25519'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text('deploy@100.64.0.12:2222'), findsOneWidget);

      await tester.tap(find.text('deploy@100.64.0.12:2222'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ Snippet'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nom'),
        'Logs Caddy',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Commande'),
        'journalctl -u caddy -n 20',
      );
      await tester.ensureVisible(find.text('Ajouter le snippet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajouter le snippet'));
      await tester.pumpAndSettle();
      expect(find.text('Logs Caddy'), findsOneWidget);

      await tester.tap(find.byTooltip('Retour'));
      await tester.pumpAndSettle();

      // 3. Infra › S3, puis Réglages (thème) et Workspace.
      await tester.tap(find.text('S3'));
      await tester.pumpAndSettle();
      expect(find.text('Aucun compte S3 configuré'), findsOneWidget);

      await tester.tap(find.text('Réglages'));
      await tester.pumpAndSettle();
      expect(find.text('Assistants'), findsOneWidget);
      // L'index des réglages dépasse l'écran (Projets, MCP, Projets…) : on le
      // déroule au lieu de supposer l'entrée déjà construite.
      await tester.scrollUntilVisible(
        find.text('Thème / Apparence'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thème / Apparence'));
      await tester.pumpAndSettle();
      expect(themeController.isDark, isTrue);
      await tester.ensureVisible(find.text('Clair'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clair'));
      await tester.pumpAndSettle();
      expect(themeController.isDark, isFalse);
      await tester.tap(find.byTooltip('Retour'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Workspace'));
      await tester.pumpAndSettle();
      expect(find.text('Fichiers'), findsOneWidget);
      expect(find.text('SOUL'), findsOneWidget);
    },
  );
}