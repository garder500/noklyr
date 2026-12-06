// Value types of the MCP OAuth 2.1 flow (RFC 9728 discovery, RFC 7591 client,
// RFC 6749 tokens) plus the well-known locations that serve the metadata.

/// Authorization-server metadata resolved for one MCP resource (RFC 9728).
class McpOAuthDiscovery {
  const McpOAuthDiscovery({
    required this.resourceUrl,
    required this.authorizationServer,
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.registrationEndpoint,
    this.revocationEndpoint,
    this.scopesSupported = const [],
    this.supportsOfflineAccess = false,
  });

  /// The MCP resource the tokens are scoped to (RFC 8707 `resource`).
  final String resourceUrl;
  final String authorizationServer;
  final String authorizationEndpoint;
  final String tokenEndpoint;
  final String? registrationEndpoint;
  final String? revocationEndpoint;
  final List<String> scopesSupported;
  final bool supportsOfflineAccess;
}

/// A dynamically registered public or confidential OAuth client.
class McpOAuthClient {
  const McpOAuthClient({
    required this.clientId,
    required this.redirectUri,
    this.clientSecret,
  });

  final String clientId;
  final String redirectUri;

  /// Null when the server issued a public client (`token_endpoint_auth_method`
  /// is `none`), which is the case for the Noklyr mobile client.
  final String? clientSecret;
}

/// A token response normalised across authorization-code and refresh grants.
class McpOAuthTokens {
  const McpOAuthTokens({
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.scope,
    this.tokenType = 'Bearer',
  });

  final String accessToken;
  final String? refreshToken;

  /// Null when the server omitted `expires_in` (token never expires).
  final DateTime? expiresAt;
  final String? scope;
  final String tokenType;

  bool get isExpired =>
      expiresAt != null && !expiresAt!.isAfter(DateTime.now());
}

/// Typed failure of any OAuth step; never thrown as a bare string or a crash.
class McpOAuthException implements Exception {
  const McpOAuthException(
    this.code,
    this.message, {
    this.isTransient = false,
    this.statusCode,
  });

  /// Server error code (`invalid_grant`), or a local one
  /// (`discovery_failed`, `registration_not_supported`, `state_mismatch`, ...).
  final String code;
  final String message;

  /// True for offline / timeout / 5xx / 429 failures where the stored
  /// `refresh_token` remains valid and retryable.
  final bool isTransient;
  final int? statusCode;

  @override
  String toString() => 'McpOAuthException($code): $message';
}

/// Outcome of an authorize redirect: a code, an error, or both metadata fields.
class McpOAuthResult {
  const McpOAuthResult({
    this.code,
    this.error,
    this.errorDescription,
    this.issuer,
  });

  final String? code;
  final String? error;
  final String? errorDescription;

  /// RFC 9207 `iss`, exposed but not enforced (the server always sends it).
  final String? issuer;

  bool get isSuccess => code != null && error == null;
}

/// Well-known locations serving the metadata of one MCP resource.
class McpOAuthWellKnown {
  static final RegExp _resourceMetadata = RegExp(
    r'resource_metadata\s*=\s*"([^"]+)"',
  );

  /// RFC 9728 protected-resource metadata. The `resource_metadata` link of a
  /// `WWW-Authenticate` header wins; without it the location is derived from
  /// the resource URL, path-suffixed per RFC 8414 (`/mcp/user` kept).
  static Uri protectedResource(Uri resource, String? wwwAuthenticate) {
    if (wwwAuthenticate != null && wwwAuthenticate.isNotEmpty) {
      final target = _resourceMetadata.firstMatch(wwwAuthenticate)?.group(1);
      if (target != null && target.isNotEmpty) return resource.resolve(target);
    }
    final path = resource.path.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse(
      '${resource.origin}/.well-known/oauth-protected-resource$path',
    );
  }

  /// RFC 8414 then OpenID candidates for [issuer], most specific first.
  static List<Uri> authorizationServer(Uri issuer) {
    final base = issuer.origin;
    final path = issuer.path.replaceAll(RegExp(r'/+$'), '');
    return <Uri>[
      if (path.isNotEmpty)
        Uri.parse('$base/.well-known/oauth-authorization-server$path'),
      Uri.parse('$base/.well-known/oauth-authorization-server'),
      if (path.isNotEmpty)
        Uri.parse('$base/.well-known/openid-configuration$path'),
      Uri.parse('$base/.well-known/openid-configuration'),
    ];
  }
}
