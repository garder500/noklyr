import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/panel_source_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';

/// Cockpit panels must be able to follow a live JSON source instead of freezing
/// the payload they were created with.
void main() {
  group('PanelDataSource', () {
    test('parses a stored binding and floors the interval at 15 s', () {
      final source = PanelDataSource.parse(
        jsonEncode({'url': ' https://api.test/m ', 'refreshSeconds': 3}),
      )!;
      expect(source.url, 'https://api.test/m');
      expect(source.refreshSeconds, 15);
      expect(source.path, isNull);
    });

    test('rejects garbage instead of throwing', () {
      expect(PanelDataSource.parse(null), isNull);
      expect(PanelDataSource.parse(''), isNull);
      expect(PanelDataSource.parse('not json'), isNull);
      expect(PanelDataSource.parse('{"path":"a"}'), isNull);
      expect(PanelDataSource.parse('{"url":"  "}'), isNull);
    });

    test('encode keeps the path and the requested interval', () {
      final json = PanelDataSource.encode(
        url: 'https://api.test/m',
        path: 'data.items',
        refreshSeconds: 120,
      );
      final parsed = PanelDataSource.parse(json)!;
      expect(parsed.url, 'https://api.test/m');
      expect(parsed.path, 'data.items');
      expect(parsed.refreshSeconds, 120);
    });
  });

  group('encodePayload', () {
    test('selects a nested path', () {
      final payload = PanelSourceService.encodePayload(
        {
          'data': {
            'metrics': {'value': '42'},
          },
        },
        path: 'data.metrics',
      );
      expect(jsonDecode(payload), {'value': '42'});
    });

    test('indexes lists', () {
      final payload = PanelSourceService.encodePayload(
        {
          'items': [
            {'value': 1},
            {'value': 2},
          ],
        },
        path: 'items.1',
      );
      expect(jsonDecode(payload), {'value': 2});
    });

    test('wraps a bare list as chart points', () {
      final payload = PanelSourceService.encodePayload([
        {'label': 'Mon', 'value': 3},
      ]);
      expect(jsonDecode(payload), {
        'points': [
          {'label': 'Mon', 'value': 3},
        ],
      });
    });

    test('refuses a missing path and a scalar body', () {
      expect(
        () => PanelSourceService.encodePayload({'a': 1}, path: 'b'),
        throwsA(isA<PanelSourceException>()),
      );
      expect(
        () => PanelSourceService.encodePayload(42),
        throwsA(isA<PanelSourceException>()),
      );
    });
  });

  group('PanelSourceService.fetchPayload', () {
    test('returns the body as a payload', () async {
      final service = PanelSourceService(
        client: MockClient((request) async {
          expect(request.headers['Accept'], 'application/json');
          return http.Response('{"value":"9"}', 200);
        }),
      );
      final payload = await service.fetchPayload(
        const PanelDataSource(url: 'https://api.test/kpi'),
      );
      expect(jsonDecode(payload), {'value': '9'});
    });

    test('surfaces HTTP and JSON failures as French messages', () async {
      final failing = PanelSourceService(
        client: MockClient((_) async => http.Response('nope', 503)),
      );
      await expectLater(
        failing.fetchPayload(const PanelDataSource(url: 'https://api.test/x')),
        throwsA(
          isA<PanelSourceException>().having(
            (e) => e.message,
            'message',
            contains('HTTP 503'),
          ),
        ),
      );

      final notJson = PanelSourceService(
        client: MockClient((_) async => http.Response('<html>', 200)),
      );
      await expectLater(
        notJson.fetchPayload(const PanelDataSource(url: 'https://api.test/x')),
        throwsA(
          isA<PanelSourceException>().having(
            (e) => e.message,
            'message',
            contains('non JSON'),
          ),
        ),
      );
    });
  });

  group('CockpitViewModel refresh', () {
    late NoklyrDatabase db;
    late CockpitRepository repo;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = CockpitRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    CockpitViewModel buildVM(http.Client client) => CockpitViewModel(
          repository: repo,
          onDeviceAi: OnDeviceAiService(agentRepository: AgentRepository(database: db)),
          panelSources: PanelSourceService(client: client),
        );

    test('writes the fetched payload and records the instant', () async {
      final panel = await repo.savePanel(
        title: 'MRR',
        kind: DashboardPanelKind.kpi,
        payloadJson: '{"value":"old"}',
        dataSourceJson: PanelDataSource.encode(url: 'https://api.test/mrr'),
      );
      final vm = buildVM(
        MockClient((_) async => http.Response('{"value":"\$4,820"}', 200)),
      );
      await vm.reload();

      await vm.refreshPanel(panel.id);

      final stored = (await repo.listPanels()).single;
      expect(jsonDecode(stored.payloadJson), {'value': r'$4,820'});
      expect(vm.lastRefreshFor(panel.id), isNotNull);
      expect(vm.panelErrorFor(panel.id), isNull);
      expect(vm.isPanelRefreshing(panel.id), isFalse);
      vm.dispose();
    });

    test('keeps the previous payload and reports the error', () async {
      final panel = await repo.savePanel(
        title: 'MRR',
        kind: DashboardPanelKind.kpi,
        payloadJson: '{"value":"old"}',
        dataSourceJson: PanelDataSource.encode(url: 'https://api.test/mrr'),
      );
      final vm = buildVM(MockClient((_) async => http.Response('boom', 500)));
      await vm.reload();

      await vm.refreshPanel(panel.id);

      final stored = (await repo.listPanels()).single;
      expect(jsonDecode(stored.payloadJson), {'value': 'old'});
      expect(vm.panelErrorFor(panel.id), contains('HTTP 500'));
      vm.dispose();
    });

    test('a static panel is never fetched', () async {
      final panel = await repo.savePanel(
        title: 'Statique',
        kind: DashboardPanelKind.kpi,
        payloadJson: '{"value":"1"}',
      );
      var calls = 0;
      final vm = buildVM(
        MockClient((_) async {
          calls++;
          return http.Response('{"value":"2"}', 200);
        }),
      );
      await vm.reload();
      await vm.refreshPanel(panel.id);

      expect(calls, 0);
      expect(vm.isPanelRefreshing(panel.id), isFalse);
      vm.dispose();
    });
  });
}
