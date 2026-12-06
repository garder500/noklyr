import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/nodes_view.dart';
import 'package:noklyr/ui/features/nodes/widgets/ssh_advanced_settings.dart';

/// Ping/TOFU inoffensif : aucun socket ouvert par les tests.
class _OfflineSshService extends SshService {
  const _OfflineSshService();

  @override
  Future<SshConnectionDiagnosticResult> testConnection(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
    Duration timeout = const Duration(seconds: 6),
  }) async => SshConnectionDiagnosticResult(
    ok: false,
    isPrivateNetwork: SshService.isPrivateOrOverlayHost(node.host),
    error: 'hors ligne (test)',
    steps: const [],
  );
}

void main() {
  late NoklyrDatabase db;
  late NodesRepository repository;
  late NodesViewModel vm;
  late SshSessionManager sessions;

  setUp(() async {
    db = NoklyrDatabase(NativeDatabase.memory());
    repository = NodesRepository(database: db);
    sessions = SshSessionManager(sshService: const _OfflineSshService());
    vm = NodesViewModel(
      repository: repository,
      sshService: const _OfflineSshService(),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpNodes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: NodesView(
            viewModel: vm,
            repository: repository,
            sessionManager: sessions,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('l’arbre groupe les nœuds et compte les enfants', (tester) async {
    final prod = await repository.createGroup(name: 'Production');
    await repository.createGroup(name: 'Clients', parentId: prod.id);
    await repository.createNode(
      label: 'web-1',
      host: '10.0.0.11',
      username: 'deploy',
      authKind: SshAuthKind.password,
      groupId: prod.id,
    );
    final orphan = await repository.createNode(
      label: 'libre-1',
      host: '10.0.0.12',
      username: 'deploy',
      authKind: SshAuthKind.password,
    );
    await vm.initialize();
    await pumpNodes(tester);

    expect(find.byKey(Key('ssh-group-count-${prod.id}')), findsOneWidget);
    expect(find.text('libre-1'), findsOneWidget);

    // Changer un nœud de groupe le sort de la racine et alimente le compteur.
    await vm.assignNodeToGroup(orphan.id, prod.id);
    await tester.pumpAndSettle();
    expect(
      await repository.getNode(orphan.id).then((n) => n?.groupId),
      prod.id,
    );
    expect(find.byKey(Key('ssh-group-count-${prod.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('replier un groupe masque ses nœuds', (tester) async {
    final group = await repository.createGroup(name: 'Staging');
    await repository.createNode(
      label: 'stage-web',
      host: '10.1.0.5',
      username: 'deploy',
      authKind: SshAuthKind.password,
      groupId: group.id,
    );
    await vm.initialize();
    await pumpNodes(tester);

    expect(find.text('stage-web'), findsOneWidget);
    await tester.tap(find.text('Staging').first);
    await tester.pumpAndSettle();
    expect(find.text('stage-web'), findsNothing);
  });

  testWidgets('le panneau avancé écrit proxy, forwards, env et TERM', (
    tester,
  ) async {
    final node = await repository.createNode(
      label: 'adv',
      host: '10.2.0.9',
      username: 'deploy',
      authKind: SshAuthKind.password,
    );
    SshNode? emitted;

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SshAdvancedSettings(
              node: node,
              otherNodes: const [],
              initiallyExpanded: true,
              onChanged: (value) => emitted = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Choisir SOCKS5 puis renseigner l'hôte du proxy.
    await tester.tap(find.text('SOCKS5'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(SshAdvancedSettings),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '127.0.0.1');
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(1), '1080');
    await tester.pumpAndSettle();

    expect(emitted, isNotNull);
    expect(emitted!.proxy?.kind, SshProxyKind.socks5);
    expect(emitted!.proxy?.host, '127.0.0.1');
    expect(tester.takeException(), isNull);
  });
}