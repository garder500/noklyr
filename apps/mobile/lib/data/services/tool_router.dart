import 'dart:convert';
import 'dart:math' as math;

import 'package:noklyr/domain/models/noklyr_models.dart';

/// "Option A" tool router for small on-device models.
///
/// The main chat only sees ONE meta-tool [metaToolName]. When it is called,
/// Noklyr (1) ranks every real tool with BM25 on the query, (2) spawns a
/// throw-away sub-agent whose prompt contains ONLY the best tool's schema,
/// and (3) runs the resulting call through the normal policy engine.
class ToolRouter {
  const ToolRouter._();

  static const metaToolName = 'run_tool';
  static const noMatchName = 'tool_router_no_match';

  static const metaTool = HarnessToolDefinition(
    name: metaToolName,
    description:
        'Run any Noklyr tool (ssh, storage, web, memory, reminders, mini-games...). '
        'Describe the tool you need in "query" and what to do in "task".',
    inputSchema: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'keywords of the tool needed'},
        'task': {'type': 'string', 'description': 'what to do, in plain words'},
      },
      'required': ['query', 'task'],
    },
    source: HarnessToolSource.localMemory,
  );

  static const _stop = {
    'get', 'set', 'list', 'run', 'tool', 'tools', 'mcp', 'the', 'and', 'for',
    'status', 'state', 'info', 'do', 'to', 'of', 'me', 'my', 'un', 'une',
    'le', 'la', 'les', 'de', 'des', 'du', 'etat', 'donne', 'give',
  };

  static List<String> _tokens(String s, {bool filter = true}) =>
      RegExp(r'[a-z0-9]+')
          .allMatches(s.toLowerCase().replaceAll('_', ' '))
          .map((m) => m.group(0)!)
          .where((t) => t.length > 1 && (!filter || !_stop.contains(t)))
          .toList();

  /// Labels of connected MCP servers (shown to the model so it can name them).
  static List<String> mcpLabels(List<HarnessToolDefinition> tools) => {
        for (final t in tools)
          if (t.source == HarnessToolSource.externalMcp)
            RegExp(r'^\[MCP ([^\]]+)\]').firstMatch(t.description)?.group(1) ?? '',
      }.where((l) => l.isNotEmpty).toList();

  static String? _labelOf(HarnessToolDefinition t) =>
      t.source == HarnessToolSource.externalMcp
          ? RegExp(r'^\[MCP ([^\]]+)\]').firstMatch(t.description)?.group(1)
          : null;

  /// MCP server label whose words all appear in [query] ("Bot Creator" ->
  /// "Bot Creator"). Longest label wins.
  static String? matchLabel(String query, List<HarnessToolDefinition> tools) {
    final q = _tokens(query, filter: false).toSet();
    String? best;
    var bestLen = 0;
    for (final l in mcpLabels(tools)) {
      final lt = _tokens(l, filter: false);
      if (lt.isNotEmpty && lt.every(q.contains) && lt.length > bestLen) {
        best = l;
        bestLen = lt.length;
      }
    }
    return best;
  }

  /// True when [text] explicitly targets MCP ("mcp" word or a connected
  /// server's name): the caller should route without asking the model.
  static bool shouldForceRoute(String text, List<HarnessToolDefinition> tools) =>
      mentionsMcp(text) || matchLabel(text, tools) != null;

  static bool mentionsMcp(String text) =>
      _tokens(text, filter: false).contains('mcp');

  static List<HarnessToolDefinition> allMcpTools(
    List<HarnessToolDefinition> tools,
  ) =>
      [for (final t in tools) if (t.source == HarnessToolSource.externalMcp) t];

  static List<HarnessToolDefinition> serverTools(
    String label,
    List<HarnessToolDefinition> tools,
  ) =>
      [for (final t in tools) if (_labelOf(t) == label) t];

  /// [query] without the words of [label] (server name).
  static String stripLabel(String query, String label) {
    final drop = _tokens(label, filter: false).toSet();
    return _tokens(query, filter: false).where((t) => !drop.contains(t)).join(' ');
  }

  /// Returns tools sorted by BM25 relevance (best first, score > 0 only).
  static List<HarnessToolDefinition> rank(
    String query,
    List<HarnessToolDefinition> tools, {
    int limit = 3,
  }) {
    var q = _tokens(query);
    if (q.isEmpty) q = _tokens(query, filter: false);
    if (q.isEmpty || tools.isEmpty) return const [];
    final docs = <List<String>>[
      for (final t in tools)
        [
          // name weighted x3
          ..._tokens(t.name),
          ..._tokens(t.name),
          ..._tokens(t.name),
          ..._tokens(t.description),
        ],
    ];
    final avgLen =
        docs.fold<int>(0, (a, d) => a + d.length) / math.max(1, docs.length);
    final df = <String, int>{};
    for (final d in docs) {
      for (final term in d.toSet()) {
        df[term] = (df[term] ?? 0) + 1;
      }
    }
    const k1 = 1.4;
    const b = 0.75;
    final scored = <(HarnessToolDefinition, double)>[];
    for (var i = 0; i < tools.length; i++) {
      final d = docs[i];
      var score = 0.0;
      for (final term in q.toSet()) {
        // prefix-tolerant match (ssh ~ ssh_exec, remind ~ reminder)
        final tf = d.where((w) => w == term || (term.length > 3 && w.startsWith(term))).length;
        if (tf == 0) continue;
        final n = df[term] ?? 1;
        final idf = math.log(1 + (tools.length - n + 0.5) / (n + 0.5));
        score += idf * (tf * (k1 + 1)) / (tf + k1 * (1 - b + b * d.length / avgLen));
      }
      if (score > 0) scored.add((tools[i], score));
    }
    scored.sort((a, c) => c.$2.compareTo(a.$2));
    return [for (final s in scored.take(limit)) s.$1];
  }

  /// Compact prompt for the 1-tool sub-agent.
  static String subAgentSystem(HarnessToolDefinition tool) {
    var schema = jsonEncode(tool.inputSchema['properties'] ?? {});
    if (schema.length > 2500) schema = '${schema.substring(0, 2500)}...';
    var desc = tool.description;
    if (desc.length > 600) desc = '${desc.substring(0, 600)}...';
    return 'You fill arguments for ONE tool. Reply with ONLY a JSON object of arguments, no text.\n'
        'Tool: ${tool.name} - $desc\n'
        'Arguments schema: $schema';
  }

  /// Extracts the first JSON object from a sub-agent reply.
  static Map<String, dynamic> parseArgs(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return {};
    try {
      final d = jsonDecode(raw.substring(start, end + 1));
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return {};
  }
}
