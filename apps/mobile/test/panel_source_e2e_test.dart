import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// End-to-end over a real socket: the agent creates a panel bound to a live
/// endpoint, the payload really comes from HTTP, and the binding is honoured.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late NoklyrDatabase db;
  late CockpitRepository cockpit;
  late LocalToolsRegistry registry;
  late HttpServer server;
  late String baseUrl;
  var hits = 0;

  setUp(() async {
    db = NoklyrDatabase.memory();
    final agents = AgentRepository(database: db);
    cockpit = CockpitRepository(database: db);
    registry = LocalToolsRegistry(
      nodesRepository: NodesRepository(database: db),
      storageRepository: StorageRepository(database: db),
      agentRepository: agents,
      cockpitRepository: cockpit,
    );

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    hits = 0;
    server.listen((request) {
      hits++;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'data': {
            'metrics': {'value': '$hits appels', 'delta': '+$hits'},
          },
        }),
      );
      request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  Future<String> run(String name, Map<String, dynamic> args) =>
      registry.executeTool(
        HarnessToolDefinition(
          name: name,
          description: '',
          inputSchema: const {},
          source: HarnessToolSource.localCockpit,
        ),
        args,
      );

  test('create_panel with source_url stores the fetched payload', () async {
    final result = await run('noklyr_create_panel', {
      'title': 'Status API',
      'kind': 'kpi',
      'source_url': '$baseUrl/status',
      'source_path': 'data.metrics',
      'refresh_seconds': 30,
    });

    final decoded = jsonDecode(result) as Map<String, dynamic>;
    expect(decoded['id'], isNotNull);
    expect(hits, 1, reason: 'the source must be fetched once on creation');

    final panel = (await cockpit.listPanels()).single;
    expect(panel.dataSourceJson, contains('/status'));
    expect(jsonDecode(panel.payloadJson), {
      'value': '1 appels',
      'delta': '+1',
    });
  });

  test('refresh_panel pulls a newer payload', () async {
    await run('noklyr_create_panel', {
      'title': 'Status API',
      'kind': 'kpi',
      'source_url': '$baseUrl/status',
      'source_path': 'data.metrics',
    });

    final refreshed = await run('noklyr_refresh_panel', {
      'id_or_title': 'Status API',
    });
    expect(refreshed, isNot(contains('Error')));
    expect(hits, 2);

    final panel = (await cockpit.listPanels()).single;
    expect(jsonDecode(panel.payloadJson)['value'], '2 appels');
  });

  test('set_panel_source binds an existing panel then clears it', () async {
    await run('noklyr_create_panel', {
      'title': 'Statique',
      'kind': 'kpi',
      'payload': {'value': 'inchangé'},
    });

    await run('noklyr_set_panel_source', {
      'id_or_title': 'Statique',
      'source_url': '$baseUrl/status',
      'source_path': 'data.metrics',
    });
    expect(jsonDecode((await cockpit.listPanels()).single.payloadJson), {
      'value': '1 appels',
      'delta': '+1',
    });

    await run('noklyr_set_panel_source', {
      'id_or_title': 'Statique',
    });
    expect((await cockpit.listPanels()).single.dataSourceJson, isNull);

    // A cleared panel keeps its last values and is no longer refreshable.
    final again = await run('noklyr_refresh_panel', {
      'id_or_title': 'Statique',
    });
    expect(again, contains('pas de source'));
  });

  test('an unreachable source is reported, not silently ignored', () async {
    final result = await run('noklyr_create_panel', {
      'title': 'Coupé',
      'kind': 'kpi',
      'source_url': 'http://127.0.0.1:1/status',
    });
    final decoded = jsonDecode(result) as Map<String, dynamic>;
    expect(decoded['payload'], contains('Error'));
  });
}
