import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Streamable HTTP MCP Client (JSON-RPC 2.0) connecting Noklyr mobile directly
/// to external remote MCP servers (e.g. noklyr-mcp, Cloudflare, Linear, GitHub, custom).
class ExternalMcpClient {
  ExternalMcpClient({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Runs `initialize` + `tools/list` against [server] and returns raw tool schema maps.
  Future<List<Map<String, dynamic>>> discoverTools(
    ExternalMcpServer server,
  ) async {
    await _rpc(server, method: 'initialize', params: {
      'protocolVersion': '2025-03-26',
      'capabilities': <String, dynamic>{},
      'clientInfo': {'name': 'noklyr-mobile', 'version': '0.2.0'},
    });

    final result = await _rpc(server, method: 'tools/list', params: {});
    final tools = result['tools'];
    if (tools is! List) return const [];
    return tools
        .whereType<Map<String, dynamic>>()
        .map((t) => Map<String, dynamic>.from(t))
        .toList();
  }

  /// Calls a remote MCP tool via `tools/call` and returns flattened text output.
  Future<String> callTool(
    ExternalMcpServer server, {
    required String toolName,
    required Map<String, dynamic> arguments,
  }) async {
    final result = await _rpc(server, method: 'tools/call', params: {
      'name': toolName,
      'arguments': arguments,
    });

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

  Future<Map<String, dynamic>> _rpc(
    ExternalMcpServer server, {
    required String method,
    required Map<String, dynamic> params,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
    };

    final auth = server.authHeader?.trim();
    if (auth != null && auth.isNotEmpty) {
      if (auth.contains(':')) {
        final idx = auth.indexOf(':');
        headers[auth.substring(0, idx).trim()] = auth.substring(idx + 1).trim();
      } else {
        headers['Authorization'] =
            auth.startsWith('Bearer ') ? auth : 'Bearer $auth';
      }
    }

    final response = await _http.post(
      Uri.parse(server.url.trim()),
      headers: headers,
      body: jsonEncode({
        'jsonrpc': '2.0',
        'id': DateTime.now().microsecondsSinceEpoch,
        'method': method,
        'params': params,
      }),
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
