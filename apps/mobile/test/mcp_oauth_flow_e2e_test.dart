import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/data/services/noklyr_database.dart';

import 'support/mcp_oauth_test_server.dart';

/// Full path over real sockets: discovery -> registration -> authorize URL ->
/// code exchange -> token stored in the in-memory DB -> MCP call carrying the
/// Bearer. Every step is counted, so an unauthenticated call cannot pass.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  const accessToken = 'access-live';
  late NoklyrDatabase db;
  late AgentRepository repository;
  late HttpServer server;
  late McpOAuthService service;
  late McpOAuthSession session;
  late String origin;
  var discoveryHits = 0;
  var registerHits = 0;
  var tokenHits = 0;
  var mcpHits = 0;
  var unauthorizedHits = 0;
  final paths = <String>[];
  final mcpMethods = <String>[];

  Future<void> serveMcp(HttpRequest request, String body) async {
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    if (authorization != 'Bearer $accessToken') {
      unauthorizedHits++;
      request.response.statusCode = 401;
      request.response.headers.set(
        HttpHeaders.wwwAuthenticateHeader,
        'Bearer resource_metadata='
        '"$origin/.well-known/oauth-protected-resource/mcp/user"',
      );
      await request.response.close();
      return;
    }
    mcpHits++;
    final payload = jsonDecode(body) as Map<String, dynamic>;
    final method = payload['method'];
    if (method != null) mcpMethods.add(method.toString());
    if (method == 'notifications/initialized') {
      request.response.statusCode = 202;
      await request.response.close();
      return;
    }
    request.response.headers.set('mcp-session-id', 'sess-1');
    if (method == 'initialize') {
      return replyJson(request, <String, dynamic>{
        'jsonrpc': '2.0',
        'id': payload['id'],
        'result': <String, dynamic>{
          'protocolVersion': '2025-03-26',
          'serverInfo': {'name': 'bot-creator', 'version': '1.0.0'},
        },
      });
    }
    if (method == 'tools/list') {
      return replyJson(request, <String, dynamic>{
        'jsonrpc': '2.0',
        'id': payload['id'],
        'result': <String, dynamic>{
          'tools': [
            {
              'name': 'echo',
              'description': 'Echo back the text',
              'inputSchema': {'type': 'object'},
            },
          ],
        },
      });
    }
    if (method == 'tools/call') {
      final params = payload['params'] as Map<String, dynamic>;
      final arguments = params['arguments'] as Map<String, dynamic>;
      return replyJson(request, <String, dynamic>{
        'jsonrpc': '2.0',
        'id': payload['id'],
        'result': <String, dynamic>{
          'content': [
            {'type': 'text', 'text': 'echo: ${arguments['text']}'},
          ],
        },
      });
    }
    return replyJson(request, <String, dynamic>{
      'jsonrpc': '2.0',
      'id': payload['id'],
      'result': <String, dynamic>{},
    });
  }

  Future<void> serve(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final path = request.uri.path;
    paths.add(path);

    switch (path) {
      case '/.well-known/oauth-protected-resource/mcp/user':
        discoveryHits++;
        return replyJson(request, <String, dynamic>{
          'authorization_servers': [origin],
          'resource': '$origin/mcp/user',
          'scopes_supported': ['read:bots', 'write:commands'],
        });
      case '/.well-known/oauth-authorization-server':
        discoveryHits++;
        return replyJson(request, <String, dynamic>{
          'issuer': origin,
          'authorization_endpoint': '$origin/oauth/authorize',
          'token_endpoint': '$origin/oauth/token',
          'registration_endpoint': '$origin/oauth/register',
        });
      case '/oauth/register':
        registerHits++;
        return replyJson(request, <String, dynamic>{
          'client_id': 'bcc_live',
          'token_endpoint_auth_method': 'none',
        }, status: 201);
      case '/oauth/token':
        tokenHits++;
        return replyJson(request, <String, dynamic>{
          'access_token': accessToken,
          'refresh_token': 'refresh-live',
          'expires_in': 3600,
          'scope': 'read:bots write:commands',
        });
      case '/mcp/user':
        return serveMcp(request, body);
    }
  }

  setUp(() async {
    db = NoklyrDatabase.memory();
    repository = AgentRepository(database: db);
    service = McpOAuthService();
    session = McpOAuthSession(repository: repository, service: service);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = 'http://127.0.0.1:${server.port}';
    discoveryHits = 0;
    registerHits = 0;
    tokenHits = 0;
    mcpHits = 0;
    unauthorizedHits = 0;
    paths.clear();
    mcpMethods.clear();
    server.listen(serve);
  });

  tearDown(() async {
    service.close();
    await server.close(force: true);
    await db.close();
  });

  test(
    'OAuth 2.1 connect then authenticated MCP calls over the wire',
    () async {
      final mcp = await repository.createExternalMcpServer(
        label: 'Bot Creator',
        url: '$origin/mcp/user',
      );

      final request = await session.begin(mcp);
      expect(discoveryHits, 2);
      expect(registerHits, 1);
      expect(tokenHits, 0);
      expect(paths, contains('/.well-known/oauth-protected-resource/mcp/user'));
      expect(
        request.authorizeUrl.queryParameters['resource'],
        '$origin/mcp/user',
      );
      expect(
        request.authorizeUrl.queryParameters['code_challenge_method'],
        'S256',
      );

      final redirect = Uri.parse(
        '${McpOAuthService.loopbackRedirectUri}'
        '?code=code-live&state=${request.state}',
      );
      await session.complete(mcp, request, redirect);
      expect(tokenHits, 1);

      final stored = (await repository.listExternalMcpServers()).single;
      expect(stored.isOAuthConnected, isTrue);
      expect(stored.oauth!.accessToken, accessToken);
      expect(stored.oauth!.refreshToken, 'refresh-live');
      expect(stored.oauth!.tokenEndpoint, '$origin/oauth/token');
      expect(stored.oauth!.scopes, <String>['read:bots', 'write:commands']);

      final client = ExternalMcpClient(oauth: session);
      final probed = await client.probeServer(
        url: stored.url,
        existingServer: stored,
      );
      expect(probed.requiresAuth, isFalse);
      expect(probed.tools.single['name'], 'echo');

      final tools = await client.discoverTools(stored);
      expect(tools.single['name'], 'echo');

      mcpMethods.clear();
      final output = await client.callTool(
        stored,
        toolName: 'echo',
        arguments: <String, dynamic>{'text': 'bonjour'},
      );
      expect(output, 'echo: bonjour');
      expect(
        mcpMethods,
        containsAllInOrder(['initialize', 'notifications/initialized', 'tools/call']),
      );

      // The Bearer was accepted on every call: a missing header would have
      // produced at least one 401 here.
      expect(unauthorizedHits, 0);
      expect(mcpHits, greaterThanOrEqualTo(5));
      expect(tokenHits, 1);
    },
  );

  test('SSE parser selects matching response id over server notifications', () {
    const sse = '''
event: message
data: {"jsonrpc":"2.0","method":"notifications/progress","params":{"progress":1}}

event: message
data: {"jsonrpc":"2.0","id":42,"result":{"tools":[{"name":"ping"}]}}

event: message
data: {"jsonrpc":"2.0","method":"notifications/message","params":{"data":"done"}}
''';
    final decoded = ExternalMcpClient.extractJsonRpcPayload(sse, expectedId: 42);
    expect(decoded['id'], 42);
    expect((decoded['result'] as Map)['tools'], hasLength(1));

    final fallback = ExternalMcpClient.extractJsonRpcPayload(sse);
    expect((fallback['result'] as Map)['tools'], hasLength(1));
  });
}
