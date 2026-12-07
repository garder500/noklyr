import 'dart:convert';

import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Binding of one underlying [HarnessToolDefinition] to a Code Mode SDK path
/// (e.g. `noklyr.ssh.execReadonly` or `mcp.github.list_issues`).
class CodeModeToolBinding {
  const CodeModeToolBinding({
    required this.namespace,
    required this.methodName,
    required this.sdkPath,
    required this.rawTool,
    required this.effectiveSchema,
    required this.effectiveDescription,
  });

  final String namespace;
  final String methodName;
  final String sdkPath;
  final HarnessToolDefinition rawTool;
  final Map<String, dynamic> effectiveSchema;
  final String effectiveDescription;
}

/// Builds the fixed 2-tool Code Mode API (`execute_code` + `search_tools`),
/// deterministic TypeScript signatures, BM25/namespace search, and JS SDK prelude.
class CodeModeCatalog {
  const CodeModeCatalog._();

  static const executeToolName = 'execute_code';
  static const searchToolName = 'search_tools';

  static const executeCodeTool = HarnessToolDefinition(
    name: executeToolName,
    description:
        'Execute an asynchronous ES2023 JavaScript script in an isolated sandbox with the `noklyr.*` and `mcp.*` SDKs (plus `callTool(rawName, args)`). '
        'Use `search_tools` first when you need exact method names or argument schemas. '
        'Chain multiple calls, loop, filter, and aggregate in JS, then `return` a compact summary. Direct fetch/network is blocked.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'code': {
          'type': 'string',
          'description':
              'Async JavaScript body supporting top-level await and `return`.',
        },
      },
      'required': ['code'],
    },
    source: HarnessToolSource.dynamicScript,
  );

  static const searchToolsTool = HarnessToolDefinition(
    name: searchToolName,
    description:
        'Search available Noklyr and MCP SDK functions and return their TypeScript signatures. '
        'Pass keywords in `query` (or "*" for all) and/or filter by `namespace` (e.g. "noklyr.ssh", "mcp.github").',
    inputSchema: {
      'type': 'object',
      'properties': {
        'query': {
          'type': 'string',
          'description': 'Keywords or "*" to list matching tools',
        },
        'namespace': {
          'type': 'string',
          'description':
              'Optional namespace filter (e.g. "noklyr.ssh", "noklyr.s3", "mcp")',
        },
        'limit': {
          'type': 'integer',
          'description': 'Max tools to return (default 12, max 30)',
        },
      },
    },
    source: HarnessToolSource.localMemory,
  );

  /// Deterministic alphabetical order (`execute_code`, `search_tools`) keeps
  /// Anthropic Prompt Caching breakpoint #1 completely static across turns.
  static const List<HarnessToolDefinition> fixedTools = [
    executeCodeTool,
    searchToolsTool,
  ];

  static const _builtinRoutes = <String, (String ns, String method)>{
    // Une seule API fichiers : le jeu `fs_*` (défini par `FileDrivenToolHost`)
    // est exposé ici sous `noklyr.fs.*` pour le SDK Code Mode.
    'fs_delete': ('noklyr.fs', 'delete'),
    'fs_edit': ('noklyr.fs', 'edit'),
    'fs_glob': ('noklyr.fs', 'glob'),
    'fs_grep': ('noklyr.fs', 'grep'),
    'fs_ls': ('noklyr.fs', 'ls'),
    'fs_read': ('noklyr.fs', 'read'),
    'fs_write': ('noklyr.fs', 'write'),
    'noklyr_list_nodes': ('noklyr.ssh', 'listNodes'),
    'noklyr_ssh_probe_metrics': ('noklyr.ssh', 'probeMetrics'),
    'noklyr_ssh_exec_readonly': ('noklyr.ssh', 'execReadonly'),
    'noklyr_ssh_exec': ('noklyr.ssh', 'exec'),
    'noklyr_run_snippet': ('noklyr.ssh', 'runSnippet'),
    'noklyr_add_node': ('noklyr.ssh', 'addNode'),
    'noklyr_add_snippet': ('noklyr.ssh', 'addSnippet'),
    'noklyr_list_buckets': ('noklyr.s3', 'listBuckets'),
    'noklyr_s3_list': ('noklyr.s3', 'list'),
    'noklyr_s3_read_text': ('noklyr.s3', 'readText'),
    'noklyr_s3_write_text': ('noklyr.s3', 'writeText'),
    'noklyr_s3_patch_text': ('noklyr.s3', 'patchText'),
    'noklyr_s3_delete': ('noklyr.s3', 'delete'),
    'noklyr_s3_presign_url': ('noklyr.s3', 'presignUrl'),
    'noklyr_add_s3_bucket': ('noklyr.s3', 'addBucket'),
    'noklyr_memory_list': ('noklyr.memory', 'list'),
    'noklyr_memory_get': ('noklyr.memory', 'get'),
    'noklyr_memory_set': ('noklyr.memory', 'set'),
    'noklyr_schedule_reminder': ('noklyr.automations', 'scheduleReminder'),
    'noklyr_schedule_background_check': (
      'noklyr.automations',
      'scheduleBackgroundCheck',
    ),
    'noklyr_list_automations': ('noklyr.automations', 'list'),
    'noklyr_delete_automation': ('noklyr.automations', 'delete'),
    'noklyr_create_project': ('noklyr.cockpit', 'createProject'),
    'noklyr_list_projects': ('noklyr.cockpit', 'listProjects'),
    'noklyr_create_panel': ('noklyr.cockpit', 'createPanel'),
    'noklyr_list_panels': ('noklyr.cockpit', 'listPanels'),
    'noklyr_delete_panel': ('noklyr.cockpit', 'deletePanel'),
    'noklyr_github_list_repos': ('noklyr.github', 'listRepos'),
    'noklyr_github_read_file': ('noklyr.github', 'readFile'),
    'noklyr_github_commit_file': ('noklyr.github', 'commitFile'),
    'noklyr_github_patch_file': ('noklyr.github', 'patchFile'),
    'noklyr_github_ci_runs': ('noklyr.github', 'ciRuns'),
    'noklyr_business_api_fetch': ('noklyr.api', 'fetch'),
    'noklyr_add_api_connector': ('noklyr.api', 'addConnector'),
    'noklyr_add_external_mcp': ('noklyr.vault', 'addExternalMcp'),
    'web_search': ('noklyr.web', 'search'),
    'web_scrape': ('noklyr.web', 'scrape'),
    'local_translate': ('noklyr.web', 'translate'),
    'device_audit_overview': ('noklyr.device', 'auditOverview'),
    'device_files_roots': ('noklyr.device', 'filesRoots'),
    'device_files_list': ('noklyr.device', 'listFiles'),
    'device_files_search': ('noklyr.device', 'searchFiles'),
    'device_files_read_text': ('noklyr.device', 'readTextFile'),
    'device_files_write_text': ('noklyr.device', 'writeTextFile'),
    'device_calendar_list': ('noklyr.device', 'listCalendars'),
    'device_calendar_events': ('noklyr.device', 'listCalendarEvents'),
    'device_calendar_search': ('noklyr.device', 'searchCalendar'),
    'device_calendar_free_slots': ('noklyr.device', 'freeSlots'),
    'device_calendar_create_event': ('noklyr.device', 'createCalendarEvent'),
    'device_calendar_update_event': ('noklyr.device', 'updateCalendarEvent'),
    'device_calendar_delete_event': ('noklyr.device', 'deleteCalendarEvent'),
    'device_contacts_search': ('noklyr.device', 'searchContacts'),
    'device_contacts_upsert': ('noklyr.device', 'upsertContact'),
    'device_location_current': ('noklyr.device', 'currentLocation'),
    'device_clipboard_read': ('noklyr.device', 'readClipboard'),
    'device_clipboard_write': ('noklyr.device', 'writeClipboard'),
    'device_set_alarm': ('noklyr.device', 'setAlarm'),
    'device_set_timer': ('noklyr.device', 'setTimer'),
    'device_set_flashlight': ('noklyr.device', 'setFlashlight'),
    'device_set_volume': ('noklyr.device', 'setVolume'),
    'device_open_action': ('noklyr.device', 'openAction'),
    'device_vision_ocr': ('noklyr.device', 'visionOcr'),
    'device_vision_scan_qr': ('noklyr.device', 'visionScanQr'),
    'device_vision_extract_entities': ('noklyr.device', 'visionExtractEntities'),
    'device_vision_generate_qr': ('noklyr.device', 'visionGenerateQr'),
    'invoke_script': ('noklyr.scripts', 'invoke'),
    'noklyr_create_tool': ('noklyr.scripts', 'createTool'),
    'noklyr_delete_tool': ('noklyr.scripts', 'deleteTool'),
    'noklyr_list_minigames': ('noklyr.minigames', 'list'),
    'noklyr_read_minigame': ('noklyr.minigames', 'read'),
    'noklyr_create_minigame': ('noklyr.minigames', 'create'),
    'noklyr_patch_minigame': ('noklyr.minigames', 'patch'),
    'noklyr_update_minigame': ('noklyr.minigames', 'update'),
    'noklyr_delete_minigame': ('noklyr.minigames', 'delete'),
    'noklyr_minigame_matches': ('noklyr.minigames', 'matches'),
    'noklyr_minigame_artifacts': ('noklyr.minigames', 'artifacts'),
    'noklyr_artifacts': ('noklyr.artifacts', 'manage'),
    'noklyr_preview_render': ('noklyr.preview', 'render'),
  };

  /// Maps raw [tools] deterministically into SDK bindings.
  static List<CodeModeToolBinding> buildBindings(
    List<HarnessToolDefinition> tools,
  ) {
    final sorted = [...tools]..sort((a, b) => a.name.compareTo(b.name));
    final usedPaths = <String>{};
    final out = <CodeModeToolBinding>[];

    for (final tool in sorted) {
      final (ns, baseMethod) = _routeFor(tool);
      var method = _sanitizeIdent(baseMethod);
      var candidate = '$ns.$method';
      if (usedPaths.contains(candidate)) {
        var idx = 2;
        while (usedPaths.contains('$ns.${method}_$idx')) {
          idx++;
        }
        method = '${method}_$idx';
        candidate = '$ns.$method';
      }
      usedPaths.add(candidate);

      final (schema, desc) = _effectiveSpec(tool);
      out.add(
        CodeModeToolBinding(
          namespace: ns,
          methodName: method,
          sdkPath: candidate,
          rawTool: tool,
          effectiveSchema: schema,
          effectiveDescription: desc,
        ),
      );
    }

    out.sort((a, b) => a.sdkPath.compareTo(b.sdkPath));
    return out;
  }

  static (String ns, String method) _routeFor(HarnessToolDefinition tool) {
    final builtin = _builtinRoutes[tool.name];
    if (builtin != null) return builtin;

    if (tool.source == HarnessToolSource.externalMcp) {
      final match = RegExp(r'^mcp__([^_]+(?:_[^_]+)*?)__(.+)$')
          .firstMatch(tool.name);
      final serverSlug = _sanitizeIdent(match?.group(1) ?? 'server');
      final remote = _toCamelCase(
        tool.remoteToolName ?? match?.group(2) ?? tool.name,
      );
      return ('mcp.$serverSlug', remote);
    }

    if (tool.source == HarnessToolSource.dynamicScript) {
      return ('noklyr.custom', _toCamelCase(tool.name));
    }

    return ('noklyr.extra', _toCamelCase(tool.name));
  }

  static (Map<String, dynamic>, String) _effectiveSpec(
    HarnessToolDefinition tool,
  ) {
    if (tool.name != 'invoke_script') {
      return (tool.inputSchema, tool.description);
    }
    // Remove the overlapping `js` runtime from `invoke_script` in Code Mode so
    // the model runs JS directly inside `execute_code` and uses `scripts.invoke`
    // only for local `sh` or remote `ssh`.
    final props = Map<String, dynamic>.from(
      (tool.inputSchema['properties'] as Map?)?.cast<String, dynamic>() ?? {},
    );
    props['runtime'] = {
      'type': 'string',
      'enum': ['sh', 'ssh'],
      'description': 'Target shell runtime (sh = Android local shell, ssh = remote SSH node)',
    };
    return (
      {
        ...tool.inputSchema,
        'properties': props,
      },
      'Execute an ephemeral shell script on Android (`sh`) or on a configured SSH node (`ssh`). For JavaScript, write it directly in `execute_code`.',
    );
  }

  static String _sanitizeIdent(String raw) {
    var s = raw.replaceAll(RegExp(r'[^A-Za-z0-9_$]'), '_');
    if (s.isEmpty) return 'tool';
    if (RegExp(r'^[0-9]').hasMatch(s)) s = '_$s';
    return s;
  }

  static String _toCamelCase(String raw) {
    final parts = raw
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'tool';
    final buf = StringBuffer(parts.first.toLowerCase());
    for (var i = 1; i < parts.length; i++) {
      final p = parts[i];
      buf.write('${p[0].toUpperCase()}${p.substring(1)}');
    }
    return _sanitizeIdent(buf.toString());
  }

  /// Compact namespace & method index (no per-tool schemas) for the cached system prompt.
  static String buildNamespaceIndex(List<CodeModeToolBinding> bindings) {
    if (bindings.isEmpty) return '(no tools enabled on this assistant)';
    final grouped = <String, List<CodeModeToolBinding>>{};
    for (final b in bindings) {
      grouped.putIfAbsent(b.namespace, () => []).add(b);
    }
    final keys = grouped.keys.toList()..sort();
    final lines = <String>[];
    for (final ns in keys) {
      final list = grouped[ns]!
        ..sort((a, b) => a.methodName.compareTo(b.methodName));
      final count = list.length;
      final plural = count == 1 ? '' : 's';
      if (ns.startsWith('noklyr.')) {
        final sigs = list.map(_compactMethodSig).join(', ');
        lines.add('- $ns ($count tool$plural): $sigs');
      } else if (count <= 20) {
        final names = list.map((b) => b.methodName).join(', ');
        lines.add('- $ns ($count tool$plural): $names');
      } else {
        lines.add('- $ns ($count tools — use search_tools)');
      }
    }
    return lines.join('\n');
  }

  static String _compactMethodSig(CodeModeToolBinding binding) {
    final props =
        (binding.effectiveSchema['properties'] as Map?)
            ?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    if (props.isEmpty) return '${binding.methodName}()';
    final required = ((binding.effectiveSchema['required'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();
    final ordered = [
      for (final k in props.keys)
        if (required.contains(k)) k,
      for (final k in props.keys)
        if (!required.contains(k)) '$k?',
    ];
    final shown = ordered.take(4).toList();
    if (ordered.length > 4) shown.add('...');
    return '${binding.methodName}(${shown.join(', ')})';
  }

  /// Code Mode instructions appended to the system prompt when enabled.
  static String buildSystemPromptSuffix(List<CodeModeToolBinding> bindings) {
    final index = buildNamespaceIndex(bindings);
    return '''[CODE MODE]
Instead of calling dozens of individual tool schemas, you have TWO tools:
1. `search_tools({ query?, namespace?, limit? })`: look up exact TypeScript signatures for `noklyr.*` and `mcp.*` tools.
2. `execute_code({ code })`: execute async ES2023 JavaScript in an isolated sandbox and `return` a compact JSON-serializable result.

Guidelines:
- Call `search_tools` before guessing unfamiliar tool signatures or parameters.
- Prefer combining multiple calls, loops (`Promise.all`), filtering, and aggregation inside ONE `execute_code` script so large intermediate outputs stay out of chat context.
- Write tight JS (no comments or boilerplate), filter/aggregate inside JS, and return only minimal fields.
- Do not echo raw JSON or scripts already visible in tool cards.
- JSON tool results are auto-parsed into JS objects/arrays; plain-text outputs (like SSH stdout) stay strings.
- `console.log(...)` output is returned alongside your `return` value.
- Direct network access (`fetch`, `XMLHttpRequest`, `WebSocket`) is disabled inside the sandbox; use `noklyr.web.*`, `noklyr.api.fetch`, or `mcp.*`.
- Escape hatch: `await callTool("raw_tool_name", args)` calls any enabled tool by raw name.

Available SDK namespaces:
$index''';
  }

  /// Renders a concise single-line TypeScript signature for one binding.
  static String renderTsSignature(CodeModeToolBinding binding) {
    final props = (binding.effectiveSchema['properties'] as Map?)
            ?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final required = ((binding.effectiveSchema['required'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();

    final paramSig = props.isEmpty
        ? ''
        : 'args: { ${[
            for (final e in props.entries)
              '${e.key}${required.contains(e.key) ? '' : '?'}: ${_tsType(e.value)}',
          ].join('; ')} }';

    var desc = binding.effectiveDescription
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (desc.length > 80) desc = '${desc.substring(0, 77)}...';
    return '${binding.sdkPath}($paramSig): Promise<any>; // $desc';
  }

  static String _tsType(dynamic schema) {
    if (schema is! Map) return 'any';
    final enums = schema['enum'];
    if (enums is List && enums.isNotEmpty) {
      return enums.map((v) => jsonEncode(v)).join(' | ');
    }
    return switch (schema['type']?.toString()) {
      'string' => 'string',
      'integer' || 'number' => 'number',
      'boolean' => 'boolean',
      'array' => '${_tsType(schema['items'])}[]',
      'object' => 'Record<string, any>',
      _ => 'any',
    };
  }

  /// Searches [bindings] by [namespace] and/or [query], returning TypeScript
  /// signatures ready to return from `search_tools`.
  static String search(
    List<CodeModeToolBinding> bindings, {
    String? query,
    String? namespace,
    int limit = 12,
    List<String> mcpIssues = const [],
  }) {
    final clampedLimit = limit.clamp(1, 30);
    final nsFilter = namespace?.trim().toLowerCase() ?? '';
    final q = query?.trim() ?? '';

    var pool = bindings;
    if (nsFilter.isNotEmpty) {
      pool = pool.where((b) {
        final bNs = b.namespace.toLowerCase();
        return bNs == nsFilter || bNs.startsWith('$nsFilter.');
      }).toList();
    }

    List<CodeModeToolBinding> matched;
    if (q.isEmpty || q == '*') {
      matched = pool.take(clampedLimit).toList();
    } else {
      final qLower = q.toLowerCase();
      final qTokens = qLower
          .split(RegExp(r'[^a-z0-9]+'))
          .where((t) => t.isNotEmpty)
          .toList();

      // Synthetic HarnessToolDefinitions combining SDK path + raw tool text so
      // ToolRouter BM25 indexes both `noklyr.ssh.execReadonly` and `ssh_exec`.
      final synthetic = <HarnessToolDefinition>[];
      final byName = <String, CodeModeToolBinding>{};
      for (final b in pool) {
        byName[b.rawTool.name] = b;
        final propNames =
            ((b.effectiveSchema['properties'] as Map?)?.keys ?? const [])
                .join(' ');
        synthetic.add(
          HarnessToolDefinition(
            name: '${b.sdkPath} ${b.rawTool.name}',
            description: '${b.effectiveDescription} $propNames',
            inputSchema: b.effectiveSchema,
            source: b.rawTool.source,
            mcpServerId: b.rawTool.mcpServerId,
            remoteToolName: b.rawTool.remoteToolName,
          ),
        );
      }
      final bm25 = ToolRouter.rank(q, synthetic, limit: clampedLimit);
      final ordered = <CodeModeToolBinding>[];
      final seen = <String>{};

      // Direct substring matches on sdkPath / raw name rank first.
      for (final b in pool) {
        final hay = '${b.sdkPath} ${b.rawTool.name}'.toLowerCase();
        if (hay.contains(qLower) ||
            (qTokens.isNotEmpty && qTokens.every(hay.contains))) {
          if (seen.add(b.sdkPath)) ordered.add(b);
        }
      }
      for (final s in bm25) {
        final rawName = s.name.split(' ').last;
        final b = byName[rawName];
        if (b != null && seen.add(b.sdkPath)) {
          ordered.add(b);
        }
      }
      matched = ordered.take(clampedLimit).toList();
    }

    if (matched.isEmpty) {
      final nsIndex = buildNamespaceIndex(bindings);
      final issues = mcpIssues.isEmpty ? '' : '\nMCP notices: ${mcpIssues.join(' | ')}';
      return 'No tools matched query="$q" namespace="$nsFilter".\nAvailable namespaces:\n$nsIndex$issues';
    }

    final buf = StringBuffer()
      ..writeln('// Matched ${matched.length} of ${pool.length} tool(s):');
    for (final b in matched) {
      buf.writeln(renderTsSignature(b));
    }
    if (mcpIssues.isNotEmpty) {
      buf.writeln('// MCP notices: ${mcpIssues.join(' | ')}');
    }
    return buf.toString().trimRight();
  }

  /// Generates the JavaScript SDK prelude defining `globalThis.noklyr`,
  /// `globalThis.mcp`, and `globalThis.callTool`.
  static String buildSdkPreludeJs(List<CodeModeToolBinding> bindings) {
    final buf = StringBuffer()
      ..writeln('const __parseOut = (raw) => {')
      ..writeln('  if (typeof raw !== "string") return raw;')
      ..writeln('  const t = raw.trim();')
      ..writeln('  if (!t) return "";')
      ..writeln('  if ((t[0] === "{" && t[t.length - 1] === "}") || (t[0] === "[" && t[t.length - 1] === "]")) {')
      ..writeln('    try { return JSON.parse(t); } catch (_) {}')
      ..writeln('  }')
      ..writeln('  return raw;')
      ..writeln('};')
      ..writeln('globalThis.callTool = async (rawName, args) => {')
      ..writeln('  const res = await globalThis.__noklyrCall(String(rawName), args && typeof args === "object" ? args : {});')
      ..writeln('  return __parseOut(res);')
      ..writeln('};')
      ..writeln('globalThis.noklyr = globalThis.noklyr || {};')
      ..writeln('globalThis.mcp = globalThis.mcp || {};');

    final createdPaths = <String>{'noklyr', 'mcp'};
    for (final b in bindings) {
      final segs = b.namespace.split('.');
      final acc = StringBuffer();
      for (var i = 0; i < segs.length; i++) {
        if (i > 0) acc.write('.');
        acc.write(segs[i]);
        final p = acc.toString();
        if (createdPaths.add(p)) {
          buf.writeln('globalThis.$p = globalThis.$p || {};');
        }
      }
      buf.writeln(
        'globalThis.${b.sdkPath} = (args = {}) => globalThis.callTool(${jsonEncode(b.rawTool.name)}, args);',
      );
    }

    return buf.toString();
  }
}
