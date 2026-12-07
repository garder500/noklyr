import 'dart:convert';

import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_trace.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Wraps an underlying [ToolHost] with Cloudflare-style Code Mode
/// (`search_tools` + `execute_code`) when `endpoint.usesCodeMode` is true.
///
/// When `endpoint.usesCodeMode` is false (Classic mode, local on-device,
/// or gateway), every call delegates transparently to [inner].
class CodeModeToolHost implements ContextualToolHost {
  CodeModeToolHost({
    required this.inner,
    required this.sandbox,
    this.maxSubCalls = 25,
    this.timeout = const Duration(seconds: 30),
    this.maxOutputChars = 16384,
  });

  final ToolHost inner;
  final CodeSandbox sandbox;
  final int maxSubCalls;
  final Duration timeout;
  final int maxOutputChars;

  /// Outils supplémentaires exposés uniquement dans le SDK (`noklyr.fs.*`).
  /// `FileDrivenToolHost` y branche son jeu `fs_*` : le catalogue externe reste
  /// figé à [CodeModeCatalog.fixedTools] pour garder le prompt cache stable.
  List<HarnessToolDefinition> extraBindingTools = const [];

  /// Hôte propriétaire de [extraBindingTools] : les sous-appels Code Mode
  /// passent par lui, donc par `NoklyrVfs` (AUTO/CONFIRM/DENY + verrou Plan).
  ContextualToolHost? subCallHost;

  @override
  List<String> get issues => inner.issues;

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async {
    if (!endpoint.enableTools) return const [];
    if (!endpoint.usesCodeMode) return inner.catalog(endpoint);
    return CodeModeCatalog.fixedTools;
  }

  /// Bindings complets du SDK : catalogue interne + [extraBindingTools].
  Future<List<CodeModeToolBinding>> _bindingsFor(AgentEndpoint endpoint) async {
    final raw = await inner.catalog(endpoint);
    if (extraBindingTools.isEmpty) return CodeModeCatalog.buildBindings(raw);
    final known = {for (final t in raw) t.name};
    return CodeModeCatalog.buildBindings([
      ...raw,
      for (final t in extraBindingTools)
        if (!known.contains(t.name)) t,
    ]);
  }

  /// Bindings SDK effectifs (catalogue interne + [extraBindingTools]).
  /// Exposé pour vérifier la parité des modes (le SDK doit montrer `noklyr.fs.*`).
  Future<List<CodeModeToolBinding>> sdkBindings(AgentEndpoint endpoint) =>
      _bindingsFor(endpoint);

  /// Hôte à utiliser pour un sous-appel : [subCallHost] pour les outils qu'il
  /// possède (`fs_*`), sinon l'hôte local direct.
  ContextualToolHost? _delegateFor(HarnessToolDefinition tool) {
    final delegate = subCallHost;
    if (delegate == null) return null;
    return extraBindingTools.any((t) => t.name == tool.name) ? delegate : null;
  }

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async {
    if (!endpoint.enableTools || !endpoint.usesCodeMode) return null;
    final bindings = await _bindingsFor(endpoint);
    return CodeModeCatalog.buildSystemPromptSuffix(bindings);
  }

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    if (!endpoint.enableTools) return EffectiveToolDecision.deny;
    if (!endpoint.usesCodeMode) {
      return inner.decide(endpoint, tool, arguments);
    }
    if (tool.name == CodeModeCatalog.searchToolName) {
      return EffectiveToolDecision.allow;
    }
    if (tool.name == CodeModeCatalog.executeToolName) {
      // In `Ask` mode, confirm the full script before starting; in `Policy`
      // mode, individual sub-calls trigger live approval cards as needed.
      return endpoint.executionMode == AgentExecutionMode.ask
          ? EffectiveToolDecision.confirm
          : EffectiveToolDecision.allow;
    }
    return inner.decide(endpoint, tool, arguments);
  }

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) =>
      inner.execute(tool, arguments);

  Future<String> _executeInner(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) => inner is LocalToolsHost
      ? (inner as LocalToolsHost).executeForEndpoint(endpoint, tool, arguments)
      : inner.execute(tool, arguments);

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) async {
    if (!endpoint.usesCodeMode) {
      return _executeInner(endpoint, tool, arguments);
    }
    if (tool.name == CodeModeCatalog.searchToolName) {
      return _executeSearch(endpoint, arguments);
    }
    if (tool.name == CodeModeCatalog.executeToolName) {
      return _executeCode(endpoint, arguments, context);
    }
    return _executeInner(endpoint, tool, arguments);
  }

  Future<String> _executeSearch(
    AgentEndpoint endpoint,
    Map<String, dynamic> arguments,
  ) async {
    final bindings = await _bindingsFor(endpoint);
    final query = arguments['query']?.toString();
    final namespace = arguments['namespace']?.toString();
    final limit = int.tryParse(arguments['limit']?.toString() ?? '') ?? 12;
    return CodeModeCatalog.search(
      bindings,
      query: query,
      namespace: namespace,
      limit: limit,
      mcpIssues: inner.issues,
    );
  }

  Future<String> _executeCode(
    AgentEndpoint endpoint,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) async {
    final code = arguments['code']?.toString() ?? '';
    if (code.trim().isEmpty) {
      return jsonEncode({
        'ok': false,
        'error': 'Missing non-empty "code" string.',
      });
    }

    final bindings = await _bindingsFor(endpoint);
    final byRawName = {for (final b in bindings) b.rawTool.name: b};
    final prelude = CodeModeCatalog.buildSdkPreludeJs(bindings);

    final traceCalls = <CodeSubCallTrace>[];
    final totalWatch = Stopwatch()..start();

    Future<void> emitTrace(String status, {int? durationMs}) =>
        context.onProgressUpdate(
          CodeRunTrace(
            status: status,
            durationMs: durationMs,
            calls: List<CodeSubCallTrace>.unmodifiable(traceCalls),
          ).toJsonString(),
        );

    await emitTrace('running');

    final token = CodeSandboxCancellationToken();
    final timer = PausableExecutionTimer(
      timeout,
      () => token.cancel(timedOut: true),
    );
    context.onCancel(() {
      timer.cancel();
      token.cancel();
    });
    if (context.isCancelled()) {
      timer.cancel();
      token.cancel();
    }
    timer.start();

    Future<String> onToolCall(
      String rawName,
      Map<String, dynamic> subArgs,
    ) async {
      if (context.isCancelled() || token.isCancelled) {
        throw Exception('Cancelled by the user.');
      }
      if (traceCalls.length >= maxSubCalls) {
        throw Exception('Exceeded max sub-calls per script ($maxSubCalls).');
      }
      if (rawName == 'invoke_script' &&
          subArgs['runtime']?.toString().toLowerCase() == 'js') {
        throw Exception(
          'invoke_script(runtime="js") is disabled in Code Mode. Write JavaScript directly inside execute_code.',
        );
      }

      final binding = byRawName[rawName];
      if (binding == null) {
        throw Exception('Unknown or disabled tool: $rawName');
      }

      final subTool = binding.rawTool;
      final target = subArgs['node']?.toString() ??
          subArgs['bucket']?.toString() ??
          subArgs['repo']?.toString() ??
          subArgs['connector']?.toString();

      final callIndex = traceCalls.length;
      traceCalls.add(
        CodeSubCallTrace(
          sdk: binding.sdkPath,
          raw: rawName,
          target: target,
          status: CodeSubCallStatus.running,
        ),
      );
      await emitTrace('running');
      final callWatch = Stopwatch()..start();

      // If the user already approved the whole script (`Ask` mode), evaluate
      // sub-calls under `Auto` so explicit `DENY` rules still block.
      final policyEndpoint = context.alreadyApprovedByUser
          ? endpoint.copyWith(executionMode: AgentExecutionMode.auto)
          : endpoint;
      final delegate = _delegateFor(subTool);
      final decision = await (delegate ?? inner).decide(
        policyEndpoint,
        subTool,
        subArgs,
      );

      switch (decision) {
        case EffectiveToolDecision.deny:
          traceCalls[callIndex] = traceCalls[callIndex].copyWith(
            status: CodeSubCallStatus.denied,
            durationMs: callWatch.elapsedMilliseconds,
          );
          await emitTrace('running');
          throw Exception(
            'Permission denied by Noklyr policy (DENY) for ${binding.sdkPath}.',
          );
        case EffectiveToolDecision.confirm:
          traceCalls[callIndex] = traceCalls[callIndex].copyWith(
            status: CodeSubCallStatus.confirm,
          );
          await emitTrace('running');
          var approved = false;
          timer.pause();
          try {
            approved = await context.requestApproval(
              toolName: subTool.name,
              inputJson: jsonEncode(subArgs),
              target: target,
            );
          } finally {
            timer.resume();
          }
          if (context.isCancelled() || token.isCancelled) {
            traceCalls[callIndex] = traceCalls[callIndex].copyWith(
              status: CodeSubCallStatus.denied,
              durationMs: callWatch.elapsedMilliseconds,
            );
            await emitTrace('running');
            throw Exception('Cancelled by the user.');
          }
          if (!approved) {
            traceCalls[callIndex] = traceCalls[callIndex].copyWith(
              status: CodeSubCallStatus.denied,
              durationMs: callWatch.elapsedMilliseconds,
            );
            await emitTrace('running');
            throw Exception('User denied execution of ${binding.sdkPath}.');
          }
          traceCalls[callIndex] = traceCalls[callIndex].copyWith(
            status: CodeSubCallStatus.running,
          );
          await emitTrace('running');
        case EffectiveToolDecision.allow:
          break;
      }

      try {
        final output = delegate == null
            ? await _executeInner(endpoint, subTool, subArgs)
            : await delegate.executeWithContext(
                endpoint,
                subTool,
                subArgs,
                context,
              );
        traceCalls[callIndex] = traceCalls[callIndex].copyWith(
          status: CodeSubCallStatus.ok,
          durationMs: callWatch.elapsedMilliseconds,
        );
        await emitTrace('running');
        return output;
      } catch (e) {
        traceCalls[callIndex] = traceCalls[callIndex].copyWith(
          status: CodeSubCallStatus.error,
          durationMs: callWatch.elapsedMilliseconds,
        );
        await emitTrace('running');
        rethrow;
      }
    }

    late final CodeSandboxResult sandboxRes;
    try {
      sandboxRes = await sandbox.execute(
        sdkPreludeJs: prelude,
        code: code,
        onToolCall: onToolCall,
        timeout: timeout,
        cancellationToken: token,
      );
    } finally {
      timer.cancel();
    }

    final elapsedMs = totalWatch.elapsedMilliseconds;
    final finalStatus = (sandboxRes.cancelled || context.isCancelled())
        ? 'cancelled'
        : (sandboxRes.ok ? 'done' : 'error');
    await emitTrace(finalStatus, durationMs: elapsedMs);

    final cleanedLogs = [
      for (final line in sandboxRes.logs)
        if (ToolResultFormatter.cleanPlainText(line).isNotEmpty)
          ToolResultFormatter.cleanPlainText(line),
    ];

    final payload = <String, dynamic>{
      'ok': sandboxRes.ok,
      if (sandboxRes.ok) 'result': sandboxRes.result,
      if (cleanedLogs.isNotEmpty) 'logs': cleanedLogs,
      if (!sandboxRes.ok) 'error': sandboxRes.error ?? 'Execution failed.',
      'calls': traceCalls.length,
      'duration_ms': elapsedMs,
    };
    final encoded = jsonEncode(payload);
    if (encoded.length <= maxOutputChars) return encoded;
    return jsonEncode({
      'ok': sandboxRes.ok,
      'truncated': true,
      'note':
          'Output exceeded $maxOutputChars chars; filter or aggregate data in JavaScript before returning.',
      'preview': ToolResultFormatter.headTailTruncate(
        encoded,
        maxOutputChars - 512,
      ),
      'calls': traceCalls.length,
      'duration_ms': elapsedMs,
    });
  }
}
