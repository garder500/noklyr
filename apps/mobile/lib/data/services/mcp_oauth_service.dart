import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'mcp_oauth_http.dart';
import 'mcp_oauth_models.dart';

export 'mcp_oauth_models.dart';

/// OAuth 2.1 / MCP authorization flow for a remote MCP server.
///
/// Discovery follows RFC 9728 (protected-resource metadata, located from the
/// `WWW-Authenticate` header or derived from the MCP URL) then the
/// authorization-server metadata. Registration is RFC 7591 DCR, the code flow
/// is PKCE S256 only, and every token request carries the RFC 8707 `resource`
/// so the issued token is bound to this MCP endpoint.
class McpOAuthService {
  McpOAuthService({
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 20),
  }) : _http = McpOAuthHttp(client: httpClient, timeout: timeout);

  /// The only redirect the target servers accept: a loopback HTTP URL with a
  /// fixed port. No local socket is opened; the embedded web view intercepts
  /// the navigation and reads the `code` from its query string.
  static const String loopbackRedirectUri = 'http://127.0.0.1:8420/callback';

  final McpOAuthHttp _http;

  static final Random _random = Random.secure();

  /// Resolves the authorization server for [mcpUrl].
  ///
  /// [wwwAuthenticate] is the raw `WWW-Authenticate` value of a 401; when it
  /// carries `resource_metadata`, that URL wins. Otherwise the metadata URL is
  /// derived from the resource URL (path-suffixed well-known location).
  Future<McpOAuthDiscovery> discover(
    String mcpUrl, {
    String? wwwAuthenticate,
  }) async {
    final Uri resource;
    try {
      resource = Uri.parse(mcpUrl);
    } on FormatException {
      _fail('discovery_failed', 'Invalid MCP URL: $mcpUrl');
    }
    if (!resource.hasScheme || resource.host.isEmpty) {
      _fail('discovery_failed', 'Invalid MCP URL: $mcpUrl');
    }

    final protected = await _http.get(
      McpOAuthWellKnown.protectedResource(resource, wwwAuthenticate),
      'discovery_failed',
    );
    final servers = protected['authorization_servers'];
    final issuer = servers is List && servers.isNotEmpty
        ? servers.first.toString()
        : resource.origin;
    final server = await _authorizationServerMetadata(Uri.parse(issuer));

    final authorizationEndpoint = server['authorization_endpoint'];
    final tokenEndpoint = server['token_endpoint'];
    if (authorizationEndpoint == null || tokenEndpoint == null) {
      _fail(
        'discovery_failed',
        'Authorization server metadata lacks an authorize or token endpoint',
      );
    }
    final protectedScopes = protected['scopes_supported'];
    final serverScopes = server['scopes_supported'];
    final resolvedScopes = <String>[];
    void addScopes(Object? raw) {
      if (raw is! List) return;
      for (final value in raw) {
        final text = value.toString().trim();
        if (text.isNotEmpty && !resolvedScopes.contains(text)) {
          resolvedScopes.add(text);
        }
      }
    }

    addScopes(protectedScopes);
    final supportsOfflineAccess = serverScopes is List &&
        serverScopes.any((s) => s.toString().trim() == 'offline_access');
    if (resolvedScopes.isEmpty) {
      addScopes(serverScopes);
    } else if (supportsOfflineAccess &&
        !resolvedScopes.contains('offline_access')) {
      resolvedScopes.add('offline_access');
    }

    return McpOAuthDiscovery(
      resourceUrl: protected['resource']?.toString() ?? mcpUrl,
      authorizationServer: server['issuer']?.toString() ?? issuer,
      authorizationEndpoint: authorizationEndpoint.toString(),
      tokenEndpoint: tokenEndpoint.toString(),
      registrationEndpoint: _nullIfEmpty(server['registration_endpoint']),
      revocationEndpoint: _nullIfEmpty(server['revocation_endpoint']),
      scopesSupported: resolvedScopes,
      supportsOfflineAccess: supportsOfflineAccess,
    );
  }

  /// Registers a client dynamically (RFC 7591). The Noklyr client is public:
  /// `token_endpoint_auth_method` is `none`, so no secret is expected back.
  Future<McpOAuthClient> register({
    required McpOAuthDiscovery discovery,
    required String clientName,
    String? scope,
    String redirectUri = loopbackRedirectUri,
  }) async {
    final endpoint = discovery.registrationEndpoint;
    if (endpoint == null || endpoint.isEmpty) {
      _fail(
        'registration_not_supported',
        'The authorization server exposes no registration endpoint',
      );
    }

    final normalizedScope = scope?.trim() ?? '';
    final json = await _http.postJson(
      Uri.parse(endpoint),
      'registration_failed',
      <String, dynamic>{
        'client_name': clientName,
        'redirect_uris': [redirectUri],
        'grant_types': ['authorization_code', 'refresh_token'],
        'response_types': ['code'],
        'token_endpoint_auth_method': 'none',
        if (normalizedScope.isNotEmpty) 'scope': normalizedScope,
      },
    );

    final clientId = _nullIfEmpty(json['client_id']);
    if (clientId == null) {
      _fail('registration_failed', 'Registration response has no client_id');
    }
    final method = json['token_endpoint_auth_method']?.toString() ?? 'none';
    return McpOAuthClient(
      clientId: clientId,
      redirectUri: redirectUri,
      clientSecret: method == 'none'
          ? null
          : _nullIfEmpty(json['client_secret']),
    );
  }

  /// 43-character base64url PKCE verifier (32 random bytes, no padding).
  static String createVerifier() => _randomToken(32);

  /// Opaque `state` binding the authorize request to its redirect (CSRF).
  static String createState() => _randomToken(16);

  /// S256 challenge: base64url(sha256(verifier)) without padding.
  static String challengeFor(String verifier) => base64Url
      .encode(sha256.convert(utf8.encode(verifier)).bytes)
      .replaceAll('=', '');

  static Uri buildAuthorizeUrl({
    required McpOAuthDiscovery discovery,
    required McpOAuthClient client,
    required String verifier,
    required String state,
    List<String>? scopes,
  }) {
    final scope = (scopes ?? const <String>[])
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' ');
    return Uri.parse(discovery.authorizationEndpoint).replace(
      queryParameters: <String, String>{
        'response_type': 'code',
        'client_id': client.clientId,
        'redirect_uri': client.redirectUri,
        'state': state,
        'code_challenge': challengeFor(verifier),
        'code_challenge_method': 'S256',
        'resource': discovery.resourceUrl,
        if (scope.isNotEmpty) 'scope': scope,
      },
    );
  }

  Future<McpOAuthTokens> exchangeCode({
    required McpOAuthDiscovery discovery,
    required McpOAuthClient client,
    required String code,
    required String verifier,
  }) {
    return _tokenRequest(
      discovery: discovery,
      client: client,
      form: <String, String>{
        'grant_type': 'authorization_code',
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': client.redirectUri,
      },
    );
  }

  Future<McpOAuthTokens> refresh({
    required McpOAuthDiscovery discovery,
    required McpOAuthClient client,
    required String refreshToken,
  }) {
    return _tokenRequest(
      discovery: discovery,
      client: client,
      form: <String, String>{
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      },
      previousRefreshToken: refreshToken,
    );
  }

  /// Reads `code`, `state`, `error` and `iss` from the intercepted redirect.
  static McpOAuthResult parseRedirect(
    Uri redirect, {
    required String expectedState,
  }) {
    final params = redirect.queryParameters;
    if (expectedState.isNotEmpty && params['state'] != expectedState) {
      _fail(
        'state_mismatch',
        'Redirect state does not match the authorize request',
      );
    }
    return McpOAuthResult(
      code: _nullIfEmpty(params['code']),
      error: _nullIfEmpty(params['error']),
      errorDescription: _nullIfEmpty(params['error_description']),
      issuer: _nullIfEmpty(params['iss']),
    );
  }

  /// Releases the underlying HTTP client.
  void close() => _http.close();

  Future<Map<String, dynamic>> _authorizationServerMetadata(Uri issuer) async {
    Object? lastError;
    for (final candidate in McpOAuthWellKnown.authorizationServer(issuer)) {
      try {
        final json = await _http.get(candidate, 'discovery_failed');
        if (json['authorization_endpoint'] != null &&
            json['token_endpoint'] != null) {
          return json;
        }
        lastError = 'missing endpoints in $candidate';
      } on McpOAuthException catch (error) {
        lastError = error.message;
      }
    }
    _fail(
      'discovery_failed',
      'No authorization server metadata for ${issuer.origin} ($lastError)',
    );
  }

  Future<McpOAuthTokens> _tokenRequest({
    required McpOAuthDiscovery discovery,
    required McpOAuthClient client,
    required Map<String, String> form,
    String? previousRefreshToken,
  }) async {
    final tokenUri = Uri.parse(discovery.tokenEndpoint);
    final secret = client.clientSecret;

    Future<Map<String, dynamic>> sendTokenForm({
      required bool includeResource,
      required bool useBasicAuth,
    }) {
      final body = Map<String, String>.from(form)
        ..['client_id'] = client.clientId;
      if (includeResource && discovery.resourceUrl.trim().isNotEmpty) {
        body['resource'] = discovery.resourceUrl;
      }
      Map<String, String>? extraHeaders;
      if (secret != null && secret.isNotEmpty) {
        if (useBasicAuth) {
          final basic = base64Encode(utf8.encode('${client.clientId}:$secret'));
          extraHeaders = {'Authorization': 'Basic $basic'};
        } else {
          body['client_secret'] = secret;
        }
      }
      return _http.postForm(
        tokenUri,
        'token_exchange_failed',
        body,
        extraHeaders: extraHeaders,
      );
    }

    final isRefresh = form['grant_type'] == 'refresh_token';
    var includeResource = true;
    var useBasicAuth = false;
    late Map<String, dynamic> json;
    try {
      json = await sendTokenForm(
        includeResource: includeResource,
        useBasicAuth: useBasicAuth,
      );
    } on McpOAuthException catch (e) {
      var retried = false;
      if (isRefresh &&
          includeResource &&
          discovery.resourceUrl.trim().isNotEmpty &&
          (e.code == 'invalid_target' ||
              e.code == 'invalid_request' ||
              e.message.toLowerCase().contains('resource'))) {
        includeResource = false;
        retried = true;
      } else if (secret != null &&
          secret.isNotEmpty &&
          !useBasicAuth &&
          e.code == 'invalid_client') {
        useBasicAuth = true;
        retried = true;
      }
      if (!retried) rethrow;
      json = await sendTokenForm(
        includeResource: includeResource,
        useBasicAuth: useBasicAuth,
      );
    }

    final accessToken = _nullIfEmpty(json['access_token']);
    if (accessToken == null) {
      _fail('token_exchange_failed', 'Token response has no access_token');
    }
    final expiresIn = num.tryParse(json['expires_in']?.toString() ?? '');
    return McpOAuthTokens(
      accessToken: accessToken,
      refreshToken: _nullIfEmpty(json['refresh_token']) ?? previousRefreshToken,
      expiresAt: expiresIn == null
          ? null
          : DateTime.now().add(Duration(seconds: expiresIn.toInt())),
      scope: _nullIfEmpty(json['scope']),
      tokenType: _nullIfEmpty(json['token_type']) ?? 'Bearer',
    );
  }

  static Never _fail(String code, String message) =>
      throw McpOAuthException(code, message);

  static String _randomToken(int bytes) {
    final buffer = List<int>.generate(bytes, (_) => _random.nextInt(256));
    return base64Url.encode(buffer).replaceAll('=', '');
  }

  static String? _nullIfEmpty(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
