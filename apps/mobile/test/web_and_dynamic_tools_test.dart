import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/web_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('WebToolsService parsers', () {
    test('parses DuckDuckGo HTML results and unwraps uddg redirect URLs', () {
      const sampleHtml = '''
        <div class="result">
          <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fnoklyr.dev%2Fdocs">Noklyr &amp; Docs</a>
          <a class="result__snippet">Local-first mobile cockpit for AI &amp; infra.</a>
        </div>
      ''';
      final hits = WebToolsService.parseDuckDuckGoHtml(sampleHtml);
      expect(hits, hasLength(1));
      expect(hits.first.title, 'Noklyr & Docs');
      expect(hits.first.url, 'https://noklyr.dev/docs');
      expect(hits.first.snippet, contains('Local-first mobile cockpit'));
    });

    test('strips script/style/nav and extracts readable text + title', () {
      const html = '''
        <html>
          <head><title>Noklyr Guide</title><style>body{color:red}</style></head>
          <body>
            <nav>Menu</nav>
            <main><h1>Hello</h1><p>World &amp; Agents</p></main>
            <script>console.log("secret")</script>
          </body>
        </html>
      ''';
      expect(WebToolsService.extractHtmlTitle(html), 'Noklyr Guide');
      final text = WebToolsService.htmlToReadableText(html);
      expect(text, contains('Hello'));
      expect(text, contains('World & Agents'));
      expect(text, isNot(contains('secret')));
      expect(text, isNot(contains('Menu')));
    });

    test('webScrape returns raw JSON even when content-type is text/html', () async {
      final client = MockClient((req) async {
        return http.Response(
          '{"current_condition":[{"temp_C":"12"}]}',
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      });
      final web = WebToolsService(httpClient: client);
      final res = await web.webScrape(url: 'https://wttr.in/?format=j1');
      expect(res['mode'], 'http');
      expect(res['content'], contains('"temp_C":"12"'));
    });
  });

  group('ScriptRunnerService & Dynamic Tools', () {
    late NoklyrDatabase db;
    late NodesRepository nodesRepo;
    late StorageRepository storageRepo;
    late AgentRepository agentRepo;
    late DynamicToolsRepository dynamicRepo;
    late ScriptRunnerService runner;
    late LocalToolsRegistry registry;

    setUp(() {
      db = NoklyrDatabase.memory();
      nodesRepo = NodesRepository(database: db);
      storageRepo = StorageRepository(database: db);
      agentRepo = AgentRepository(database: db);
      dynamicRepo = DynamicToolsRepository(db);
      runner = ScriptRunnerService(nodesRepository: nodesRepo);
      registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        dynamicToolsRepository: dynamicRepo,
        scriptRunnerService: runner,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('executes local sh script in sandbox with NOKLYR_ARGS', () async {
      final res = await runner.run(
        runtime: DynamicToolRuntime.sh,
        script: 'printf "args=%s" "\$NOKLYR_ARGS"',
        args: {'env': 'prod'},
      );
      expect(res['exitCode'], 0);
      expect(res['stdout'], 'args={"env":"prod"}');
    });

    test('AI can create, list, execute, and delete a persistent dynamic tool',
        () async {
      final endpoint = await agentRepo.createEndpoint(
        label: 'DeepSeek',
        kind: AgentBackendKind.openAiCompatible,
        baseUrl: 'https://api.deepseek.com',
        model: 'deepseek-chat',
      );

      final initialCatalog = await registry.buildToolCatalog(endpoint);
      final createTool = initialCatalog
          .firstWhere((t) => t.name == 'noklyr_create_tool');

      // Policy check: web_search is auto, invoke_script & noklyr_create_tool are confirm
      final webSearch =
          initialCatalog.firstWhere((t) => t.name == 'web_search');
      expect(
        await registry.evaluatePolicy(
          mode: endpoint.executionMode,
          tool: webSearch,
          arguments: const {'query': 'flutter'},
        ),
        EffectiveToolDecision.allow,
      );
      expect(
        await registry.evaluatePolicy(
          mode: endpoint.executionMode,
          tool: createTool,
          arguments: const {},
        ),
        EffectiveToolDecision.confirm,
      );

      // Create dynamic sh tool
      final createOut = await registry.executeTool(createTool, {
        'name': 'hello_world_tool',
        'description': 'Echoes greeting from local sh',
        'runtime': 'sh',
        'script': 'echo "hello-from-noklyr"',
        'policy': 'auto',
      });
      expect(jsonDecode(createOut)['status'], 'created');

      // Re-build catalog -> new dynamic tool is exposed
      final updatedCatalog = await registry.buildToolCatalog(endpoint);
      final customTool =
          updatedCatalog.firstWhere((t) => t.name == 'hello_world_tool');
      expect(customTool.source, HarnessToolSource.dynamicScript);

      // Execute dynamic tool
      final runOut = await registry.executeTool(customTool, const {});
      final decodedRun = jsonDecode(runOut) as Map<String, dynamic>;
      expect(decodedRun['exitCode'], 0);
      expect(decodedRun['stdout'].toString().trim(), 'hello-from-noklyr');

      // Delete dynamic tool
      final deleteTool = updatedCatalog
          .firstWhere((t) => t.name == 'noklyr_delete_tool');
      await registry.executeTool(
        deleteTool,
        {'name_or_id': 'hello_world_tool'},
      );
      expect(await dynamicRepo.listTools(), isEmpty);
    });

    test('persists and deletes Mini-Map pins in Vault', () async {
      final pin = await dynamicRepo.addPin(
        label: 'Paris HQ',
        lat: 48.8566,
        lng: 2.3522,
      );
      final list = await dynamicRepo.listPins();
      expect(list, hasLength(1));
      expect(list.first.label, 'Paris HQ');

      await dynamicRepo.deletePin(pin.id);
      expect(await dynamicRepo.listPins(), isEmpty);
    });
  });
}
