import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_peer.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/infra/views/companion_panel.dart';

/// L'écran d'appairage : erreurs lisibles, PC listés, oubli effectif.
///
/// Le trajet réseau réel (probe `/health`, `/v1/projects`) est couvert par
/// `companion_store_test.dart` : ici le mount est absent (`vfs: null`), donc
/// aucun appel HTTP n'a besoin de se résoudre sous le temps factice.
void main() {
  setUpAll(() => HttpOverrides.global = null);

  late NoklyrDatabase db;
  late CompanionStore store;

  setUp(() {
    db = NoklyrDatabase.memory();
    store = CompanionStore(agentRepository: AgentRepository(database: db));
  });

  tearDown(() async => db.close());

  Future<void> pumpPanel(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: CompanionPanel(store: store),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sans PC : invite à appairer avec le lien du PC', (tester) async {
    await pumpPanel(tester);

    expect(find.text('Appairer un PC'), findsOneWidget);
    expect(find.byKey(const Key('companion-link-field')), findsOneWidget);
    expect(find.textContaining('noklyr-companion pair'), findsOneWidget);
    expect(find.byKey(const Key('companion-pair')), findsOneWidget);
  });

  testWidgets('un lien de nœud MCP affiche une erreur en français', (
    tester,
  ) async {
    await pumpPanel(tester);
    await tester.enterText(
      find.byKey(const Key('companion-link-field')),
      'noklyr://pair?v=1&ep=https://relay&pk=abc&tok=def',
    );
    await tester.tap(find.byKey(const Key('companion-pair')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('companion-pair-error')), findsOneWidget);
    expect(find.textContaining('nœud MCP'), findsOneWidget);
    expect(await store.peers(), isEmpty);
  });

  testWidgets('un PC appairé est listé avec son adresse', (tester) async {
    await store.add(
      const CompanionPeer(
        host: '192.168.1.50',
        port: 8765,
        token: 'jeton',
        hostname: 'amd-desktop',
        os: 'linux',
        version: '0.1.0',
      ),
    );
    await pumpPanel(tester);

    expect(find.byKey(const Key('companion-peer-192.168.1.50:8765')), findsOneWidget);
    expect(find.text('amd-desktop'), findsOneWidget);
    expect(find.textContaining('192.168.1.50:8765'), findsOneWidget);
    expect(find.textContaining('linux'), findsOneWidget);
  });

  testWidgets('« Oublier » retire le PC après confirmation', (tester) async {
    await store.add(
      const CompanionPeer(
        host: '192.168.1.50',
        port: 8765,
        token: 'jeton',
        hostname: 'amd-desktop',
      ),
    );
    await pumpPanel(tester);

    await tester.tap(
      find.byKey(const Key('companion-forget-192.168.1.50:8765')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Oublier amd-desktop ?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('companion-forget-confirm')));
    await tester.pumpAndSettle();

    expect(await store.peers(), isEmpty);
    expect(find.text('Appairer un PC'), findsOneWidget);
  });
}
