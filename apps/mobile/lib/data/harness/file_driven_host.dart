import 'dart:convert';

import 'package:flutter/foundation.dart' show Brightness;
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/visual_preview_service.dart';
import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Persists one Plan-Mode `ask_user` question and returns its stored id.
/// Implemented by the UI layer (see `PlanQuestionRepository`); kept as a port
/// so the harness host never imports Drift or the Flutter tree.
typedef PlanQuestionSink = Future<String> Function({
  required String prompt,
  required PlanQuestionKind kind,
  required List<String> options,
  required bool allowOther,
});

/// Wraps a [ContextualToolHost] with the unified file API
/// (`fs_ls`, `fs_glob`, `fs_read`, `fs_write`, `fs_edit`, `fs_grep`, `fs_delete`)
/// exposed in **every** tool-calling mode, plus unified sandbox
/// (`sandbox_exec`, `sandbox_test_ui`), runtime/exec, and MCP tools when
/// `endpoint.usesFileDrivenMode` is true.
///
/// All file paths go through [NoklyrVfs], so AUTO/CONFIRM/DENY policies and the
/// Plan-Mode write lock apply identically in File, Code, and Classic modes.
/// Plan Mode runs the same file toolset under a read-only [VfsAccessLock] (only
/// `/plans/<slug>.md` writable) and adds the `ask_user` tool; see [_planMode].
class FileDrivenToolHost implements ContextualToolHost {
  FileDrivenToolHost({
    required this.vfs,
    required this.inner,
    this.sandboxService,
    this.questionSink,
  }) {
    // Code Mode construit son SDK depuis `inner.catalog` : on lui transmet les
    // définitions `fs_*` et on repasse ses sous-appels par cet hôte, sinon ils
    // contourneraient `NoklyrVfs` (politiques + verrou Plan Mode).
    final codeHost = inner;
    if (codeHost is CodeModeToolHost) {
      codeHost.extraBindingTools = _fsTools;
      codeHost.subCallHost = this;
    }
  }

  final NoklyrVfs vfs;
  final ContextualToolHost inner;
  final SandboxService? sandboxService;

  /// Persists `ask_user` questions; `null` means Plan Mode questions are
  /// unavailable and the tool answers with a typed error.
  final PlanQuestionSink? questionSink;

  VfsAccessLock get accessLock => vfs.accessLock;

  String? _pendingQuestionId;

  /// Consumes the question created by the last successful `ask_user` call.
  /// The harness ends the turn with `RunOutcome.awaitingUserInput` when this
  /// returns an id.
  String? takePendingQuestionId() {
    final id = _pendingQuestionId;
    _pendingQuestionId = null;
    return id;
  }

  /// Plan Mode keeps `toolCallingMode.plan` (never `fileDriven`) but runs under
  /// a read-only lock: that lock is what turns the file toolset on.
  bool get _planMode => vfs.accessLock.readOnly;

  bool _isFileDriven(AgentEndpoint endpoint) =>
      endpoint.usesFileDrivenMode || _planMode;

  static const Set<String> _keptInnerToolNames = {
    'invoke_script',
    'noklyr_extension_install_deps',
    'noklyr_extension_list',
    'noklyr_list_nodes',
    'noklyr_preview_render',
    'noklyr_s3_presign_url',
    'noklyr_ssh_exec',
    'noklyr_ssh_exec_readonly',
    'noklyr_ssh_probe_metrics',
    'sandbox_install_package',
    'sandbox_list_packages',
    'sandbox_remove_package',
    'web_scrape',
    'web_search',
  };

  static const Set<String> _readOnlyInnerTools = {
    'noklyr_extension_list',
    'noklyr_list_nodes',
    'noklyr_preview_render',
    'noklyr_s3_presign_url',
    'noklyr_ssh_exec_readonly',
    'noklyr_ssh_probe_metrics',
    'sandbox_list_packages',
    'web_scrape',
    'web_search',
  };

  static final List<HarnessToolDefinition> _fsTools = [
    HarnessToolDefinition(
      name: 'fs_delete',
      description:
          'Delete a file or workspace directory (S3 deletes objects only; workspace root & protected files require confirmation).',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Normalized VFS path, e.g. /artifacts/old.txt or /s3/prod/bucket/key.',
          },
        },
        'required': ['path'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'fs_edit',
      description:
          'Apply an exact search-and-replace text edit to a file and return a compact unified diff.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Normalized VFS path to edit.',
          },
          'old_text': {
            'type': 'string',
            'description': 'Exact substring to replace.',
          },
          'new_text': {
            'type': 'string',
            'description': 'Replacement text.',
          },
          'replace_all': {
            'type': 'boolean',
            'description': 'Replace every occurrence instead of only the first match (default false).',
          },
        },
        'required': ['path', 'old_text', 'new_text'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'fs_glob',
      description:
          'Find files matching a glob pattern (e.g. **/*.md, /skills/**/SKILL.md).',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'pattern': {
            'type': 'string',
            'description': 'Glob pattern using *, ?, and **.',
          },
          'base_path': {
            'type': 'string',
            'description': 'Optional root folder to search from (default /).',
          },
        },
        'required': ['pattern'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'fs_grep',
      description:
          'Search text or regex matches across files inside a VFS path.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'pattern': {
            'type': 'string',
            'description': 'Regular expression or literal string to match.',
          },
          'base_path': {
            'type': 'string',
            'description': 'Optional base folder to search (default /).',
          },
          'glob': {
            'type': 'string',
            'description': 'Optional glob pattern restricting matched file paths.',
          },
          'max_matches': {
            'type': 'integer',
            'description': 'Maximum matching lines to return (default 100).',
          },
        },
        'required': ['pattern'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'fs_ls',
      description:
          'List directories and files in Noklyr VFS (/, /s3/<profile>/<bucket>/..., /nodes/<node>/..., /companion/...).',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Directory or file path to list (default /).',
          },
          'depth': {
            'type': 'integer',
            'description': 'Recursion depth between 1 and 5 (default 1).',
          },
          'include_hidden': {
            'type': 'boolean',
            'description': 'Include dotfiles inside the local workspace (default false).',
          },
        },
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'fs_read',
      description:
          'Read UTF-8 file contents (or slice by line numbers) from local workspace, S3, SSH nodes, or desktop companions.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Normalized VFS file path to read.',
          },
          'start_line': {
            'type': 'integer',
            'description': 'Optional 1-indexed start line.',
          },
          'end_line': {
            'type': 'integer',
            'description': 'Optional 1-indexed inclusive end line.',
          },
          'max_chars': {
            'type': 'integer',
            'description': 'Maximum characters to return (default 32000).',
          },
        },
        'required': ['path'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'fs_write',
      description:
          'Write or overwrite a file in local workspace, S3 (/s3/<profile>/<bucket>/<key>), SSH nodes, or writable companions.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Normalized target file path.',
          },
          'content': {
            'type': 'string',
            'description': 'Full UTF-8 file content to write.',
          },
        },
        'required': ['path', 'content'],
      },
      source: HarnessToolSource.localVfs,
    ),
  ];

  static final Set<String> _fsToolNames = {for (final t in _fsTools) t.name};

  static final List<HarnessToolDefinition> _sandboxTools = [
    HarnessToolDefinition(
      name: 'sandbox_exec',
      description:
          'Run code/commands in the unified workspace sandbox: runtime="js" (fast JavaScriptEngine/V8 with globalThis.fs), runtime="python" (offline Pyodide WASM with /workspace & noklyr_fs), runtime="sh" (workspace shell), runtime="ssh" (SSH node), or runtime="companion" (desktop project).',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'runtime': {
            'type': 'string',
            'enum': ['js', 'python', 'sh', 'ssh', 'companion'],
          },
          'script': {
            'type': 'string',
            'description': 'Code or shell command to execute.',
          },
          'cwd': {
            'type': 'string',
            'description': 'Optional relative workspace working folder (e.g. /projects/app).',
          },
          'args': {
            'type': 'object',
            'description': 'Optional JSON arguments passed as args / NOKLYR_ARGS.',
          },
          'node': {
            'type': 'string',
            'description': 'SSH node id or label when runtime="ssh".',
          },
          'companion': {
            'type': 'string',
            'description': 'Desktop companion label/id when runtime="companion".',
          },
          'project': {
            'type': 'string',
            'description': 'Desktop project id or name when runtime="companion".',
          },
          'timeout_seconds': {
            'type': 'integer',
            'description': 'Timeout in seconds (1..60, default 15).',
          },
        },
        'required': ['runtime', 'script'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'sandbox_test_ui',
      description:
          'Render an HTML file from the workspace (`path`), a Mini-Game (`game`), an artifact (`artifact_name`), or inline HTML (`html`) inside headless WebView with https://noklyr.local/ asset serving, execute async DOM `steps` & assertions, capture console_logs/errors/overflow, and return the PNG screenshot.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Workspace VFS path (e.g. /projects/app/index.html).',
          },
          'game': {
            'type': 'string',
            'description': 'Mini-Game ID or title.',
          },
          'artifact_name': {
            'type': 'string',
            'description': 'Global artifact name.',
          },
          'html': {
            'type': 'string',
            'description': 'Raw inline HTML document.',
          },
          'steps': {
            'type': 'array',
            'description': 'Optional declarative UI scenario steps ({action: wait|wait_for|click|type|assert_exists|assert_text|eval, selector, value, ms, contains, message, code}).',
            'items': {'type': 'object'},
          },
          'eval_js': {
            'type': 'string',
            'description': 'Optional async JS snippet using window.__test helpers.',
          },
          'viewport': {
            'type': 'string',
            'enum': ['mobile_portrait', 'mobile_landscape', 'square'],
          },
          'theme': {
            'type': 'string',
            'enum': ['dark', 'light'],
          },
          'wait_ms': {
            'type': 'integer',
          },
          'return_screenshot': {
            'type': 'boolean',
            'description': 'Attach PNG screenshot directly into next model turn (default true).',
          },
          'save_screenshot': {
            'type': 'boolean',
            'description': 'Persist PNG under /artifacts/previews/ (default true).',
          },
          'screenshot_name': {
            'type': 'string',
          },
          'focus': {
            'type': 'string',
          },
        },
      },
      source: HarnessToolSource.localVfs,
    ),
  ];

  static final Set<String> _sandboxToolNames = {
    for (final t in _sandboxTools) t.name,
  };

  /// Plan Mode only: asks the user one question and ends the turn.
  static final HarnessToolDefinition _askUserTool = HarnessToolDefinition(
    name: 'ask_user',
    description:
        'Ask the user ONE question when a plan decision is ambiguous, then end the turn. Choose `single_choice`/`multi_choice` with 2-8 options, or `text` for free input.',
    inputSchema: const {
      'type': 'object',
      'properties': {
        'prompt': {
          'type': 'string',
          'description': 'Question posée à l’utilisateur (une seule).',
        },
        'kind': {
          'type': 'string',
          'enum': ['single_choice', 'multi_choice', 'text'],
          'description': 'Format de réponse attendu (défaut : text).',
        },
        'options': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': '2 à 8 choix pour single_choice / multi_choice.',
        },
        'allow_other': {
          'type': 'boolean',
          'description':
              'Autoriser une réponse libre en plus des choix (défaut true).',
        },
      },
      'required': ['prompt'],
    },
    source: HarnessToolSource.localVfs,
  );

  static const String _planModeSuffix = '''
## Mode Plan — lecture seule
Le workspace est verrouillé : seule l’écriture de `/plans/<slug>.md` est acceptée, toute autre écriture/exécution est refusée et ne doit pas être tentée.
Explore avec `fs_ls`, `fs_read`, `fs_grep` puis rédige le plan dans le fichier autorisé.
Quand une décision te manque, appelle `ask_user` (une seule question par tour, 2 à 8 options) : le tour s’arrête jusqu’à la réponse de l’utilisateur. N’exécute rien avant l’approbation explicite du plan.''';

  @override
  List<String> get issues => inner.issues;

  LocalToolsRegistry? _resolveRegistry() {
    ToolHost cur = inner;
    for (var i = 0; i < 4; i++) {
      if (cur is LocalToolsHost) return cur.registry;
      if (cur is CodeModeToolHost) {
        cur = cur.inner;
        continue;
      }
      if (cur is FileDrivenToolHost) {
        cur = cur.inner;
        continue;
      }
      break;
    }
    return null;
  }

  Future<ProjectConfig?> _activeProjectConfig() async =>
      _resolveRegistry()?.resolveActiveProject();

  bool _isAllowedByProject(ProjectConfig? project, HarnessToolDefinition tool) {
    if (project == null || project.disabledNativeToolGroups.isEmpty) {
      return true;
    }
    return project.allowsNativeTool(tool.name, source: tool.source);
  }

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async {
    if (!endpoint.enableTools) return const [];
    final innerTools = await inner.catalog(endpoint);
    final project = await _activeProjectConfig();
    if (!_isFileDriven(endpoint)) {
      // Code Mode : le catalogue EXPOSÉ reste strictement `execute_code` +
      // `search_tools` (prompt caching) ; les `fs_*` y arrivent par le SDK JS
      // (`noklyr.fs.*` via `extraBindingTools`, cf. CodeModeToolHost).
      if (endpoint.usesCodeMode) return innerTools;
      // Classic : une seule API fichiers, `fs_*` en plus des outils métier.
      // Le tri alphabétique stabilise le préfixe de prompt caching.
      final merged = <HarnessToolDefinition>[
        ...innerTools,
        for (final fs in _fsTools)
          if (_isAllowedByProject(project, fs)) fs,
      ];
      merged.sort((a, b) => a.name.compareTo(b.name));
      return merged;
    }

    final plan = _planMode;
    final selected = <HarnessToolDefinition>[
      for (final fs in _fsTools)
        if (_isAllowedByProject(project, fs)) fs,
      // Sandbox tools stay visible in Plan Mode but always resolve to DENY:
      // the model gets an explicit policy refusal instead of a confusing
      // "tool not enabled" (and the Timeline shows a typed `denied`).
      if (sandboxService != null)
        for (final st in _sandboxTools)
          if (_isAllowedByProject(project, st)) st,
      for (final tool in innerTools)
        if ((plan
                ? _readOnlyInnerTools.contains(tool.name)
                : _shouldExposeInnerTool(tool)) &&
            _isAllowedByProject(project, tool))
          tool,
      if (plan) _askUserTool,
    ];
    // Alphabetical order stabilizes provider prompt caching prefixes.
    selected.sort((a, b) => a.name.compareTo(b.name));
    return selected;
  }

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async {
    if (!endpoint.enableTools) return null;
    if (!_isFileDriven(endpoint)) {
      return inner.systemPromptSuffix(endpoint);
    }
    final base = '''
## File-Driven Workspace
Everything in Noklyr is exposed as files under one unified VFS:
- `/SOUL.md`, `/MEMORY.md`: your core system identity & persistent memory.
- `/skills/<name>/SKILL.md`: reusable skill playbooks.
- `/extensions/<slug>/`: modular extensions (`manifest.json`, `tools/`, `SKILL.md`, `ui/`, `data/`).
- `/plans/`, `/projects/`, `/minigames/`, `/artifacts/`: local workspace files.
- `/s3/<profile>/<bucket>/<key>`: S3 accounts (use `fs_ls` on `/s3/<profile>` to discover buckets).
- `/nodes/<node>/<path>`: remote SSH node filesystems.
- `/companion/<pc>/<project>/<path>`: paired desktop workspaces.

Use `fs_ls`, `fs_glob`, `fs_grep`, `fs_read`, `fs_write`, `fs_edit`, and `fs_delete` before resorting to shell execution. Read files before editing them.
For web access from the app (search, HTTP JSON/APIs, or webpage scraping), use `web_search` and `web_scrape` directly (`sandbox_exec` `js` and `python` are intentionally offline; install offline packages via `sandbox_install_package` and inspect installed ones with `sandbox_list_packages`).
When testing or verifying code/UI you wrote, use `sandbox_exec` (`js`, `python`, `sh`, `ssh`, `companion`) or `sandbox_test_ui` (headless WebView supporting `/projects/`, `/minigames/`, `/extensions/`, `/artifacts/`). Use `noklyr_extension_list` and `noklyr_extension_install_deps` to inspect extensions and install their dependencies.''';
    return _planMode ? '$base\n\n$_planModeSuffix' : base;
  }

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    if (!endpoint.enableTools) return EffectiveToolDecision.deny;
    final project = await _activeProjectConfig();
    if (!_isAllowedByProject(project, tool)) {
      return EffectiveToolDecision.deny;
    }
    if (tool.name == _askUserTool.name) {
      return _planMode && questionSink != null
          ? EffectiveToolDecision.allow
          : EffectiveToolDecision.deny;
    }
    // `fs_*` est l'unique API fichiers : sa politique vient toujours du routeur
    // VFS, donc le verrou Plan Mode s'applique aussi hors File-Driven.
    if (_fsToolNames.contains(tool.name)) {
      final target = _policyTargetFor(tool.name, arguments);
      if (project != null && project.disabledNativeToolGroups.isNotEmpty) {
        final rawPath = target.path;
        if ((rawPath.startsWith('/companion') &&
                project.disabledNativeToolGroups.contains(
                  NativeToolGroup.companion,
                )) ||
            (rawPath.startsWith('/s3') &&
                project.disabledNativeToolGroups.contains(
                  NativeToolGroup.s3,
                )) ||
            (rawPath.startsWith('/nodes') &&
                project.disabledNativeToolGroups.contains(
                  NativeToolGroup.ssh,
                ))) {
          return EffectiveToolDecision.deny;
        }
      }
      ToolPolicy granular;
      try {
        granular = await vfs.resolvePolicy(target.path, target.op);
      } on VfsException catch (e) {
        if (e.code == VfsErrorCode.pathTraversal ||
            e.code == VfsErrorCode.invalidPath ||
            e.code == VfsErrorCode.policyBlocked) {
          return EffectiveToolDecision.deny;
        }
        granular = ToolPolicy.confirm;
      }
      return _mapPolicy(endpoint.executionMode, granular);
    }

    if (!_isFileDriven(endpoint)) {
      return inner.decide(endpoint, tool, arguments);
    }

    if (sandboxService != null && _sandboxToolNames.contains(tool.name)) {
      final runtime = arguments['runtime']?.toString().trim().toLowerCase();
      if (runtime == 'companion' &&
          project != null &&
          project.disabledNativeToolGroups.contains(
            NativeToolGroup.companion,
          )) {
        return EffectiveToolDecision.deny;
      }
      final granular = await _resolveSandboxPolicy(tool.name, arguments);
      return _mapPolicy(endpoint.executionMode, granular);
    }

    if (vfs.accessLock.readOnly && !_readOnlyInnerTools.contains(tool.name)) {
      return EffectiveToolDecision.deny;
    }
    return inner.decide(endpoint, tool, arguments);
  }

  Future<ToolPolicy> _resolveSandboxPolicy(
    String toolName,
    Map<String, dynamic> args,
  ) async {
    if (toolName == 'sandbox_test_ui') {
      final pathArg = args['path']?.toString().trim() ?? '';
      if (pathArg.isNotEmpty) {
        try {
          SandboxService.resolvePreviewConfinement(VfsPath.parse(pathArg));
        } on VfsException {
          return ToolPolicy.deny;
        }
      }
      return ToolPolicy.auto;
    }
    final runtime = args['runtime']?.toString().trim().toLowerCase() ?? 'js';
    final isLocalEval = runtime == 'js' || runtime == 'python' || runtime == 'py';
    if (vfs.accessLock.readOnly) {
      if (isLocalEval && vfs.accessLock.allowReadOnlySandboxEval) {
        return ToolPolicy.auto;
      }
      return ToolPolicy.deny;
    }
    if (isLocalEval) {
      return ToolPolicy.auto;
    }
    if (runtime == 'ssh') {
      final nodeRef = args['node']?.toString().trim() ?? '';
      final nodesRepo = sandboxService?.scriptRunner.nodesRepository;
      if (nodesRepo != null) {
        final nodes = await nodesRepo.listNodes();
        final match = nodeRef.isEmpty
            ? nodes.firstOrNull
            : nodes
                  .where(
                    (n) =>
                        n.id == nodeRef ||
                        n.label.toLowerCase() == nodeRef.toLowerCase(),
                  )
                  .firstOrNull;
        if (match != null) return match.mcpExecPolicy;
      }
      return ToolPolicy.confirm;
    }
    return ToolPolicy.confirm;
  }

  static EffectiveToolDecision _mapPolicy(
    AgentExecutionMode mode,
    ToolPolicy granular,
  ) {
    if (granular == ToolPolicy.deny) {
      return EffectiveToolDecision.deny;
    }
    return switch (mode) {
      AgentExecutionMode.ask => EffectiveToolDecision.confirm,
      AgentExecutionMode.auto => EffectiveToolDecision.allow,
      AgentExecutionMode.policy => switch (granular) {
        ToolPolicy.auto => EffectiveToolDecision.allow,
        ToolPolicy.confirm => EffectiveToolDecision.confirm,
        ToolPolicy.deny => EffectiveToolDecision.deny,
      },
    };
  }

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) {
    if (tool.name == _askUserTool.name) {
      return _executeAskUser(arguments);
    }
    if (_fsToolNames.contains(tool.name)) {
      return _executeFsTool(tool.name, arguments);
    }
    if (sandboxService != null && _sandboxToolNames.contains(tool.name)) {
      return _executeSandboxTool(null, tool.name, arguments, null);
    }
    if (vfs.accessLock.readOnly) {
      if (!_readOnlyInnerTools.contains(tool.name)) {
        return Future<String>.value(
          _errorJson(
            VfsErrorCode.policyBlocked,
            'Tool "${tool.name}" is blocked while workspace is locked read-only.',
          ),
        );
      }
      if (tool.name == 'noklyr_preview_render') {
        arguments = {...arguments, 'save_screenshot': false};
      }
    }
    return inner.execute(tool, arguments);
  }

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) {
    if (tool.name == _askUserTool.name) {
      return _executeAskUser(arguments);
    }
    if (_fsToolNames.contains(tool.name)) {
      return _executeFsTool(tool.name, arguments);
    }
    if (_isFileDriven(endpoint) &&
        sandboxService != null &&
        _sandboxToolNames.contains(tool.name)) {
      return _executeSandboxTool(endpoint, tool.name, arguments, context);
    }
    if (_isFileDriven(endpoint) && vfs.accessLock.readOnly) {
      if (!_readOnlyInnerTools.contains(tool.name)) {
        return Future<String>.value(
          _errorJson(
            VfsErrorCode.policyBlocked,
            'Tool "${tool.name}" is blocked while workspace is locked read-only.',
          ),
        );
      }
      if (tool.name == 'noklyr_preview_render') {
        arguments = {...arguments, 'save_screenshot': false};
      }
    }
    return inner.executeWithContext(endpoint, tool, arguments, context);
  }

  static bool _shouldExposeInnerTool(HarnessToolDefinition tool) {
    return tool.source == HarnessToolSource.externalMcp ||
        tool.source == HarnessToolSource.dynamicScript ||
        _keptInnerToolNames.contains(tool.name);
  }

  static ({String path, VfsOperation op}) _policyTargetFor(
    String toolName,
    Map<String, dynamic> args,
  ) {
    return switch (toolName) {
      'fs_ls' => (path: args['path']?.toString() ?? '/', op: VfsOperation.list),
      'fs_glob' => (
        path: args['base_path']?.toString() ?? '/',
        op: VfsOperation.list,
      ),
      'fs_grep' => (
        path: args['base_path']?.toString() ?? '/',
        op: VfsOperation.read,
      ),
      'fs_read' => (path: args['path']?.toString() ?? '', op: VfsOperation.read),
      'fs_write' => (
        path: args['path']?.toString() ?? '',
        op: VfsOperation.write,
      ),
      'fs_edit' => (path: args['path']?.toString() ?? '', op: VfsOperation.edit),
      'fs_delete' => (
        path: args['path']?.toString() ?? '',
        op: VfsOperation.delete,
      ),
      _ => (path: '/', op: VfsOperation.read),
    };
  }

  /// Validates one `ask_user` call, persists the question through
  /// [questionSink] and remembers its id for [takePendingQuestionId].
  Future<String> _executeAskUser(Map<String, dynamic> args) async {
    final prompt = args['prompt']?.toString().trim() ?? '';
    if (prompt.isEmpty) {
      return _errorJson(VfsErrorCode.invalidPath, 'prompt is required.');
    }
    final kind = switch (args['kind']?.toString().trim().toLowerCase()) {
      'single_choice' || 'singlechoice' => PlanQuestionKind.singleChoice,
      'multi_choice' || 'multichoice' => PlanQuestionKind.multiChoice,
      _ => PlanQuestionKind.freeText,
    };
    final rawOptions = args['options'];
    final options = <String>[
      if (rawOptions is List)
        for (final o in rawOptions)
          if (o?.toString().trim().isNotEmpty ?? false) o.toString().trim(),
    ];
    if (kind != PlanQuestionKind.freeText) {
      if (options.length < 2 || options.length > 8) {
        return _errorJson(
          VfsErrorCode.invalidPath,
          'options must contain between 2 and 8 entries for '
          '${kind == PlanQuestionKind.singleChoice ? 'single_choice' : 'multi_choice'}.',
        );
      }
    }
    final sink = questionSink;
    if (sink == null) {
      return _errorJson(
        VfsErrorCode.unavailable,
        'ask_user is unavailable: no PlanQuestionSink is wired to this host.',
      );
    }
    try {
      final id = await sink(
        prompt: prompt,
        kind: kind,
        options: kind == PlanQuestionKind.freeText ? const [] : options,
        allowOther: args['allow_other'] != false,
      );
      _pendingQuestionId = id;
      return jsonEncode({
        'ok': true,
        'status': 'awaiting_user',
        'question_id': id,
        'kind': kind.name,
        'prompt': prompt,
      });
    } on VfsException catch (e) {
      return _errorJson(e.code, e.message);
    } catch (e) {
      return _errorJson(VfsErrorCode.unavailable, '$e');
    }
  }

  Future<String> _executeFsTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    final watch = Stopwatch()..start();
    try {
      switch (name) {
        case 'fs_ls':
          final path = args['path']?.toString() ?? '/';
          final depth = _optInt(args['depth']) ?? 1;
          final includeHidden = args['include_hidden'] == true;
          final res = await vfs.listDetailed(
            path,
            depth: depth,
            includeHidden: includeHidden,
          );
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            'path': path,
            'count': res.entries.length,
            'truncated': res.truncated,
            if (res.note != null) 'note': res.note,
            'entries': [for (final e in res.entries) e.toJson()],
            'duration_ms': watch.elapsedMilliseconds,
          });
        case 'fs_glob':
          final pattern = args['pattern']?.toString() ?? '';
          if (pattern.trim().isEmpty) {
            return _errorJson(VfsErrorCode.invalidPath, 'pattern is required.');
          }
          final basePath = args['base_path']?.toString();
          final res = await vfs.globDetailed(pattern, basePath: basePath);
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            'pattern': pattern,
            'count': res.entries.length,
            'truncated': res.truncated,
            if (res.omittedEntries > 0) 'omitted_entries': res.omittedEntries,
            if (res.note != null) 'note': res.note,
            'entries': [for (final e in res.entries) e.toJson()],
            'duration_ms': watch.elapsedMilliseconds,
          });
        case 'fs_read':
          final path = _requireArg(args, 'path');
          final res = await vfs.read(
            path,
            startLine: _optInt(args['start_line']),
            endLine: _optInt(args['end_line']),
            maxChars: (_optInt(args['max_chars']) ?? 32000).clamp(256, 128000),
          );
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            ...res.toJson(),
            'duration_ms': watch.elapsedMilliseconds,
          });
        case 'fs_write':
          final path = _requireArg(args, 'path');
          final content = args['content']?.toString();
          if (content == null) {
            return _errorJson(VfsErrorCode.invalidPath, 'content is required.', path: path);
          }
          final parsedWritePath = VfsPath.parse(path);
          String beforeContent = '';
          var existed = false;
          if (!vfs.accessLock.readOnly ||
              vfs.accessLock.isWriteAllowed(parsedWritePath)) {
            try {
              final existing = await vfs.read(path, maxChars: 256 * 1024);
              existed = true;
              if (!existing.isBinary && !existing.truncated) {
                beforeContent = existing.content;
              }
            } on VfsException catch (e) {
              if (e.code != VfsErrorCode.notFound &&
                  e.code != VfsErrorCode.fileTooLarge) {
                rethrow;
              }
            }
          }
          final entry = await vfs.write(path, content);
          final rawDiff = WorkspaceStore.buildCompactDiff(
            entry.path,
            beforeContent,
            content,
          );
          final clippedDiff = ContextTruncation.truncateText(
            rawDiff,
            maxChars: 8000,
          );
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            'written': true,
            'created': !existed,
            'path': entry.path,
            'entry': entry.toJson(),
            'diff': clippedDiff.text,
            'duration_ms': watch.elapsedMilliseconds,
          });
        case 'fs_edit':
          final path = _requireArg(args, 'path');
          final oldText = args['old_text']?.toString() ?? '';
          final newText = args['new_text']?.toString() ?? '';
          final replaceAll = args['replace_all'] == true;
          final res = await vfs.edit(
            path,
            oldText: oldText,
            newText: newText,
            replaceAll: replaceAll,
          );
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            ...res.toJson(),
            'duration_ms': watch.elapsedMilliseconds,
          });
        case 'fs_grep':
          final pattern = _requireArg(args, 'pattern');
          final res = await vfs.grepDetailed(
            pattern,
            basePath: args['base_path']?.toString(),
            globPattern: args['glob']?.toString(),
            maxMatches: (_optInt(args['max_matches']) ?? 100).clamp(1, 500),
          );
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            'pattern': pattern,
            'count': res.matches.length,
            'truncated': res.truncated,
            if (res.omittedMatches > 0) 'omitted_matches': res.omittedMatches,
            if (res.omittedBytes > 0) 'omitted_bytes': res.omittedBytes,
            'files_scanned': res.filesScanned,
            if (res.skippedLargeFiles > 0)
              'skipped_large_files': res.skippedLargeFiles,
            if (res.scanCapped) 'scan_capped': true,
            if (res.note != null) 'note': res.note,
            'matches': [for (final m in res.matches) m.toJson()],
            'duration_ms': watch.elapsedMilliseconds,
          });
        case 'fs_delete':
          final path = _requireArg(args, 'path');
          final deleted = await vfs.delete(path);
          watch.stop();
          return jsonEncode({
            'ok': true,
            'status': 'ok',
            'path': path,
            'deleted': deleted,
            'duration_ms': watch.elapsedMilliseconds,
          });
        default:
          return _errorJson(VfsErrorCode.invalidPath, 'Unknown VFS tool: $name');
      }
    } on VfsException catch (e) {
      return _errorJson(e.code, e.message, path: e.path);
    } catch (e) {
      return _errorJson(VfsErrorCode.unavailable, '$e');
    }
  }

  Future<String> _executeSandboxTool(
    AgentEndpoint? endpoint,
    String name,
    Map<String, dynamic> args,
    ToolExecutionContext? context,
  ) async {
    final sandbox = sandboxService;
    if (sandbox == null) {
      return _errorJson(VfsErrorCode.unavailable, 'SandboxService unavailable.');
    }
    final watch = Stopwatch()..start();
    final token = CodeSandboxCancellationToken();
    if (context?.isCancelled() == true) {
      return jsonEncode({
        'ok': false,
        'status': 'cancelled',
        'cancelled': true,
        'error': 'Cancelled by the user.',
        'duration_ms': 0,
      });
    }
    context?.onCancel(() => token.cancel());

    try {
      if (name == 'sandbox_exec') {
        final runtime = args['runtime']?.toString().trim() ?? 'js';
        final normRt = runtime.toLowerCase();
        final isLocalEval = normRt == 'js' || normRt == 'python' || normRt == 'py';
        if (vfs.accessLock.readOnly) {
          if (!isLocalEval || !vfs.accessLock.allowReadOnlySandboxEval) {
            return _errorJson(
              VfsErrorCode.policyBlocked,
              'Sandbox runtime "$runtime" is blocked while workspace is locked read-only.',
            );
          }
        }
        final script = args['script']?.toString() ?? '';
        if (script.trim().isEmpty) {
          return _errorJson(VfsErrorCode.invalidPath, 'script is required.');
        }
        final rawArgs = args['args'];
        final scriptArgs = rawArgs is Map
            ? Map<String, dynamic>.from(rawArgs)
            : const <String, dynamic>{};
        final res = await sandbox.exec(
          runtime: runtime,
          script: script,
          cwd: args['cwd']?.toString(),
          args: scriptArgs,
          node: args['node']?.toString(),
          companion: args['companion']?.toString(),
          project: args['project']?.toString(),
          timeoutSeconds: _optInt(args['timeout_seconds']) ?? 15,
          cancellationToken: token,
          readOnlyWorkspace: vfs.accessLock.readOnly,
        );
        watch.stop();
        return jsonEncode({
          'status': res['status'] ?? (res['ok'] == true ? 'ok' : 'error'),
          'duration_ms': res['duration_ms'] ?? watch.elapsedMilliseconds,
          ...res,
        });
      }

      if (name == 'sandbox_test_ui') {
        final rawSteps = args['steps'];
        final steps = rawSteps is List
            ? [
                for (final s in rawSteps)
                  if (s is Map) Map<String, dynamic>.from(s),
              ]
            : const <Map<String, dynamic>>[];
        final brightness =
            (args['theme']?.toString().trim().toLowerCase() == 'light')
            ? Brightness.light
            : Brightness.dark;
        final res = await sandbox.testUi(
          path: args['path']?.toString(),
          game: args['game']?.toString(),
          artifactName: args['artifact_name']?.toString(),
          html: args['html']?.toString(),
          steps: steps,
          evalJs: args['eval_js']?.toString(),
          viewport: PreviewViewportPreset.fromName(args['viewport']?.toString()),
          brightness: brightness,
          waitMs: _optInt(args['wait_ms']) ?? 700,
          returnScreenshot: args['return_screenshot'] != false,
          saveScreenshot:
              vfs.accessLock.readOnly ? false : (args['save_screenshot'] != false),
          screenshotName: args['screenshot_name']?.toString(),
          focus: args['focus']?.toString(),
          callerEndpoint: endpoint,
          cancellationToken: token,
        );
        if (res.imageAttachment != null) {
          context?.onAttachImage?.call(res.imageAttachment!);
        }
        watch.stop();
        final payload = res.toJson();
        return jsonEncode({
          ...payload,
          'duration_ms': payload['duration_ms'] ?? watch.elapsedMilliseconds,
        });
      }

      return _errorJson(VfsErrorCode.invalidPath, 'Unknown sandbox tool: $name');
    } on VfsException catch (e) {
      return _errorJson(e.code, e.message, path: e.path);
    } catch (e) {
      return _errorJson(VfsErrorCode.unavailable, '$e');
    }
  }

  static String _requireArg(Map<String, dynamic> args, String key) {
    final val = args[key]?.toString().trim() ?? '';
    if (val.isEmpty) {
      throw VfsException(VfsErrorCode.invalidPath, '$key is required.');
    }
    return val;
  }

  static int? _optInt(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static String _errorJson(VfsErrorCode code, String message, {String? path}) {
    final retryable = code == VfsErrorCode.mountDisconnected ||
        code == VfsErrorCode.unavailable;
    return jsonEncode({
      'ok': false,
      'status': code == VfsErrorCode.policyBlocked ? 'denied' : 'error',
      'error_code': code.name,
      'code': code.name,
      'error': message,
      'retryable': retryable,
      'path': ?path,
    });
  }
}