import 'dart:async';
import 'dart:convert';

import 'package:noklyr/data/harness/compactor.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/local_meta_router.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Events emitted while the harness runs (consumed by the UI).
sealed class RunEvent {
  const RunEvent();
}

/// A message was created or updated (upsert by id).
class RunMessage extends RunEvent {
  const RunMessage(this.message);
  final AgentMessage message;
}

/// Token counters / context usage of the conversation changed.
class RunConversation extends RunEvent {
  const RunConversation(this.conversation);
  final AgentConversation conversation;
}

class RunError extends RunEvent {
  const RunError(this.message);
  final String message;
}

enum RunOutcome { completed, awaitingApproval, stopped, stepLimit, error }

/// Always the last event of a run.
class RunFinished extends RunEvent {
  const RunFinished(this.outcome);
  final RunOutcome outcome;
}

/// Headless agent loop (no Flutter): model call -> tool policy -> tools ->
/// next model call, persisted step by step so it can resume after a restart.
///
/// - All tool calls of one model response share a `stepId`; the whole batch
///   is handled (allow runs, deny is answered, confirm creates an approval
///   card). The model is called again only when EVERY call has a result.
/// - Pending approvals live in the DB (approval rows, keyed by row id), so
///   [resume] works from a fresh engine after the app was killed.
/// - [stop] always ends the run with [RunOutcome.stopped].
class HarnessEngine {
  HarnessEngine({
    required this.repository,
    required this.tools,
    required this.models,
    this.flushInterval = const Duration(milliseconds: 250),
    Uuid? uuid,
    Compactor? compactor,
  }) : _uuid = uuid ?? const Uuid(),
       compactor =
           compactor ?? Compactor(repository: repository, models: models);

  final AgentRepository repository;
  final ToolHost tools;
  final ModelGateway models;
  final Duration flushInterval;
  final Uuid _uuid;

  /// Summarizes older turns when the context fills up (see [Compactor]).
  final Compactor compactor;

  static final _overflow = RegExp(
    r'context[_ ]length|context window|maximum context|prompt is too long|'
    r'too many tokens|reduce the length',
    caseSensitive: false,
  );

  bool _running = false;
  bool _cancelled = false;
  StreamSubscription<AgentStreamEvent>? _sub;
  Completer<void>? _streamDone;

  bool get isRunning => _running;

  /// Saves the user prompt and runs the loop.
  Stream<RunEvent> start({
    required AgentEndpoint endpoint,
    required String conversationId,
    required String prompt,
    List<AgentAttachment> attachments = const [],
  }) => _run((emit) async {
    await _abandonPendingApprovals(endpoint, conversationId, emit);
    final userMsg = await repository.saveMessage(
      endpointId: endpoint.id,
      conversationId: conversationId,
      role: AgentMessageRole.user,
      content: prompt,
    );
    emit(RunMessage(userMsg));
    return _loop(endpoint, conversationId, emit, attachments: attachments);
  });

  /// Applies the user's decision on one approval card. When every approval
  /// of that step is decided, runs the approved tools and continues the loop.
  Stream<RunEvent> resume({
    required AgentEndpoint endpoint,
    required String conversationId,
    required String approvalMessageId,
    required bool approved,
  }) => _run((emit) async {
    final rows = await repository.listMessages(conversationId);
    final card = rows.where((m) => m.id == approvalMessageId).firstOrNull;
    if (card == null ||
        card.role != AgentMessageRole.approval ||
        card.approvalStatus != ApprovalStatus.pending) {
      return RunOutcome.completed;
    }
    final decided = card.copyWith(
      approvalStatus: approved
          ? ApprovalStatus.approved
          : ApprovalStatus.denied,
    );
    await repository.updateMessage(decided);
    emit(RunMessage(decided));

    // Card from before the harness (no stepId): handle it alone; legacy
    // call ids repeat (local_call_0) so they cannot identify a step.
    final legacy = card.stepId == null;
    final stillPending =
        !legacy &&
        rows.any(
          (m) =>
              m.id != card.id &&
              m.role == AgentMessageRole.approval &&
              m.approvalStatus == ApprovalStatus.pending &&
              m.stepId == card.stepId,
        );
    if (stillPending) return RunOutcome.awaitingApproval;

    // Every card of the step is decided: answer them all, then continue.
    final catalog = await tools.catalog(endpoint);
    final cards = legacy
        ? [decided]
        : [
            for (final m in await repository.listMessages(conversationId))
              if (m.role == AgentMessageRole.approval &&
                  m.stepId == card.stepId &&
                  (m.id == card.id ||
                      m.approvalStatus != ApprovalStatus.pending))
                m.id == card.id ? decided : m,
          ];
    final answered = legacy
        ? <String?>{}
        : {
            for (final m in await repository.listMessages(conversationId))
              if (m.role == AgentMessageRole.tool && m.stepId == card.stepId)
                m.toolCallId,
          };
    for (final c in cards) {
      if (answered.contains(c.toolCallId)) continue;
      if (_cancelled) break;
      final ok = c.approvalStatus == ApprovalStatus.approved;
      final tool = catalog.where((t) => t.name == c.toolName).firstOrNull;
      await _runTool(
        endpoint,
        conversationId,
        emit,
        stepId: c.stepId,
        callId: c.toolCallId ?? c.id,
        reasoningJson: c.reasoningJson,
        name: c.toolName ?? c.content,
        input: c.toolInput ?? '{}',
        target: c.toolTarget,
        tool: ok ? tool : null,
        presetOutput: ok
            ? (tool == null
                  ? 'Error: Tool "${c.toolName}" is no longer available.'
                  : null)
            : 'User denied execution of ${c.toolName}.',
      );
    }
    if (_cancelled) return RunOutcome.stopped;
    return _loop(endpoint, conversationId, emit);
  });

  /// Manual "compact now".
  Stream<RunEvent> compactNow({
    required AgentEndpoint endpoint,
    required String conversationId,
  }) => _run((emit) async {
    await _compact(endpoint, conversationId, emit);
    return RunOutcome.completed;
  });

  Future<bool> _compact(
    AgentEndpoint endpoint,
    String conversationId,
    void Function(RunEvent) emit,
  ) async {
    final row = await compactor.compact(
      endpoint: endpoint,
      conversationId: conversationId,
    );
    if (row == null) return false;
    emit(RunMessage(row));
    final conv = await repository.getConversation(conversationId);
    if (conv != null) emit(RunConversation(conv));
    return true;
  }

  /// Stops the current run (model stream and remaining tool calls).
  Future<void> stop() async {
    if (!_running) return;
    _cancelled = true;
    await _sub?.cancel();
    _sub = null;
    final done = _streamDone;
    if (done != null && !done.isCompleted) done.complete();
  }

  // ---------------------------------------------------------------------------

  Stream<RunEvent> _run(
    Future<RunOutcome> Function(void Function(RunEvent) emit) body,
  ) {
    final ctl = StreamController<RunEvent>();
    void emit(RunEvent e) {
      if (!ctl.isClosed) ctl.add(e);
    }

    Future<void> go() async {
      if (_running) {
        emit(const RunError('The assistant is already running.'));
        emit(const RunFinished(RunOutcome.error));
        await ctl.close();
        return;
      }
      _running = true;
      _cancelled = false;
      var outcome = RunOutcome.error;
      try {
        outcome = await body(emit);
        if (_cancelled) outcome = RunOutcome.stopped;
      } catch (e) {
        emit(RunError(e.toString()));
        outcome = _cancelled ? RunOutcome.stopped : RunOutcome.error;
      } finally {
        _running = false;
        _sub = null;
        emit(RunFinished(outcome));
        await ctl.close();
      }
    }

    ctl.onListen = go;
    return ctl.stream;
  }

  /// A new prompt while cards are pending: those calls are answered as not
  /// approved so every tool call keeps a result.
  Future<void> _abandonPendingApprovals(
    AgentEndpoint endpoint,
    String conversationId,
    void Function(RunEvent) emit,
  ) async {
    for (final m in await repository.listMessages(conversationId)) {
      if (m.role != AgentMessageRole.approval ||
          m.approvalStatus != ApprovalStatus.pending) {
        continue;
      }
      final denied = m.copyWith(approvalStatus: ApprovalStatus.denied);
      await repository.updateMessage(denied);
      emit(RunMessage(denied));
      if (m.stepId == null) continue; // legacy card: no tool_use to answer
      final row = await repository.saveMessage(
        endpointId: endpoint.id,
        conversationId: conversationId,
        role: AgentMessageRole.tool,
        content: m.toolName ?? m.content,
        toolCallId: m.toolCallId,
        toolName: m.toolName,
        toolTarget: m.toolTarget,
        toolInput: m.toolInput,
        toolOutput: 'Not approved: the user sent a new message instead.',
        stepId: m.stepId,
      );
      emit(RunMessage(row));
    }
  }

  Future<RunOutcome> _loop(
    AgentEndpoint endpoint,
    String conversationId,
    void Function(RunEvent) emit, {
    List<AgentAttachment> attachments = const [],
  }) async {
    final catalog = await tools.catalog(endpoint);
    final maxSteps = endpoint.maxSteps < 1 ? 1 : endpoint.maxSteps;

    var retriedOverflow = false;
    for (var step = 0; step < maxSteps; step++) {
      if (_cancelled) return RunOutcome.stopped;
      final stepId = _uuid.v4();
      var history = await repository.listMessages(conversationId);

      // Proactive compaction near the context limit (remote models only).
      final conv = await repository.getConversation(conversationId);
      if (conv != null &&
          Compactor.needsCompaction(endpoint, conv, history) &&
          await _compact(endpoint, conversationId, emit)) {
        history = await repository.listMessages(conversationId);
      }

      final calls = <AgentToolCallEvent>[];
      String? error;
      String? reasoningJson;
      await _streamStep(
        endpoint,
        conversationId,
        emit,
        stepId: stepId,
        stream: models.stream(
          endpoint: endpoint,
          history: history,
          tools: catalog,
          attachments: step == 0 ? attachments : const [],
        ),
        onToolCall: calls.add,
        onError: (e) => error = e,
        onReasoning: (r) => reasoningJson = r,
      );
      if (_cancelled) return RunOutcome.stopped;
      if (error != null) {
        // Context overflow: compact, then retry this step once.
        if (!retriedOverflow &&
            calls.isEmpty &&
            endpoint.kind != AgentBackendKind.localOnDevice &&
            _overflow.hasMatch(error!) &&
            await _compact(endpoint, conversationId, emit)) {
          retriedOverflow = true;
          step--;
          continue;
        }
        emit(RunError(error!));
        return RunOutcome.error;
      }
      if (calls.isEmpty) return RunOutcome.completed;

      final awaiting = await _handleBatch(
        endpoint,
        conversationId,
        emit,
        stepId: stepId,
        calls: calls,
        catalog: catalog,
        reasoningJson: reasoningJson,
      );
      if (_cancelled) return RunOutcome.stopped;
      if (awaiting) return RunOutcome.awaitingApproval;
    }

    final notice = await repository.saveMessage(
      endpointId: endpoint.id,
      conversationId: conversationId,
      role: AgentMessageRole.assistant,
      content:
          '⏸ Stopped after $maxSteps steps (step limit of this assistant). '
          'Reply "continue" to keep going.',
    );
    emit(RunMessage(notice));
    return RunOutcome.stepLimit;
  }

  /// Streams one model response. Text is persisted at most every
  /// [flushInterval]; returns the full text.
  Future<String> _streamStep(
    AgentEndpoint endpoint,
    String conversationId,
    void Function(RunEvent) emit, {
    required String stepId,
    required Stream<AgentStreamEvent> stream,
    required void Function(AgentToolCallEvent) onToolCall,
    required void Function(String) onError,
    void Function(String reasoningJson)? onReasoning,
  }) async {
    AgentMessage? assistant;
    final buf = StringBuffer();
    var lastFlush = DateTime.fromMillisecondsSinceEpoch(0);
    var chain = Future<void>.value();
    final done = Completer<void>();
    _streamDone = done;

    Future<void> flush({bool force = false}) async {
      final a = assistant;
      if (a == null) return;
      final now = DateTime.now();
      if (!force && now.difference(lastFlush) < flushInterval) return;
      lastFlush = now;
      await repository.updateMessage(a);
    }

    _sub = stream.listen(
      (event) {
        chain = chain.then((_) async {
          if (_cancelled) return;
          switch (event) {
            case AgentTextDeltaEvent(:final delta):
              if (delta.isEmpty) return;
              buf.write(delta);
              if (assistant == null) {
                assistant = await repository.saveMessage(
                  endpointId: endpoint.id,
                  conversationId: conversationId,
                  role: AgentMessageRole.assistant,
                  content: buf.toString(),
                  stepId: stepId,
                );
                lastFlush = DateTime.now();
              } else {
                assistant = assistant!.copyWith(content: buf.toString());
                await flush();
              }
              emit(RunMessage(assistant!));
            case AgentToolCallEvent():
              onToolCall(event);
            case AgentUsageEvent():
              await _applyUsage(conversationId, event, emit);
            case AgentReasoningEvent(:final field, :final text):
              onReasoning?.call(jsonEncode({'field': field, 'text': text}));
            case AgentErrorEvent(:final message):
              onError(message);
            case AgentDoneEvent():
            case AgentToolResultEvent():
            case AgentApprovalRequestEvent():
              break;
          }
        });
      },
      onError: (Object e) {
        onError(e.toString());
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        chain.whenComplete(() {
          if (!done.isCompleted) done.complete();
        });
      },
      cancelOnError: true,
    );
    await done.future;
    await chain.catchError((_) {});
    _streamDone = null;
    await flush(force: true);
    return buf.toString();
  }

  /// Context = THIS request's prompt (not a sum over steps); billing totals
  /// accumulate. Anthropic reports output in a second event without input.
  Future<void> _applyUsage(
    String conversationId,
    AgentUsageEvent u,
    void Function(RunEvent) emit,
  ) async {
    final conv = await repository.getConversation(conversationId);
    if (conv == null) return;
    final prompt = u.inputTokens + u.cacheReadTokens + u.cacheCreationTokens;
    final updated = conv.copyWith(
      contextPromptTokens: prompt > 0 ? prompt : conv.contextPromptTokens,
      inputTokens: conv.inputTokens + u.inputTokens,
      outputTokens: conv.outputTokens + u.outputTokens,
      cacheReadTokens: conv.cacheReadTokens + u.cacheReadTokens,
      cacheCreationTokens: conv.cacheCreationTokens + u.cacheCreationTokens,
      updatedAt: DateTime.now(),
    );
    await repository.updateConversation(updated);
    emit(RunConversation(updated));
  }

  /// Handles every tool call of one model response. Returns true when at
  /// least one call waits for the user's approval.
  Future<bool> _handleBatch(
    AgentEndpoint endpoint,
    String conversationId,
    void Function(RunEvent) emit, {
    required String stepId,
    required List<AgentToolCallEvent> calls,
    required List<HarnessToolDefinition> catalog,
    String? reasoningJson,
  }) async {
    final isLocal = endpoint.kind == AgentBackendKind.localOnDevice;
    var awaiting = false;
    for (var i = 0; i < calls.length; i++) {
      var call = calls[i];
      if (isLocal && call.name == ToolRouter.metaToolName) {
        call = await routeMetaTool(
          ep: endpoint,
          c: call,
          tools: catalog,
          issues: tools.issues,
          models: models,
        );
      }
      // Local runtimes reuse ids (local_call_0 at every step): make them unique.
      final callId = (isLocal || call.toolCallId == null)
          ? 'call_${stepId.substring(0, 8)}_$i'
          : call.toolCallId!;
      final args = _decodeArgs(call.input);
      final target = args['node']?.toString() ?? args['bucket']?.toString();

      if (_cancelled) {
        await _runTool(
          endpoint,
          conversationId,
          emit,
          stepId: stepId,
          reasoningJson: reasoningJson,
          callId: callId,
          name: call.name,
          input: call.input,
          target: target,
          tool: null,
          presetOutput: 'Cancelled by the user.',
        );
        continue;
      }

      final tool = catalog.where((t) => t.name == call.name).firstOrNull;
      if (tool == null) {
        final noMatch = call.name == ToolRouter.noMatchName;
        await _runTool(
          endpoint,
          conversationId,
          emit,
          stepId: stepId,
          reasoningJson: reasoningJson,
          callId: callId,
          name: noMatch ? ToolRouter.metaToolName : call.name,
          input: call.input,
          target: target,
          tool: null,
          presetOutput: noMatch
              ? 'No matching tool found. ${_decodeArgs(call.input)['hint'] ?? ''}'
              : 'Error: Tool "${call.name}" is not enabled on this assistant.',
        );
        continue;
      }

      final decision = await tools.decide(endpoint, tool, args);
      switch (decision) {
        case EffectiveToolDecision.deny:
          await _runTool(
            endpoint,
            conversationId,
            emit,
            stepId: stepId,
            reasoningJson: reasoningJson,
            callId: callId,
            name: call.name,
            input: call.input,
            target: target,
            tool: null,
            presetOutput: 'Permission denied by Noklyr policy (DENY).',
          );
        case EffectiveToolDecision.confirm:
          final card = await repository.saveMessage(
            endpointId: endpoint.id,
            conversationId: conversationId,
            role: AgentMessageRole.approval,
            content: call.name,
            toolCallId: callId,
            toolName: call.name,
            toolTarget: target,
            toolInput: call.input,
            approvalId: callId,
            approvalStatus: ApprovalStatus.pending,
            stepId: stepId,
            reasoningJson: reasoningJson,
          );
          emit(RunMessage(card));
          awaiting = true;
        case EffectiveToolDecision.allow:
          await _runTool(
            endpoint,
            conversationId,
            emit,
            stepId: stepId,
            reasoningJson: reasoningJson,
            callId: callId,
            name: call.name,
            input: call.input,
            target: target,
            tool: tool,
          );
      }
    }
    return awaiting;
  }

  /// Saves the tool row, runs [tool] (unless [presetOutput]) and stores the
  /// output. The row exists before the tool runs, so a crash leaves a row
  /// without output that the transcript answers as "interrupted".
  Future<void> _runTool(
    AgentEndpoint endpoint,
    String conversationId,
    void Function(RunEvent) emit, {
    required String? stepId,
    required String callId,
    required String name,
    required String input,
    required String? target,
    required HarnessToolDefinition? tool,
    String? presetOutput,
    String? reasoningJson,
  }) async {
    var row = await repository.saveMessage(
      reasoningJson: reasoningJson,
      endpointId: endpoint.id,
      conversationId: conversationId,
      role: AgentMessageRole.tool,
      content: name,
      toolCallId: callId,
      toolName: name,
      toolTarget: target,
      toolInput: input,
      toolOutput: presetOutput,
      stepId: stepId,
    );
    emit(RunMessage(row));
    if (presetOutput != null || tool == null) return;
    String output;
    try {
      output = await tools.execute(tool, _decodeArgs(input));
    } catch (e) {
      output = 'Tool execution error: $e';
    }
    if (_cancelled && output.isEmpty) output = 'Cancelled by the user.';
    row = row.copyWith(toolOutput: output);
    await repository.updateMessage(row);
    emit(RunMessage(row));
  }

  static Map<String, dynamic> _decodeArgs(String raw) {
    try {
      final d = jsonDecode(raw);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return {};
  }
}
