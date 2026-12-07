import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/ai_gateway_urls.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('buildCloudflareUrl', () {
    test('compat route uses the unified chat/completions path', () {
      expect(
        buildCloudflareUrl(
          accountId: 'acc123',
          gatewayId: 'gw-main',
          route: CloudflareRoute.compat,
        ),
        'https://gateway.ai.cloudflare.com/v1/acc123/gw-main/compat/chat/completions',
      );
    });

    test('anthropic route targets v1/messages, not chat/completions', () {
      expect(
        CloudflareRoute.anthropic.path('acc', 'gw'),
        'https://gateway.ai.cloudflare.com/v1/acc/gw/anthropic/v1/messages',
      );
      expect(
        CloudflareRoute.anthropic.path('acc', 'gw'),
        isNot(contains('/chat/completions')),
      );
      expect(
        CloudflareRoute.anthropic.wireKind,
        CloudflareWireKind.anthropicMessages,
      );
    });

    test('provider routes get their own slug and OpenAi wire kind', () {
      expect(
        CloudflareRoute.openai.path('a', 'g'),
        endsWith('/a/g/openai/chat/completions'),
      );
      expect(
        CloudflareRoute.workersAi.path('a', 'g'),
        endsWith('/a/g/workers-ai/chat/completions'),
      );
      expect(CloudflareRoute.openai.wireKind, CloudflareWireKind.openAiChat);
      expect(CloudflareRoute.workersAi.wireKind, CloudflareWireKind.openAiChat);
    });

    test('trims both ids before building', () {
      expect(
        buildCloudflareUrl(
          accountId: '  acc  ',
          gatewayId: ' gw \n',
          route: CloudflareRoute.compat,
        ),
        contains('/v1/acc/gw/compat/'),
      );
    });

    test('rejects empty, spaced, slashed and query ids', () {
      for (final bad in ['', '   ', 'acc 1', 'acc/1', 'acc?x=1']) {
        expect(
          () => buildCloudflareUrl(
            accountId: bad,
            gatewayId: 'gw',
            route: CloudflareRoute.compat,
          ),
          throwsArgumentError,
          reason: 'accountId "$bad" must be rejected',
        );
        expect(
          () => buildCloudflareUrl(
            accountId: 'acc',
            gatewayId: bad,
            route: CloudflareRoute.compat,
          ),
          throwsArgumentError,
          reason: 'gatewayId "$bad" must be rejected',
        );
      }
    });
  });

  group('cloudflareModelId', () {
    test('already namespaced model is untouched on compat', () {
      expect(
        cloudflareModelId(CloudflareRoute.compat, 'anthropic/claude-sonnet-4-5'),
        'anthropic/claude-sonnet-4-5',
      );
      // Workers AI ids always contain a slash.
      expect(
        cloudflareModelId(CloudflareRoute.compat, '@cf/meta/llama-3.1-8b'),
        '@cf/meta/llama-3.1-8b',
      );
    });

    test('native routes keep the bare model (provider lives in the URL)', () {
      expect(cloudflareModelId(CloudflareRoute.openai, 'gpt-4o'), 'gpt-4o');
      expect(
        cloudflareModelId(CloudflareRoute.anthropic, 'claude-sonnet-4-5'),
        'claude-sonnet-4-5',
      );
      expect(
        cloudflareModelId(CloudflareRoute.workersAi, '@cf/meta/llama-3.1-8b'),
        '@cf/meta/llama-3.1-8b',
      );
    });

    test('compat refuses a bare model instead of guessing the provider', () {
      // Prefixing here would silently route to the wrong upstream: the unified
      // endpoint has no provider segment of its own.
      expect(
        () => cloudflareModelId(CloudflareRoute.compat, 'gpt-4o'),
        throwsArgumentError,
      );
    });

    test('empty model throws', () {
      expect(() => cloudflareModelId(CloudflareRoute.openai, '  '),
          throwsArgumentError);
    });
  });

  group('OpenRouter provider routing', () {
    AgentEndpoint endpoint({List<String> order = const []}) => AgentEndpoint(
          id: 'e1',
          label: 'OpenRouter',
          baseUrl: 'https://openrouter.ai/api/v1',
          kind: AgentBackendKind.openAiCompatible,
          model: 'deepseek/deepseek-chat',
          providerOrder: order,
          createdAt: DateTime.utc(2026),
        );

    test('injects provider.order with fallbacks disabled', () {
      final body = AgentClientService.buildOpenAiRequestBody(
        endpoint: endpoint(order: const ['together', 'fireworks']),
        history: const [],
      );
      expect(body['provider'], {
        'order': ['together', 'fireworks'],
        'allow_fallbacks': false,
      });
    });

    test('omits the provider field when no order is configured', () {
      final body = AgentClientService.buildOpenAiRequestBody(
        endpoint: endpoint(),
        history: const [],
      );
      expect(body.containsKey('provider'), isFalse);
    });

    test('drops blank provider ids instead of sending them', () {
      final body = AgentClientService.buildOpenAiRequestBody(
        endpoint: endpoint(order: const ['  ', 'groq']),
        history: const [],
      );
      expect(body['provider'], {'order': ['groq'], 'allow_fallbacks': false});
    });
  });

  group('AgentRepository gateway persistence', () {
    late NoklyrDatabase db;
    late AgentRepository repo;

    setUp(() {
      db = NoklyrDatabase(NativeDatabase.memory());
      repo = AgentRepository(database: db);
    });

    tearDown(() => db.close());

    test('extraHeaders and providerOrder survive create + update', () async {
      final created = await repo.createEndpoint(
        label: 'CF',
        baseUrl: 'https://gateway.ai.cloudflare.com/v1/a/g/compat/chat/completions',
        kind: AgentBackendKind.openAiCompatible,
        extraHeaders: {
          'cf-aig-authorization': 'Bearer cf-token',
          'HTTP-Referer': 'https://noklyr.app',
        },
        providerOrder: const ['together', 'fireworks'],
      );

      final loaded = (await repo.listEndpoints()).single;
      expect(loaded.id, created.id);
      expect(loaded.extraHeaders, {
        'cf-aig-authorization': 'Bearer cf-token',
        'HTTP-Referer': 'https://noklyr.app',
      });
      expect(loaded.providerOrder, ['together', 'fireworks']);

      await repo.updateEndpoint(
        loaded.copyWith(
          extraHeaders: {'X-Title': 'Noklyr'},
          providerOrder: const ['groq'],
        ),
      );
      final reloaded = (await repo.listEndpoints()).single;
      expect(reloaded.extraHeaders, {'X-Title': 'Noklyr'});
      expect(reloaded.providerOrder, ['groq']);

      // copyWith without the new fields preserves them.
      final untouched = reloaded.copyWith(label: 'renamed');
      expect(untouched.extraHeaders, {'X-Title': 'Noklyr'});
      expect(untouched.providerOrder, ['groq']);
    });

    test('blank header pairs are not persisted', () async {
      await repo.createEndpoint(
        label: 'blank',
        baseUrl: 'https://x',
        kind: AgentBackendKind.openAiCompatible,
        extraHeaders: {'  ': 'v', 'X-Empty': '   '},
      );
      expect((await repo.listEndpoints()).single.extraHeaders, isEmpty);
    });
  });

  group('v18 legacy rows', () {
    test('missing columns load with empty defaults and accept new writes',
        () async {
      final dir = Directory.systemTemp.createTempSync('noklyr_gw');
      final file = File('${dir.path}/db.sqlite');
      var db = NoklyrDatabase(NativeDatabase(file));
      var repo = AgentRepository(database: db);
      final ep = await repo.createEndpoint(
        label: 'Legacy',
        baseUrl: 'https://x',
        kind: AgentBackendKind.openAiCompatible,
      );
      // Simulate a v18 database: the gateway columns do not exist yet.
      await db.customStatement(
        'ALTER TABLE agent_endpoints_table DROP COLUMN extra_headers_json',
      );
      await db.customStatement(
        'ALTER TABLE agent_endpoints_table DROP COLUMN provider_order_json',
      );
      // v20 column: the v19→v20 migration adds it back.
      await db.customStatement(
        'ALTER TABLE agent_endpoints_table DROP COLUMN project_id',
      );
      // v21 columns: the v20→v21 migration adds the OAuth block back, so the
      // simulation must not leave them in place (duplicate column otherwise).
      for (final column in const [
        'oauth_client_id',
        'oauth_client_secret',
        'oauth_token_endpoint',
        'oauth_resource',
        'oauth_scopes',
        'oauth_access_token',
        'oauth_refresh_token',
        'oauth_expires_at',
        'oauth_connected_at',
      ]) {
        await db.customStatement(
          'ALTER TABLE external_mcp_servers_table DROP COLUMN $column',
        );
      }
      await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
      await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
      await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
      await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_tools');
      await db.customStatement('ALTER TABLE mini_games_table DROP COLUMN config_json');
      await db.customStatement('DROP TABLE IF EXISTS mini_game_matches_table');
      await db.customStatement('DROP TABLE IF EXISTS artifacts_table');
      await db.customStatement('DROP TABLE IF EXISTS offline_map_routes_table');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN group_id');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_chain_node_ids_json');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN proxy_json');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN forwards_json');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN env_json');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN start_command');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN term_type');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN keep_alive_seconds');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN connect_timeout_seconds');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN agent_forwarding');
      await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN extra_password');
      await db.customStatement('DROP TABLE IF EXISTS ssh_groups_table');
      await db.customStatement('DROP TABLE IF EXISTS plan_questions_table');
      await db.customStatement('PRAGMA user_version = 18');
      await db.close();

      db = NoklyrDatabase(NativeDatabase(file));
      repo = AgentRepository(database: db);
      final legacy = (await repo.listEndpoints()).single;
      expect(legacy.id, ep.id);
      expect(legacy.extraHeaders, isEmpty);
      expect(legacy.providerOrder, isEmpty);

      // Corrupt JSON must not throw either.
      await db.customStatement(
        "UPDATE agent_endpoints_table SET extra_headers_json = 'not json', "
        "provider_order_json = '42'",
      );
      final corrupt = (await repo.listEndpoints()).single;
      expect(corrupt.extraHeaders, isEmpty);
      expect(corrupt.providerOrder, isEmpty);

      // Post-migration writes round-trip the new columns.
      await repo.updateEndpoint(
        corrupt.copyWith(
          extraHeaders: {'cf-aig-authorization': 'Bearer t'},
          providerOrder: const ['anthropic'],
        ),
      );
      final saved = (await repo.listEndpoints()).single;
      expect(saved.extraHeaders, {'cf-aig-authorization': 'Bearer t'});
      expect(saved.providerOrder, ['anthropic']);
      await db.close();
    });
  });
}