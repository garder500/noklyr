import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_trace.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Real Node.js-backed [CodeSandbox] for exercising the exact JS prelude,
/// async Promise bridge, auto-JSON parsing, console capture, and cancellation.
class NodeTestCodeSandbox implements CodeSandbox {
  static const _runnerJs = r'''
const readline = require('readline');
const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
const pending = new Map();
let seq = 0;
let started = false;

const __netErr = () => {
  throw new Error('Direct network access is disabled in Code Mode.');
};
globalThis.fetch = async () => __netErr();

const logs = [];
const fmt = (v) => (typeof v === 'string' ? v : (() => { try { return JSON.stringify(v); } catch { return String(v); } })());
console.log = (...a) => logs.push(a.map(fmt).join(' '));
console.warn = (...a) => logs.push('[warn] ' + a.map(fmt).join(' '));
console.error = (...a) => logs.push('[error] ' + a.map(fmt).join(' '));

globalThis.__noklyrCall = (toolName, args) => new Promise((resolve, reject) => {
  const id = 'r_' + (++seq);
  pending.set(id, { resolve, reject });
  process.stdout.write(JSON.stringify({ type: 'call', id, toolName: String(toolName), args: args || {} }) + '\n');
});

rl.on('line', async (line) => {
  if (!line.trim()) return;
  let msg;
  try { msg = JSON.parse(line); } catch { return; }
  if (!started && msg.type === 'start') {
    started = true;
    try {
      new Function(msg.sdkPreludeJs)();
      const fn = new Function('return (async () => {\n' + msg.code + '\n})();');
      const out = await fn();
      process.stdout.write(JSON.stringify({ type: 'done', ok: true, result: out === undefined ? null : out, logs }) + '\n');
    } catch (err) {
      process.stdout.write(JSON.stringify({ type: 'done', ok: false, error: err && err.stack ? String(err.stack) : String(err), logs }) + '\n');
    }
    process.exit(0);
  } else if (msg.type === 'reply') {
    const entry = pending.get(msg.id);
    if (!entry) return;
    pending.delete(msg.id);
    if (msg.ok) entry.resolve(msg.payload);
    else entry.reject(new Error(String(msg.payload)));
  }
});
''';

  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    final proc = await Process.start('node', ['-e', _runnerJs]);
    final completer = Completer<CodeSandboxResult>();

    final effectiveToken = cancellationToken ?? CodeSandboxCancellationToken();
    Timer? fallbackTimer;
    if (cancellationToken == null) {
      fallbackTimer = Timer(timeout, () => effectiveToken.cancel(timedOut: true));
    }

    void onCancel() {
      proc.kill();
      if (!completer.isCompleted) {
        completer.complete(
          CodeSandboxResult(
            ok: false,
            cancelled: !effectiveToken.isTimedOut,
            timedOut: effectiveToken.isTimedOut,
            error: effectiveToken.isTimedOut
                ? 'Code execution timed out after ${timeout.inSeconds}s.'
                : 'Cancelled by the user.',
          ),
        );
      }
    }

    effectiveToken.addListener(onCancel);

    final sub = proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) async {
      if (line.trim().isEmpty) return;
      Map<String, dynamic>? msg;
      try {
        final d = jsonDecode(line);
        if (d is Map<String, dynamic>) msg = d;
      } catch (_) {}
      if (msg == null) return;

      if (msg['type'] == 'call') {
        final id = msg['id']?.toString() ?? '';
        final toolName = msg['toolName']?.toString() ?? '';
        final rawArgs = msg['args'];
        final args = rawArgs is Map<String, dynamic>
            ? rawArgs
            : const <String, dynamic>{};
        try {
          final res = await onToolCall(toolName, args);
          if (!effectiveToken.isCancelled) {
            proc.stdin.writeln(
              jsonEncode({'type': 'reply', 'id': id, 'ok': true, 'payload': res}),
            );
          }
        } catch (e) {
          if (!effectiveToken.isCancelled) {
            proc.stdin.writeln(
              jsonEncode({
                'type': 'reply',
                'id': id,
                'ok': false,
                'payload': e.toString(),
              }),
            );
          }
        }
      } else if (msg['type'] == 'done') {
        if (!completer.isCompleted) {
          final rawLogs = msg['logs'];
          final logs = rawLogs is List
              ? [for (final l in rawLogs) l.toString()]
              : const <String>[];
          completer.complete(
            CodeSandboxResult(
              ok: msg['ok'] == true,
              result: msg['result'],
              logs: logs,
              error: msg['error']?.toString(),
            ),
          );
        }
      }
    });

    proc.stdin.writeln(
      jsonEncode({
        'type': 'start',
        'sdkPreludeJs': sdkPreludeJs,
        'code': code,
      }),
    );

    unawaited(
      proc.exitCode.then((code) {
        if (!completer.isCompleted) {
          completer.complete(
            CodeSandboxResult(ok: false, error: 'Node exited with $code'),
          );
        }
      }),
    );

    try {
      return await completer.future;
    } finally {
      fallbackTimer?.cancel();
      effectiveToken.removeListener(onCancel);
      await sub.cancel();
      try {
        await proc.stdin.close();
      } catch (_) {}
      proc.kill();
    }
  }
}

class _ScriptedModels implements ModelGateway {
  _ScriptedModels(this.scripts);

  final List<Stream<AgentStreamEvent> Function()> scripts;
  final List<List<AgentMessage>> histories = [];
  final List<List<HarnessToolDefinition>> passedTools = [];
  final List<String?> passedSuffixes = [];

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    histories.add(history);
    passedTools.add(tools);
    passedSuffixes.add(systemPromptSuffix);
    if (histories.length > scripts.length) {
      return Stream.value(const AgentErrorEvent('no more scripts'));
    }
    return scripts[histories.length - 1]();
  }

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      'summary';

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      '{}';
}

class _MockToolHost implements ToolHost {
  _MockToolHost({
    required this.tools,
    required this.decisions,
    required this.outputs,
  });

  final List<HarnessToolDefinition> tools;
  final Map<String, EffectiveToolDecision> decisions;
  final Map<String, String Function(Map<String, dynamic>)> outputs;
  final List<(String, Map<String, dynamic>)> executed = [];

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      tools;

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    final base = decisions[tool.name] ?? EffectiveToolDecision.confirm;
    if (base == EffectiveToolDecision.deny) return EffectiveToolDecision.deny;
    return switch (endpoint.executionMode) {
      AgentExecutionMode.ask => EffectiveToolDecision.confirm,
      AgentExecutionMode.auto => EffectiveToolDecision.allow,
      AgentExecutionMode.policy => base,
    };
  }

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    executed.add((tool.name, arguments));
    final fn = outputs[tool.name];
    return fn != null ? fn(arguments) : 'ok:${tool.name}';
  }

  @override
  List<String> get issues => const [];
}

Future<RunOutcome> _runAll(Stream<RunEvent> s) async {
  RunOutcome? out;
  await for (final e in s) {
    if (e is RunFinished) out = e.outcome;
  }
  return out!;
}

void main() {
  group('CodeModeCatalog', () {
    final sampleTools = <HarnessToolDefinition>[
      const HarnessToolDefinition(
        name: 'noklyr_list_nodes',
        description: 'List SSH nodes.',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.localSsh,
      ),
      const HarnessToolDefinition(
        name: 'noklyr_ssh_exec_readonly',
        description: 'Run read-only SSH command.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'node': {'type': 'string'},
            'command': {'type': 'string'},
          },
          'required': ['node', 'command'],
        },
        source: HarnessToolSource.localSsh,
      ),
      const HarnessToolDefinition(
        name: 'invoke_script',
        description: 'Invoke js/sh/ssh script.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'runtime': {
              'type': 'string',
              'enum': ['js', 'sh', 'ssh'],
            },
            'script': {'type': 'string'},
          },
          'required': ['runtime', 'script'],
        },
        source: HarnessToolSource.dynamicScript,
      ),
      const HarnessToolDefinition(
        name: 'check_docker_ps',
        description: '[Dynamic SSH Tool] Check docker containers',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.dynamicScript,
      ),
      const HarnessToolDefinition(
        name: 'mcp__github__list_issues',
        description: '[MCP GitHub] List repository issues',
        inputSchema: {
          'type': 'object',
          'properties': {
            'repo': {'type': 'string'},
          },
          'required': ['repo'],
        },
        source: HarnessToolSource.externalMcp,
        mcpServerId: 's1',
        remoteToolName: 'list_issues',
      ),
    ];

    test('exposes fixed 2-tool catalog in alphabetical order', () {
      expect(
        CodeModeCatalog.fixedTools.map((t) => t.name).toList(),
        ['execute_code', 'search_tools'],
      );
    });

    test('maps built-in, custom dynamic, and MCP tools and strips js from invoke_script', () {
      final bindings = CodeModeCatalog.buildBindings(sampleTools);
      final paths = [for (final b in bindings) b.sdkPath];
      expect(paths, containsAll([
        'noklyr.ssh.listNodes',
        'noklyr.ssh.execReadonly',
        'noklyr.scripts.invoke',
        'noklyr.custom.checkDockerPs',
        'mcp.github.listIssues',
      ]));

      final invokeBinding =
          bindings.firstWhere((b) => b.rawTool.name == 'invoke_script');
      final runtimeProp =
          (invokeBinding.effectiveSchema['properties'] as Map)['runtime'] as Map;
      expect(runtimeProp['enum'], ['sh', 'ssh']);

      final sig = CodeModeCatalog.renderTsSignature(
        bindings.firstWhere((b) => b.rawTool.name == 'noklyr_ssh_exec_readonly'),
      );
      expect(sig, contains('noklyr.ssh.execReadonly(args: { node: string; command: string }): Promise<any>'));
    });

    test('search filters by namespace and BM25 query and builds compact index', () {
      final bindings = CodeModeCatalog.buildBindings(sampleTools);
      final sshOut = CodeModeCatalog.search(bindings, namespace: 'noklyr.ssh');
      expect(sshOut, contains('noklyr.ssh.listNodes'));
      expect(sshOut, contains('noklyr.ssh.execReadonly'));
      expect(sshOut, isNot(contains('mcp.github.listIssues')));

      final ghOut = CodeModeCatalog.search(bindings, query: 'github issues');
      expect(ghOut, contains('mcp.github.listIssues'));

      final suffix = CodeModeCatalog.buildSystemPromptSuffix(bindings);
      expect(suffix, contains('[CODE MODE]'));
      expect(suffix, contains('- noklyr.ssh (2 tools)'));
      expect(suffix, contains('- mcp.github (1 tool)'));
    });
  });

  group('PausableExecutionTimer', () {
    test('supports re-entrant pause/resume without expiring while paused', () async {
      var fired = false;
      final timer = PausableExecutionTimer(
        const Duration(milliseconds: 90),
        () => fired = true,
      );
      timer.start();
      await Future<void>.delayed(const Duration(milliseconds: 25));

      timer.pause();
      timer.pause(); // nested second concurrent approval
      expect(timer.isPaused, isTrue);

      // Sleep longer than remaining budget while paused.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(fired, isFalse);

      timer.resume(); // still paused at depth 1
      expect(timer.isPaused, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fired, isFalse);

      timer.resume(); // depth 0 -> resumes remaining ~65ms
      expect(timer.isPaused, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(fired, isTrue);
    });
  });

  group('HarnessEngine + CodeModeToolHost end-to-end (Node sandbox)', () {
    late NoklyrDatabase db;
    late AgentRepository repo;
    late AgentEndpoint ep;
    late String convId;

    final tools = <HarnessToolDefinition>[
      const HarnessToolDefinition(
        name: 'noklyr_list_nodes',
        description: 'List nodes',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.localSsh,
      ),
      const HarnessToolDefinition(
        name: 'noklyr_ssh_exec_readonly',
        description: 'Readonly exec',
        inputSchema: {
          'type': 'object',
          'properties': {
            'node': {'type': 'string'},
            'command': {'type': 'string'},
          },
        },
        source: HarnessToolSource.localSsh,
      ),
      const HarnessToolDefinition(
        name: 'noklyr_ssh_exec',
        description: 'Mutating exec',
        inputSchema: {
          'type': 'object',
          'properties': {
            'node': {'type': 'string'},
            'command': {'type': 'string'},
          },
        },
        source: HarnessToolSource.localSsh,
      ),
      const HarnessToolDefinition(
        name: 'noklyr_s3_delete',
        description: 'Delete S3 object',
        inputSchema: {
          'type': 'object',
          'properties': {
            'bucket': {'type': 'string'},
            'key': {'type': 'string'},
          },
        },
        source: HarnessToolSource.localS3,
      ),
      const HarnessToolDefinition(
        name: 'invoke_script',
        description: 'Invoke script',
        inputSchema: {
          'type': 'object',
          'properties': {
            'runtime': {'type': 'string', 'enum': ['js', 'sh', 'ssh']},
            'script': {'type': 'string'},
          },
        },
        source: HarnessToolSource.dynamicScript,
      ),
    ];

    setUp(() async {
      db = NoklyrDatabase.memory();
      repo = AgentRepository(database: db);
      ep = await repo.createEndpoint(
        label: 'CodeAssistant',
        baseUrl: 'https://api.example.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        toolCallingMode: ToolCallingMode.code,
        maxSteps: 6,
      );
      convId = (await repo.createConversation(endpointId: ep.id, title: 't')).id;
    });

    tearDown(() => db.close());

    test('chains tools, auto-parses JSON, rejects invoke_script(js), and records trace', () async {
      final inner = _MockToolHost(
        tools: tools,
        decisions: {
          'noklyr_list_nodes': EffectiveToolDecision.allow,
          'noklyr_ssh_exec_readonly': EffectiveToolDecision.allow,
          'noklyr_ssh_exec': EffectiveToolDecision.confirm,
          'noklyr_s3_delete': EffectiveToolDecision.deny,
          'invoke_script': EffectiveToolDecision.confirm,
        },
        outputs: {
          'noklyr_list_nodes': (_) => jsonEncode([
                {'label': 'vps-a', 'up': true},
                {'label': 'vps-b', 'up': false},
              ]),
          'noklyr_ssh_exec_readonly': (args) => 'up 12 days on ${args['node']}',
        },
      );
      final host = CodeModeToolHost(inner: inner, sandbox: NodeTestCodeSandbox());

      const jsScript = '''
const nodes = await noklyr.ssh.listNodes();
const upNodes = nodes.filter(n => n.up);
const uptime = await noklyr.ssh.execReadonly({ node: upNodes[0].label, command: "uptime" });
let jsRejected = false;
try {
  await noklyr.scripts.invoke({ runtime: "js", script: "return 1;" });
} catch (e) {
  jsRejected = String(e).includes("disabled in Code Mode");
}
console.log("checked", upNodes.length);
return { node: upNodes[0].label, uptime, jsRejected };
''';

      final models = _ScriptedModels([
        () => Stream.fromIterable([
              AgentToolCallEvent(
                toolCallId: 'c1',
                name: 'execute_code',
                input: jsonEncode({'code': jsScript}),
              ),
              const AgentDoneEvent(stopReason: 'tool_use'),
            ]),
        () => Stream.fromIterable([
              const AgentTextDeltaEvent('vps-a is up 12 days.'),
              const AgentDoneEvent(stopReason: 'end_turn'),
            ]),
      ]);

      final engine = HarnessEngine(repository: repo, tools: host, models: models);
      expect(
        await _runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'check')),
        RunOutcome.completed,
      );

      // Fixed 2-tool catalog + system prompt suffix passed to model.
      expect(models.passedTools.first.map((t) => t.name), ['execute_code', 'search_tools']);
      expect(models.passedSuffixes.first, contains('[CODE MODE]'));

      // Sub-calls ran cleanly.
      expect(inner.executed.map((e) => e.$1), [
        'noklyr_list_nodes',
        'noklyr_ssh_exec_readonly',
      ]);

      final rows = await repo.listMessages(convId);
      final toolRow = rows.firstWhere((m) => m.role == AgentMessageRole.tool);
      final trace = CodeRunTrace.tryParse(toolRow.content)!;
      expect(trace.status, 'done');
      expect(trace.calls.map((c) => c.sdk), [
        'noklyr.ssh.listNodes',
        'noklyr.ssh.execReadonly',
      ]);
      expect(trace.calls.every((c) => c.status == CodeSubCallStatus.ok), isTrue);

      final out = jsonDecode(toolRow.toolOutput!) as Map<String, dynamic>;
      expect(out['ok'], isTrue);
      expect(out['logs'], ['checked 1']);
      expect(out['result'], {
        'node': 'vps-a',
        'uptime': 'up 12 days on vps-a',
        'jsRejected': true,
      });
    });

    test('Policy mode: live CONFIRM pauses Promise.all concurrently, DENY rejects inside JS', () async {
      final inner = _MockToolHost(
        tools: tools,
        decisions: {
          'noklyr_list_nodes': EffectiveToolDecision.allow,
          'noklyr_ssh_exec_readonly': EffectiveToolDecision.allow,
          'noklyr_ssh_exec': EffectiveToolDecision.confirm,
          'noklyr_s3_delete': EffectiveToolDecision.deny,
          'invoke_script': EffectiveToolDecision.confirm,
        },
        outputs: {
          'noklyr_ssh_exec': (args) => 'restarted:${args['node']}:${args['command']}',
        },
      );
      final host = CodeModeToolHost(inner: inner, sandbox: NodeTestCodeSandbox());

      const jsScript = '''
let deniedMsg = "";
try {
  await noklyr.s3.delete({ bucket: "prod", key: "db.bak" });
} catch (e) {
  deniedMsg = String(e);
}
const settled = await Promise.allSettled([
  noklyr.ssh.exec({ node: "vps-1", command: "systemctl restart nginx" }),
  noklyr.ssh.exec({ node: "vps-2", command: "rm -rf /tmp/x" }),
]);
return {
  denied: deniedMsg.includes("DENY"),
  r1: settled[0],
  r2: settled[1],
};
''';

      final models = _ScriptedModels([
        () => Stream.fromIterable([
              AgentToolCallEvent(
                toolCallId: 'c1',
                name: 'execute_code',
                input: jsonEncode({'code': jsScript}),
              ),
              const AgentDoneEvent(stopReason: 'tool_use'),
            ]),
        () => Stream.fromIterable([
              const AgentTextDeltaEvent('Handled approvals.'),
              const AgentDoneEvent(stopReason: 'end_turn'),
            ]),
      ]);

      final engine = HarnessEngine(repository: repo, tools: host, models: models);
      final events = <RunEvent>[];
      final pendingCards = <AgentMessage>[];
      final bothCardsSeen = Completer<void>();

      final sub = engine
          .start(endpoint: ep, conversationId: convId, prompt: 'run')
          .listen((e) {
        events.add(e);
        if (e is RunMessage &&
            e.message.role == AgentMessageRole.approval &&
            e.message.approvalStatus == ApprovalStatus.pending) {
          if (!pendingCards.any((c) => c.id == e.message.id)) {
            pendingCards.add(e.message);
            if (pendingCards.length == 2 && !bothCardsSeen.isCompleted) {
              bothCardsSeen.complete();
            }
          }
        }
      });

      await bothCardsSeen.future.timeout(const Duration(seconds: 5));
      expect(pendingCards, hasLength(2));
      expect(pendingCards.every((c) => c.toolCallId == null), isTrue);
      expect(pendingCards.every((c) => c.approvalId!.startsWith('live_')), isTrue);

      final vps1Card =
          pendingCards.firstWhere((c) => c.toolTarget == 'vps-1');
      final vps2Card =
          pendingCards.firstWhere((c) => c.toolTarget == 'vps-2');

      expect(
        await engine.resolveLiveApproval(vps1Card.id, approved: true),
        isTrue,
      );
      expect(
        await engine.resolveLiveApproval(vps2Card.id, approved: false),
        isTrue,
      );

      await sub.asFuture<void>().timeout(const Duration(seconds: 5));
      await sub.cancel();

      expect((events.last as RunFinished).outcome, RunOutcome.completed);
      expect(inner.executed.map((e) => e.$2['node']), ['vps-1']);

      final rows = await repo.listMessages(convId);
      final toolRow = rows.firstWhere((m) => m.role == AgentMessageRole.tool);
      final out = jsonDecode(toolRow.toolOutput!) as Map<String, dynamic>;
      expect(out['ok'], isTrue);
      final res = out['result'] as Map<String, dynamic>;
      expect(res['denied'], isTrue);
      expect((res['r1'] as Map)['status'], 'fulfilled');
      expect((res['r1'] as Map)['value'], 'restarted:vps-1:systemctl restart nginx');
      expect((res['r2'] as Map)['status'], 'rejected');
    });

    test('Ask mode: confirms full script before running while DENY still blocks inside', () async {
      final askEp = ep.copyWith(executionMode: AgentExecutionMode.ask);
      await repo.updateEndpoint(askEp);

      final inner = _MockToolHost(
        tools: tools,
        decisions: {
          'noklyr_ssh_exec': EffectiveToolDecision.confirm,
          'noklyr_s3_delete': EffectiveToolDecision.deny,
        },
        outputs: {'noklyr_ssh_exec': (_) => 'ran'},
      );
      final host = CodeModeToolHost(inner: inner, sandbox: NodeTestCodeSandbox());

      const jsScript = '''
let blocked = false;
try {
  await noklyr.s3.delete({ bucket: "b", key: "k" });
} catch (e) {
  blocked = String(e).includes("DENY");
}
const execRes = await noklyr.ssh.exec({ node: "n1", command: "ls" });
return { blocked, execRes };
''';

      final models = _ScriptedModels([
        () => Stream.fromIterable([
              AgentToolCallEvent(
                toolCallId: 'c1',
                name: 'execute_code',
                input: jsonEncode({'code': jsScript}),
              ),
              const AgentDoneEvent(stopReason: 'tool_use'),
            ]),
        () => Stream.fromIterable([
              const AgentTextDeltaEvent('Done.'),
              const AgentDoneEvent(stopReason: 'end_turn'),
            ]),
      ]);

      final engine = HarnessEngine(repository: repo, tools: host, models: models);
      expect(
        await _runAll(engine.start(endpoint: askEp, conversationId: convId, prompt: 'go')),
        RunOutcome.awaitingApproval,
      );
      expect(inner.executed, isEmpty);

      final card = (await repo.listMessages(convId))
          .singleWhere((m) => m.role == AgentMessageRole.approval);
      expect(card.toolName, 'execute_code');

      expect(
        await _runAll(engine.resume(
          endpoint: askEp,
          conversationId: convId,
          approvalMessageId: card.id,
          approved: true,
        )),
        RunOutcome.completed,
      );

      final toolRow = (await repo.listMessages(convId))
          .firstWhere((m) => m.role == AgentMessageRole.tool);
      final out = jsonDecode(toolRow.toolOutput!) as Map<String, dynamic>;
      expect(out['result'], {'blocked': true, 'execRes': 'ran'});
    });

    test('Stop during pending live approval cancels sandbox and ends stopped', () async {
      final inner = _MockToolHost(
        tools: tools,
        decisions: {'noklyr_ssh_exec': EffectiveToolDecision.confirm},
        outputs: {},
      );
      final host = CodeModeToolHost(inner: inner, sandbox: NodeTestCodeSandbox());

      final models = _ScriptedModels([
        () => Stream.fromIterable([
              AgentToolCallEvent(
                toolCallId: 'c1',
                name: 'execute_code',
                input: jsonEncode({
                  'code': 'return await noklyr.ssh.exec({ node: "v1", command: "id" });',
                }),
              ),
              const AgentDoneEvent(stopReason: 'tool_use'),
            ]),
      ]);

      final engine = HarnessEngine(repository: repo, tools: host, models: models);
      final cardSeen = Completer<void>();
      final events = <RunEvent>[];

      final sub = engine
          .start(endpoint: ep, conversationId: convId, prompt: 'go')
          .listen((e) {
        events.add(e);
        if (e is RunMessage &&
            e.message.role == AgentMessageRole.approval &&
            !cardSeen.isCompleted) {
          cardSeen.complete();
        }
      });

      await cardSeen.future.timeout(const Duration(seconds: 5));
      await engine.stop();
      await sub.asFuture<void>().timeout(const Duration(seconds: 5));
      await sub.cancel();

      expect((events.last as RunFinished).outcome, RunOutcome.stopped);
      expect(models.histories, hasLength(1));
      final card = (await repo.listMessages(convId))
          .singleWhere((m) => m.role == AgentMessageRole.approval);
      expect(card.approvalStatus, ApprovalStatus.denied);
    });

    test('max_tokens / length truncation guard does NOT execute partial execute_code', () async {
      // 1) Verify Anthropic SSE emits incomplete tool_use + stopReason on max_tokens
      final anthClient = MockClient.streaming((req, b) async {
        const sse = '''
data: {"type":"message_start","message":{"usage":{"input_tokens":10,"output_tokens":1}}}

data: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"tu_1","name":"execute_code"}}

data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\\"code\\":\\"const x ="}}

data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"},"usage":{"output_tokens":50}}

data: {"type":"message_stop"}

''';
        return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
      });

      final anthEvents = await AgentClientService(httpClient: anthClient)
          .streamAnthropic(endpoint: ep, history: const [])
          .toList();
      expect(anthEvents.whereType<AgentToolCallEvent>().single.name, 'execute_code');
      expect(anthEvents.whereType<AgentDoneEvent>().single.stopReason, 'max_tokens');

      // 2) Verify OpenAI SSE preserves finish_reason: "length"
      final oaiClient = MockClient.streaming((req, b) async {
        const sse = '''
data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"c_len","function":{"name":"execute_code","arguments":"{\\"code\\":\\"broken"}}]},"finish_reason":null}]}

data: {"choices":[{"index":0,"delta":{},"finish_reason":"length"}]}

data: [DONE]

''';
        return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
      });
      final oaiEvents = await AgentClientService(httpClient: oaiClient)
          .streamOpenAiCompatible(
            endpoint: ep.copyWith(kind: AgentBackendKind.openAiCompatible),
            history: const [],
          )
          .toList();
      expect(oaiEvents.whereType<AgentDoneEvent>().single.stopReason, 'length');

      // 3) Verify HarnessEngine refuses to execute truncated call and retries cleanly
      final inner = _MockToolHost(tools: tools, decisions: {}, outputs: {});
      final host = CodeModeToolHost(inner: inner, sandbox: NodeTestCodeSandbox());
      final models = _ScriptedModels([
        () => Stream.fromIterable(const [
              AgentToolCallEvent(
                toolCallId: 'trunc_1',
                name: 'execute_code',
                input: '{"code":"const x =',
              ),
              AgentDoneEvent(stopReason: 'max_tokens'),
            ]),
        () => Stream.fromIterable(const [
              AgentTextDeltaEvent('Retried cleanly.'),
              AgentDoneEvent(stopReason: 'end_turn'),
            ]),
      ]);

      final engine = HarnessEngine(repository: repo, tools: host, models: models);
      expect(
        await _runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go')),
        RunOutcome.completed,
      );
      expect(inner.executed, isEmpty);
      final toolRow = (await repo.listMessages(convId))
          .firstWhere((m) => m.role == AgentMessageRole.tool);
      expect(toolRow.toolOutput, contains('truncated'));
      expect(toolRow.toolOutput, contains('max_tokens'));
    });

    test('Classic mode delegates full catalog with the AppDocs suffix', () async {
      final classicEp = ep.copyWith(toolCallingMode: ToolCallingMode.classic);
      final inner = _MockToolHost(
        tools: tools,
        decisions: {'noklyr_list_nodes': EffectiveToolDecision.allow},
        outputs: {'noklyr_list_nodes': (_) => '["vps-1"]'},
      );
      final host = CodeModeToolHost(inner: inner, sandbox: NodeTestCodeSandbox());
      final models = _ScriptedModels([
        () => Stream.fromIterable(const [
              AgentToolCallEvent(
                toolCallId: 'cl_1',
                name: 'noklyr_list_nodes',
                input: '{}',
              ),
              AgentDoneEvent(stopReason: 'tool_use'),
            ]),
        () => Stream.fromIterable(const [
              AgentTextDeltaEvent('vps-1'),
              AgentDoneEvent(stopReason: 'end_turn'),
            ]),
      ]);

      final engine = HarnessEngine(repository: repo, tools: host, models: models);
      expect(
        await _runAll(engine.start(
          endpoint: classicEp,
          conversationId: convId,
          prompt: 'nodes',
        )),
        RunOutcome.completed,
      );
      expect(models.passedTools.first.length, tools.length);
      // Le catalogue est complet, et le suffixe AppDocs accompagne desormais
      // chaque tour y compris en mode classique (vocabulaire de l'app).
      expect(models.passedSuffixes.first, contains('search_docs'));
      expect(inner.executed.single.$1, 'noklyr_list_nodes');
    });
  });
}
