import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_external_mcp_view.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';
import 'package:noklyr/ui/features/agent/views/mcp_oauth_status_card.dart';

McpOAuthCredentials _credentials({
  required DateTime? expiresAt,
  String? refreshToken = 'refresh-token',
}) {
  return McpOAuthCredentials(
    clientId: 'client-1',
    tokenEndpoint: 'https://auth.example.com/oauth/token',
    resource: 'https://mcp.example.com/mcp',
    scopes: const ['mcp'],
    accessToken: 'access-token',
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    connectedAt: DateTime.now(),
  );
}

ExternalMcpServer _server({McpOAuthCredentials? oauth, String? authHeader}) {
  return ExternalMcpServer(
    id: 'srv-1',
    label: 'Serveur MCP',
    url: 'https://mcp.example.com/mcp',
    authHeader: authHeader,
    createdAt: DateTime.now(),
    oauth: oauth,
  );
}

/// Le keystore ne répond pas dans un testWidgets : sans ce double, l'await de
/// `initialize()` dans le corps du test reste bloqué sur le canal de plateforme.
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

/// No WebView is ever mounted here: the login page needs a real platform view
/// and network, so every test stays on the pure widgets around it.
void main() {
  late NoklyrDatabase db;
  late AgentRepository repo;
  late AgentViewModel vm;

  void useScreen(WidgetTester tester, {double height = 800}) {
    tester.view.physicalSize = Size(360 * 3, height * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  setUp(() async {
    db = NoklyrDatabase.memory();
    repo = AgentRepository(database: db);
    vm = AgentViewModel(
      repository: repo,
      preferences: _FakePreferences(),
      toolsRegistry: LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: repo,
      ),
    );
    await vm.initialize();
  });

  tearDown(() async {
    vm.dispose();
    await db.close();
  });

  testWidgets('la carte OAuth rend les quatre états', (tester) async {
    Future<void> pumpCard(ExternalMcpServer server) {
      return tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: Scaffold(
            body: McpOAuthStatusCard(
              server: server,
              onConnect: () {},
              onRefresh: () {},
              onReconnect: () {},
              onDisconnect: () {},
            ),
          ),
        ),
      );
    }

    await pumpCard(_server());
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Connecté'), findsNothing);

    await pumpCard(
      _server(
        oauth: _credentials(
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Connecté'), findsOneWidget);
    expect(find.text('Déconnecter'), findsOneWidget);
    expect(find.text('Se reconnecter'), findsOneWidget);

    await pumpCard(
      _server(
        oauth: _credentials(
          expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
          refreshToken: 'refresh-token',
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('renouvelable automatiquement'), findsOneWidget);
    expect(find.text('Rafraîchir'), findsOneWidget);
    expect(find.text('Auto-refresh'), findsOneWidget);

    await pumpCard(
      _server(
        oauth: _credentials(
          expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
          refreshToken: null,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Connexion expirée'), findsOneWidget);
    expect(find.text('Connecté'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("l'écran d'ajout en mode OAuth n'écrit aucun authHeader", (
    tester,
  ) async {
    useScreen(tester, height: 900);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AddExternalMcpView(viewModel: vm),
                  ),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).at(0),
      'https://mcp.example.com/mcp',
    );
    await tester.enterText(find.byType(TextField).at(1), 'Serveur OAuth');

    // A Bearer token typed first must be dropped when the mode switches.
    await tester.ensureVisible(find.text('Bearer'));
    await tester.tap(find.text('Bearer'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(2), 'jeton-en-clair');
    await tester.ensureVisible(find.text('OAuth'));
    await tester.tap(find.text('OAuth'));
    await tester.pump();

    expect(find.text('Se connecter'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    final rows = await db.select(db.externalMcpServersTable).get();
    expect(rows, hasLength(1));
    expect(rows.single.authHeader, isNull);
    expect(rows.single.oauthAccessToken, isNull);
    expect(rows.single.label, 'Serveur OAuth');
  });

  testWidgets('la liste affiche les quatre états OAuth', (tester) async {
    useScreen(tester, height: 1800);
    await repo.createExternalMcpServer(
      label: 'MCP à connecter',
      url: 'https://mcp-a.example.com/mcp',
      authHeader:
          'Bearer resource_metadata="https://mcp-a.example.com'
          '/.well-known/oauth-protected-resource"',
    );
    final connected = await repo.createExternalMcpServer(
      label: 'MCP connecté',
      url: 'https://mcp-b.example.com/mcp',
    );
    await repo.saveExternalMcpOAuth(
      connected.id,
      _credentials(expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );
    final refreshable = await repo.createExternalMcpServer(
      label: 'MCP auto-refresh',
      url: 'https://mcp-r.example.com/mcp',
    );
    await repo.saveExternalMcpOAuth(
      refreshable.id,
      _credentials(
        expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
        refreshToken: 'refresh-token',
      ),
    );
    final expired = await repo.createExternalMcpServer(
      label: 'MCP expiré',
      url: 'https://mcp-c.example.com/mcp',
    );
    await repo.saveExternalMcpOAuth(
      expired.id,
      _credentials(
        expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
        refreshToken: null,
      ),
    );
    await vm.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: ExternalMcpServersView(viewModel: vm),
      ),
    );
    await tester.pump();

    expect(find.text('OAuth · non connecté'), findsOneWidget);
    expect(find.text('OAuth · connecté'), findsOneWidget);
    expect(find.text('OAuth · auto-refresh'), findsOneWidget);
    expect(find.text('OAuth · expiré'), findsOneWidget);
    expect(find.text('Rafraîchir'), findsOneWidget);
    expect(find.text('Déconnecter'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    "l'édition d'un serveur OAuth sélectionne OAuth et expose la configuration manuelle",
    (tester) async {
      useScreen(tester, height: 1200);
      final existing = _server(
        oauth: _credentials(
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: AddExternalMcpView(viewModel: vm, existing: existing),
        ),
      );
      await tester.pump();

      expect(find.text('Autorisation OAuth active'), findsOneWidget);
      expect(
        find.text('Configuration OAuth manuelle (sans DCR)'),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.text('Configuration OAuth manuelle (sans DCR)'),
      );
      await tester.tap(find.text('Configuration OAuth manuelle (sans DCR)'));
      await tester.pump();

      expect(find.text('Client ID (optionnel)'), findsOneWidget);
      expect(find.text('Client Secret (optionnel)'), findsOneWidget);
      expect(find.text('Scopes (optionnel)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('la carte de sonde 401 expose le bouton OAuth', (tester) async {
    Widget card({String? metadataUrl}) {
      return MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: McpProbeResultCard(
            result: McpProbeResult(
              requiresAuth: true,
              authHint: 'WWW-Authenticate: Bearer resource_metadata="…"',
              oauthMetadataUrl: metadataUrl,
            ),
            onConfigureBearer: () {},
            onConfigureHeaders: () {},
            onConnectOAuth: metadataUrl == null ? null : () {},
          ),
        ),
      );
    }

    await tester.pumpWidget(card());
    expect(find.text('Se connecter avec OAuth'), findsNothing);

    await tester.pumpWidget(
      card(
        metadataUrl:
            'https://mcp.example.com/.well-known/oauth-protected-resource',
      ),
    );
    await tester.pump();
    expect(find.text('Authentification requise'), findsOneWidget);
    expect(find.text('Se connecter avec OAuth'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
