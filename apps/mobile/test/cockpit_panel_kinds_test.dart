import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/cockpit/views/panel_widgets.dart';

/// Panels must render real-world payloads, not only the shape the agent was told
/// to produce. Each case here is a payload that used to render nothing.
void main() {
  DashboardPanel panelOf(DashboardPanelKind kind, Object payload) {
    final now = DateTime(2026, 1, 1);
    return DashboardPanel(
      id: 'p1',
      title: 'Test',
      kind: kind,
      payloadJson: jsonEncode(payload),
      updatedAt: now,
      createdAt: now,
    );
  }

  Future<void> pump(
    WidgetTester tester,
    DashboardPanel panel, {
    ArtifactsRepository? artifactsRepository,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DashboardPanelCard(
              panel: panel,
              artifactsRepository: artifactsRepository,
              onDelete: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('fromName aliases', () {
    test('accepts the spellings an agent actually emits', () {
      expect(DashboardPanelKind.fromName('status_list'),
          DashboardPanelKind.statusList);
      expect(DashboardPanelKind.fromName('statuslist'),
          DashboardPanelKind.statusList);
      expect(DashboardPanelKind.fromName('services'),
          DashboardPanelKind.statusList);
      expect(DashboardPanelKind.fromName('kv'), DashboardPanelKind.keyValue);
      expect(DashboardPanelKind.fromName('key_value'),
          DashboardPanelKind.keyValue);
      expect(DashboardPanelKind.fromName('md'), DashboardPanelKind.markdown);
      expect(DashboardPanelKind.fromName('line'), DashboardPanelKind.lineChart);
      expect(DashboardPanelKind.fromName('artifact'), DashboardPanelKind.artifact);
      expect(DashboardPanelKind.fromName('svg'), DashboardPanelKind.artifact);
      expect(DashboardPanelKind.fromName('html'), DashboardPanelKind.artifact);
      expect(DashboardPanelKind.fromName('inconnu'), DashboardPanelKind.kpi);
    });
  });

  testWidgets('statusList renders each service with its latency', (tester) async {
    await pump(
      tester,
      panelOf(DashboardPanelKind.statusList, {
        'services': [
          {'name': 'API', 'status': 'ok', 'latency': '120 ms'},
          {'name': 'DB', 'status': 'down'},
        ],
      }),
    );

    expect(find.text('API'), findsOneWidget);
    expect(find.text('120 ms'), findsOneWidget);
    expect(find.text('DB'), findsOneWidget);
  });

  testWidgets('keyValue renders both the entries list and a flat object',
      (tester) async {
    await pump(
      tester,
      panelOf(DashboardPanelKind.keyValue, {
        'entries': [
          {'key': 'Version', 'value': '2.3.0'},
        ],
      }),
    );
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('2.3.0'), findsOneWidget);

    await pump(
      tester,
      panelOf(DashboardPanelKind.keyValue, {'Env': 'prod'}),
    );
    expect(find.text('Env'), findsOneWidget);
    expect(find.text('prod'), findsOneWidget);
  });

  testWidgets('markdown renders the text', (tester) async {
    await pump(
      tester,
      panelOf(DashboardPanelKind.markdown, {'markdown': 'Statut global OK'}),
    );
    expect(find.textContaining('Statut global OK'), findsOneWidget);
  });

  testWidgets('a KPI falls back to the first scalar of the payload',
      (tester) async {
    // This is the bug seen on device: the source replied, the card showed "—".
    await pump(
      tester,
      panelOf(DashboardPanelKind.kpi, {
        'data': {
          'metrics': {'visitors': 1234},
        },
      }),
    );
    expect(find.textContaining('1234'), findsOneWidget);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('a table accepts a list of objects without explicit columns',
      (tester) async {
    await pump(
      tester,
      panelOf(DashboardPanelKind.table, {
        'rows': [
          {'Service': 'API', 'État': 'ok'},
        ],
      }),
    );
    expect(find.text('SERVICE'), findsOneWidget);
    expect(find.text('API'), findsOneWidget);
  });

  testWidgets('artifact panel renders metadata fallback and loads Vault global artifact',
      (tester) async {
    await pump(
      tester,
      panelOf(DashboardPanelKind.artifact, {
        'artifact_name': 'rapport.md',
        'note': 'Synthèse hebdomadaire',
      }),
    );
    expect(find.text('ARTIFACT'), findsOneWidget);
    expect(find.text('rapport.md'), findsOneWidget);
    expect(find.text('Synthèse hebdomadaire'), findsOneWidget);

    final db = NoklyrDatabase.memory();
    addTearDown(db.close);
    final artifactsRepo = ArtifactsRepository(db);
    await tester.runAsync(() async {
      await artifactsRepo.upsertArtifact(
        name: 'rapport.md',
        title: 'Rapport Hebdo',
        content: '# État OK\nTout tourne.',
      );
    });

    await pump(
      tester,
      panelOf(DashboardPanelKind.artifact, {'artifact_name': 'rapport.md'}),
      artifactsRepository: artifactsRepo,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.text('Rapport Hebdo'), findsOneWidget);
    expect(find.text('Ouvrir'), findsOneWidget);
    expect(find.textContaining('Tout tourne.'), findsOneWidget);
  });
}
