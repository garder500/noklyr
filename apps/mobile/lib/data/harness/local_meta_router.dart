import 'dart:convert';

import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// On-device models only see the `run_tool` meta-tool: expand it into the
/// real tool (BM25 ranking, MCP server scoping) and fill its arguments with
/// a one-tool sub-call. Moved unchanged from the agent ViewModel.
// ignore_for_file: no_leading_underscores_for_local_identifiers
Future<AgentToolCallEvent> routeMetaTool({
  required AgentEndpoint ep,
  required AgentToolCallEvent c,
  required List<HarnessToolDefinition> tools,
  required List<String> issues,
  required ModelGateway models,
}) async {
  final _activeTools = tools;
  Map<String, dynamic> meta = {};
  try {
    final d = jsonDecode(c.input);
    if (d is Map<String, dynamic>) meta = d;
  } catch (_) {}
  final query = '${meta['query'] ?? ''} ${meta['task'] ?? ''}';
  final task = (meta['task'] ?? meta['query'] ?? '').toString();
  // If the query names a connected MCP server, only search that server's tools.
  final label = ToolRouter.matchLabel(query, _activeTools);
  HarnessToolDefinition? best;
  if (label != null) {
    final pool = ToolRouter.serverTools(label, _activeTools);
    final rest = ToolRouter.stripLabel(query, label);
    best = rest.isEmpty ? null : ToolRouter.rank(rest, pool).firstOrNull;
    if (best == null) {
      final names = [
        for (final t in pool.take(30))
          t.name.replaceFirst(RegExp(r'^mcp__[^_]+(?:_[^_]+)*?__'), ''),
      ];
      return AgentToolCallEvent(
        toolCallId: c.toolCallId,
        name: ToolRouter.noMatchName,
        input: jsonEncode({
          'query': query.trim(),
          'mcp_servers': [label],
          'hint':
              'MCP server "$label" is connected with ${pool.length} tools: '
              '${names.join(', ')}. Call run_tool again with query="$label <tool keywords>".',
        }),
      );
    }
  } else if (ToolRouter.mentionsMcp(query)) {
    // "MCP" without a server name: search only MCP tools, else describe them.
    final pool = ToolRouter.allMcpTools(_activeTools);
    best = ToolRouter.rank(query, pool).firstOrNull;
    if (best == null) {
      final labels = ToolRouter.mcpLabels(_activeTools);
      final overview = [
        for (final l in labels)
          '"$l" (${ToolRouter.serverTools(l, _activeTools).length} tools)',
      ];
      return AgentToolCallEvent(
        toolCallId: c.toolCallId,
        name: ToolRouter.noMatchName,
        input: jsonEncode({
          'query': query.trim(),
          'mcp_servers': labels,
          'hint': overview.isEmpty
              ? 'No MCP tools are loaded on this assistant.'
                    '${issues.isEmpty ? '' : ' MCP problem: ${issues.join(' | ')}'}'
              : 'Connected MCP servers: ${overview.join(', ')}. '
                    'Tell the user which servers are connected; to use one, call '
                    'run_tool with query="<server name> <tool keywords>".'
                    '${issues.isEmpty ? '' : ' Issues: ${issues.join(' | ')}'}',
        }),
      );
    }
  } else {
    best = ToolRouter.rank(query, _activeTools).firstOrNull;
  }
  if (best == null) {
    final labels = ToolRouter.mcpLabels(_activeTools);
    return AgentToolCallEvent(
      toolCallId: c.toolCallId,
      name: ToolRouter.noMatchName,
      input: jsonEncode({
        'query': query.trim(),
        'mcp_servers': labels,
        'hint': labels.isEmpty
            ? 'No tool matches. No MCP tools are loaded.'
                  '${issues.isEmpty ? '' : ' MCP problem: ${issues.join(' | ')}'}'
            : 'No tool matches. Connected MCP servers: ${labels.join(', ')}.',
      }),
    );
  }
  var args = <String, dynamic>{};
  final required = (best.inputSchema['required'] as List?) ?? const [];
  final hasParams =
      ((best.inputSchema['properties'] as Map?)?.isNotEmpty ?? false);
  if (hasParams || required.isNotEmpty) {
    try {
      final reply = await models.completeLocal(
        endpoint: ep,
        system: ToolRouter.subAgentSystem(best),
        user: task,
      );
      args = ToolRouter.parseArgs(reply);
    } catch (_) {}
  }
  return AgentToolCallEvent(
    toolCallId: c.toolCallId,
    name: best.name,
    input: jsonEncode(args),
  );
}
