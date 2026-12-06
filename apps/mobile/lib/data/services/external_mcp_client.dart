import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Result of probing an external MCP endpoint before saving.
class McpProbeResult {
  const McpProbeResult({
    this.serverName,
    this.serverVersion,
    this.protocolVersion,
    this.tools = const [],
    this.requiresAuth = false,
    this.authHint,
    this.oauthMetadataUrl,
  });

  final String? serverName;
  final String? serverVersion;
  final String? protocolVersion;
  final List<Map<String, dynamic>> tools;
  final bool requiresAuth;
  final String? authHint;
  final String? oauthMetadataUrl;
}

/// Streamable HTTP MCP Client (JSON-RPC 2.0) connecting Noklyr mobile directly
/// to external remote MCP servers (e.g. noklyr-mcp, Context7, Cloudflare, Linear, GitHub, custom).
///
/// Supports:
/// - Unauthenticated / public / local / Tailscale MCP servers (no token required)
/// - Bearer tokens, single `Header: Value`, or full JSON custom headers map
/// - `Mcp-Session-Id` stateful session forwarding
/// - Both `application/json` and `text/event-stream` (`data: {...}`) responses
/// - Auto-detection of server metadata, tools, and 401/OAuth auth requirements
class ExternalMcpClient {
  ExternalMcpClient({
    http.Client? httpClient,
    McpOAuthSession? oauth,
    this.timeout = const Duration(seconds: 30),
  }) : _http = httpClient ?? http.Client(),
       _oauthSession = oauth;

  final http.Client _http;
  final Duration timeout;

  /// Present once the app wires OAuth: it supplies the Bearer header of a
  /// connected server and renews it on expiry or on a 401/403.
  final McpOAuthSession? _oauthSession;

  /// Parses `authHeader` stored in Vault into HTTP headers.
  /// Supports:
  /// - Empty / null -> no auth headers
  /// - JSON object `{"X-API-Key": "...", "Authorization": "Bearer ..."}` -> multiple custom headers
  /// - `Header-Name: Value` -> single custom header
  /// - Raw token -> `Authorization: Bearer <token>`
  static Map<String, String> parseStoredHeaders(String? stored) {
    final raw = stored?.trim();
    if (raw == null || raw.isEmpty) return const {};

    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final out = <String, String>{};
          for (final entry in decoded.entries) {
            final k = entry.key.toString().trim();
            final v = entry.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              out[k] = v;
            }
          }
          return out;
        }
      } catch (_) {
        // Fall through to legacy parsing
      }
    }

    if (raw.contains(':')) {
      final idx = raw.indexOf(':');
      final k = raw.substring(0, idx).trim();
      final v = raw.substring(idx + 1).trim();
      if (k.isNotEmpty) {
        return {k: v};
      }
    }

    return {'Authorization': raw.startsWith('Bearer ') ? raw : 'Bearer $raw'};
  }

  /// Auto-detects server info, auth requirements (401/OAuth), and available tools
  /// just like Antigravity / Claude Code MCP onboarding.
  Future<McpProbeResult> probeServer({
    required String url,
    String? authHeader,
  }) {
    return _probe(
      ExternalMcpServer(
        id: 'probe',
        label: 'probe',
        url: url.trim(),
        authHeader: authHeader,
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<McpProbeResult> _probe(ExternalMcpServer probeServer) async {
    final initResp = await _rpcRaw(
      probeServer,
      method: 'initialize',
      params: {
        'protocolVersion': '2025-03-26',
        'capabilities': <String, dynamic>{},
        'clientInfo': {'name': 'noklyr-mobile', 'version': '0.2.0'},
      },
    );

    if (initResp.statusCode == 401 || initResp.statusCode == 403) {
      final wwwAuth = initResp.headers['www-authenticate'] ?? '';
      final oauthMatch = RegExp(
        r'resource_metadata="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(wwwAuth);
      return McpProbeResult(
        requiresAuth: true,
        authHint: wwwAuth.isNotEmpty
            ? 'HTTP ${initResp.statusCode} · $wwwAuth'
            : 'HTTP ${initResp.statusCode} · Authentication required (add Bearer token or Custom Headers)',
        oauthMetadataUrl: oauthMatch?.group(1),
      );
    }

    if (initResp.statusCode < 200 || initResp.statusCode >= 300) {
      throw Exception('MCP HTTP ${initResp.statusCode}: ${initResp.body}');
    }

    final sessionId = initResp.headers['mcp-session-id'];
    final initPayload = _extractJsonRpcPayload(initResp.body);
    if (initPayload['error'] != null) {
      throw Exception('MCP error: ${initPayload['error']}');
    }
    final initResult = initPayload['result'] is Map<String, dynamic>
        ? initPayload['result'] as Map<String, dynamic>
        : <String, dynamic>{};

    final serverInfo = initResult['serverInfo'] is Map<String, dynamic>
        ? initResult['serverInfo'] as Map<String, dynamic>
        : const <String, dynamic>{};

    // Send best-effort notifications/initialized (required by strict MCP servers)
    try {
      await _rpcRaw(
        probeServer,
        method: 'notifications/initialized',
        params: const {},
        sessionId: sessionId,
        isNotification: true,
      );
    } catch (_) {
      // Ignore if server doesn't require initialized notification
    }

    final toolsResult = await _rpc(
      probeServer,
      method: 'tools/list',
      params: const {},
      sessionId: sessionId,
    );
    final rawTools = toolsResult['tools'];
    final tools = rawTools is List
        ? rawTools
              .whereType<Map<String, dynamic>>()
              .map((t) => Map<String, dynamic>.from(t))
              .toList()
        : const <Map<String, dynamic>>[];

    return McpProbeResult(
      serverName: serverInfo['name']?.toString(),
      serverVersion: serverInfo['version']?.toString(),
      protocolVersion: initResult['protocolVersion']?.toString(),
      tools: tools,
    );
  }

  /// Runs `initialize` + `tools/list` against [server] and returns raw tool schema maps.
  Future<List<Map<String, dynamic>>> discoverTools(
    ExternalMcpServer server,
  ) async {
    final probe = await _probe(server);
    if (probe.requiresAuth) {
      throw Exception(
        probe.authHint ?? 'MCP authentication required (${server.label})',
      );
    }
    return probe.tools;
  }

  /// Calls a remote MCP tool via `tools/call` and returns flattened text output.
  Future<String> callTool(
    ExternalMcpServer server, {
    required String toolName,
    required Map<String, dynamic> arguments,
  }) async {
    // Establish session if server requires Mcp-Session-Id
    String? sessionId;
    try {
      final initResp = await _rpcRaw(
        server,
        method: 'initialize',
        params: {
          'protocolVersion': '2025-03-26',
          'capabilities': <String, dynamic>{},
          'clientInfo': {'name': 'noklyr-mobile', 'version': '0.2.0'},
        },
      );
      if (initResp.statusCode >= 200 && initResp.statusCode < 300) {
        sessionId = initResp.headers['mcp-session-id'];
      }
    } catch (_) {
      // Proceed directly to tools/call if stateless server rejects initialize
    }

    final result = await _rpc(
      server,
      method: 'tools/call',
      params: {'name': toolName, 'arguments': arguments},
      sessionId: sessionId,
    );

    final content = result['content'];
    if (content is List) {
      final parts = <String>[];
      for (final item in content) {
        if (item is Map<String, dynamic> && item['text'] != null) {
          parts.add(item['text'].toString());
        }
      }
      if (parts.isNotEmpty) return parts.join('\n');
    }
    return jsonEncode(result);
  }

  Future<http.Response> _rpcRaw(
    ExternalMcpServer server, {
    required String method,
    required Map<String, dynamic> params,
    String? sessionId,
    bool isNotification = false,
    bool allowRefresh = true,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      ...parseStoredHeaders(server.authHeader),
    };
    final oauth = _oauthSession;
    String? usedOAuthToken;
    if (oauth != null && server.isOAuthConnected) {
      // A server authenticated by OAuth has no authHeader, but if one is kept
      // the freshly minted Bearer must win.
      final oauthHeaders = await oauth.authHeaders(server);
      final authHeaderVal = oauthHeaders['Authorization'];
      if (authHeaderVal != null && authHeaderVal.startsWith('Bearer ')) {
        usedOAuthToken = authHeaderVal.substring('Bearer '.length);
      }
      headers.addAll(oauthHeaders);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      headers['Mcp-Session-Id'] = sessionId;
    }

    final payload = <String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      'params': params,
    };
    if (!isNotification) {
      payload['id'] = DateTime.now().microsecondsSinceEpoch;
    }

    final response = await _http
        .post(
          Uri.parse(server.url.trim()),
          headers: headers,
          body: jsonEncode(payload),
        )
        .timeout(timeout);

    final rejected = response.statusCode == 401 || response.statusCode == 403;
    if (!rejected ||
        !allowRefresh ||
        oauth == null ||
        !server.isOAuthConnected) {
      return response;
    }
    final renewed = await oauth.refreshIfRejected(
      server,
      failedAccessToken: usedOAuthToken,
    );
    if (!renewed) {
      throw McpOAuthException(
        'oauth_reconnect_required',
        'OAuth access to ${server.label} was refused and no refresh token '
            'is stored: reconnect the server OAuth',
      );
    }
    return _rpcRaw(
      server,
      method: method,
      params: params,
      sessionId: sessionId,
      isNotification: isNotification,
      allowRefresh: false,
    );
  }

  Future<Map<String, dynamic>> _rpc(
    ExternalMcpServer server, {
    required String method,
    required Map<String, dynamic> params,
    String? sessionId,
  }) async {
    final response = await _rpcRaw(
      server,
      method: method,
      params: params,
      sessionId: sessionId,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'MCP HTTP ${response.statusCode} (${server.label}): ${response.body}',
      );
    }

    final decoded = _extractJsonRpcPayload(response.body);
    if (decoded['error'] != null) {
      throw Exception('MCP error (${server.label}): ${decoded['error']}');
    }
    final result = decoded['result'];
    return result is Map<String, dynamic> ? result : <String, dynamic>{};
  }

  /// Supports both plain `application/json` and `text/event-stream` (`data: {...}`) MCP replies.
  static Map<String, dynamic> _extractJsonRpcPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, dynamic>{};
    if (trimmed.startsWith('{')) {
      return jsonDecode(trimmed) as Map<String, dynamic>;
    }
    for (final line in const LineSplitter().convert(trimmed).reversed) {
      final l = line.trim();
      if (l.startsWith('data:')) {
        final payload = l.substring(5).trim();
        if (payload.startsWith('{')) {
          return jsonDecode(payload) as Map<String, dynamic>;
        }
      }
    }
    throw FormatException('Unrecognized MCP response: $trimmed');
  }
}
