import 'dart:convert';
import 'dart:io';

import 'package:noklyr/data/services/mcp_oauth_service.dart';

/// A request as the loopback server received it, so assertions cover the wire
/// format and not merely that some call returned.
class SeenRequest {
  SeenRequest(this.method, this.path, this.headers, this.body);

  final String method;
  final String path;
  final Map<String, String> headers;
  final String body;

  Map<String, dynamic> get json => jsonDecode(body) as Map<String, dynamic>;
  Map<String, String> get form => Uri.splitQueryString(body);
}

typedef RequestHandler = Future<void> Function(HttpRequest request);

/// Writes [payload] as JSON and closes the response.
Future<void> replyJson(
  HttpRequest request,
  Object payload, {
  int status = 200,
}) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(payload));
  await request.response.close();
}

/// Minimal stand-in for the Bot Creator OAuth server on loopback.
class FakeOAuthServer {
  HttpServer? _server;
  String origin = '';
  final List<SeenRequest> requests = <SeenRequest>[];
  RequestHandler handler = _notFound;

  static Future<void> _notFound(HttpRequest request) =>
      replyJson(request, <String, dynamic>{'error': 'not_found'}, status: 404);

  Future<void> start() async {
    requests.clear();
    handler = _notFound;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    origin = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final headers = <String, String>{};
      request.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values.join(', ');
      });
      requests.add(SeenRequest(request.method, request.uri.path, headers, body));
      try {
        await handler(request);
      } on Exception {
        await replyJson(
          request,
          <String, dynamic>{'error': 'handler_failed'},
          status: 500,
        );
      }
    });
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Map<String, dynamic> protectedMetadata() => <String, dynamic>{
    'authorization_servers': [origin],
    'bearer_methods_supported': ['header'],
    'resource': '$origin/mcp/user',
    'resource_name': 'Bot Creator',
    'scopes_supported': ['read:bots', 'write:commands'],
  };

  Map<String, dynamic> serverMetadata() => <String, dynamic>{
    'issuer': origin,
    'authorization_endpoint': '$origin/oauth/authorize',
    'token_endpoint': '$origin/oauth/token',
    'registration_endpoint': '$origin/oauth/register',
    'revocation_endpoint': '$origin/oauth/revoke',
    'code_challenge_methods_supported': ['S256'],
    'grant_types_supported': ['authorization_code', 'refresh_token'],
    'token_endpoint_auth_methods_supported': ['none', 'client_secret_post'],
  };

  McpOAuthDiscovery discovery() => McpOAuthDiscovery(
    resourceUrl: '$origin/mcp/user',
    authorizationServer: origin,
    authorizationEndpoint: '$origin/oauth/authorize',
    tokenEndpoint: '$origin/oauth/token',
    registrationEndpoint: '$origin/oauth/register',
    revocationEndpoint: '$origin/oauth/revoke',
    scopesSupported: const ['read:bots', 'write:commands'],
  );

  McpOAuthClient publicClient() => McpOAuthClient(
    clientId: 'bcc_abc123',
    redirectUri: McpOAuthService.loopbackRedirectUri,
  );
}
