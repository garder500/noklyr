import 'dart:async';
import 'dart:convert';

import 'package:noklyr/data/harness/compactor.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/local_meta_router.dart';
import 'package:noklyr/data/harness/loop_guard.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/app_docs.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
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

/// Transient status label shown while a background phase runs (e.g. compaction).
class RunStatus extends RunEvent {
  const RunStatus(this.status);
  final String? status;
}

/// Live reasoning ("thinking") chunk/snapshot emitted while the model thinks.
class RunThinking extends RunEvent {
  const RunThinking({
    required this.stepId,
    required this.text,
    required this.isStreaming,
  });

  final String stepId;
  final String text;
  final bool isStreaming;
}

/// Execution status of a tool call for Lot 3's chronological Timeline.
enum ToolExecutionStatus {
  running,
  ok,
  error,
  denied,
  awaitingApproval,
  cancelled,
  timeout,
}

/// Structured tool execution metadata ready for chronological Timeline rendering
/// (diff previews, sandbox status, screenshot path, duration, typed error code).
class ToolExecutionMetadata {
  const ToolExecutionMetadata({
    required this.toolCallId,
    required this.toolName,
    required this.status,
    this.stepId,
    this.target,
    this.path,
    this.diff,
    this.screenshotPath,
    this.runtime,
    this.errorCode,
    this.errorMessage,
    this.durationMs,
    this.truncated = false,
  });

  final String toolCallId;
  final String toolName;
  final ToolExecutionStatus status;
  final String? stepId;
  final String? target;
  final String? path;
  final String? diff;
  final String? screenshotPath;
  final String? runtime;
  final String? errorCode;
  final String? errorMessage;
  final int? durationMs;
  final bool truncated;

  Map<String, dynamic> toJson() => {
        'tool_call_id': toolCallId,
        'tool_name': toolName,
        'status': status.name,
        if (stepId != null) 'step_id': stepId,
        if (target != null) 'target': target,
        if (path != null) 'path': path,
        if (diff != null) 'diff': diff,
        if (screenshotPath != null) 'screenshot_path': screenshotPath,
        if (runtime != null) 'runtime': runtime,
        if (errorCode != null) 'error_code': errorCode,
        if (errorMessage != null) 'error_message': errorMessage,
        if (durationMs != null) 'duration_ms': durationMs,
        if (truncated) 'truncated': true,
      };
}

/// Live tool lifecycle/result event carrying structured metadata for Timeline UI.
class RunToolExecution extends RunEvent {
  const RunToolExecution(this.metadata);
  final ToolExecutionMetadata metadata;
}

enum RunOutcome {
  completed,
  awaitingApproval,

  /// Plan Mode: the agent asked the user a question (`ask_user`) and the turn
  /// ends until [AgentViewModel.answerPlanQuestion] starts the next one.
  awaitingUserInput,
  stopped,
  stepLimit,
  loopDetected,
  timeout,
  error,
}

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
/// Builds optional dynamic context appended to remote assistants' system prompt.
typedef RuntimeContextProvider = Future<String?> Function(
  AgentEndpoint endpoint,
);

class HarnessEngine {
  HarnessEngine({
    required this.repository,
    required this.tools,
    required this.models,
    this.flushInterval = const Duration(milliseconds: 250),
    this.stepInactivityTimeout = const Duration(seconds: 60),
    Uuid? uuid,
    Compactor? compactor,
    this.soulContext,
    this.skillsContext,
    this.runtimeContext,
  }) : _uuid = uuid ?? const Uuid(),
       compactor =
           compactor ?? Compactor(repository: repository, models: models);

  final AgentRepository repository;
  final ToolHost tools;
  final ModelGateway models;
  final Duration flushInterval;
  final Duration stepInactivityTimeout;
  final Uuid _uuid;

  /// Summarizes older turns when the context fills up (see [Compactor]).
  final Compactor compactor;

  /// Optional 3-level SOUL cascade (global `/SOUL.md` + project SOUL).
  final RuntimeContextProvider? soulContext;

  /// Optional progressive Claude Code Skills index injected into system suffix.
  final RuntimeContextProvider? skillsContext;

  /// Optional runtime context appended to non-local assistants' system prompt.
  final RuntimeContextProvider? runtimeContext;

  static final _overflow = RegExp(
    r'context[_ ]length|context window|maximum context|maximum prompt|'
    r'prompt is too long|input is too long|too many tokens|'
    r'reduce the length|exceeds the maximum|token limit|tokens exceed',
    caseSensitive: false,
  );

  bool _running = false;
  bool _cancelled = false;
  StreamSubscription<AgentStreamEvent>? _sub;
  Completer<void>? _streamDone;
  void Function(RunEvent)? _activeEmit;
  final List<void Function()> _activeCancels = [];
  final List<AgentAttachment> _pendingToolImages = [];
  String? _activeTurnSystemSuffix;
  final Map<String, ({Completer<bool> completer, AgentMessage card})>
  _liveApprovals = {};

  bool get isRunning => _running;

  /// Resolves an in-flight sub-call approval card (e.g. a `CONFIRM` tool called
  /// inside `execute_code`) without starting a new run. Returns true if handled.
  Future<bool> resolveLiveApproval(
    String approvalMessageId, {
    required bool approved,
  }) async {
    final entry = _liveApprovals.remove(approvalMessageId);
    if (entry == null) return false;
    final decided = entry.card.copyWith(
      approvalStatus: approved
          ? ApprovalStatus.approved
          : ApprovalStatus.denied,
    );
    await repository.updateMessage(decided);
    _activeEmit?.call(RunMessage(decided));
    if (!entry.completer.isCompleted) {
      entry.completer.complete(approved);
    }
    return true;
  }

  /// Saves the user prompt and runs the loop.
  /// When [accessLock] is provided and `tools` is a [FileDrivenToolHost],
  /// applies strict read-only / allowlisted-path locking for the run duration.
  Stream<RunEvent> start({
    required AgentEndpoint endpoint,
    required String conversationId,
    required String prompt,
    List<AgentAttachment> attachments = const [],
    String? turnSystemSuffix,
    VfsAccessLock? accessLock,
  }) => _runWithOptionalLock(accessLock, (emit) async {
    _pendingToolImages.clear();
    _activeTurnSystemSuffix = turnSystemSuffix;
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
    VfsAccessLock? accessLock,
  }) => _runWithOptionalLock(accessLock, (emit) async {
    final rows = await repository.listMessages(conversationId);
    final card = rows.where((m) => m.id == approvalMessageId).firstOrNull;
    if (card == null ||
        card.role != AgentMessageRole.approval ||
        card.approvalStatus != ApprovalStatus.pending) {
      return RunOutcome.completed;
    }
    final isStaleLive = card.approvalId?.startsWith('live_') ?? false;
    final decided = card.copyWith(
      approvalStatus: (!isStaleLive && approved)
          ? ApprovalStatus.approved
          : ApprovalStatus.denied,
    );
    await repository.updateMessage(decided);
    emit(RunMessage(decided));

    // Stale live-script approval from before an app restart: its parent
    // execute_code call has already ended/been marked interrupted.
    if (isStaleLive) {
      return RunOutcome.completed;
    }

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
        alreadyApprovedByUser: ok,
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
    void Function(RunEvent) emit, {
    bool allowMaskOnly = true,
  }) async {
    emit(const RunStatus('Compacting context...'));
    try {
      final row = await compactor.compact(
        endpoint: endpoint,
        conversationId: conversationId,
        allowMaskOnly: allowMaskOnly,
      );
      if (row == null) return false;
      emit(RunMessage(row));
      final conv = await repository.getConversation(conversationId);
      if (conv != null) emit(RunConversation(conv));
      return true;
    } finally {
      emit(const RunStatus(null));
    }
  }

  /// Stops the current run (model stream, active sandbox, and tool calls).
  Future<void> stop() async {
    if (!_running) return;
    _cancelled = true;
    await _sub?.cancel();
    _sub = null;
    final done = _streamDone;
    if (done != null && !done.isCompleted) done.complete();

    final cancels = List<void Function()>.from(_activeCancels);
    _activeCancels.clear();
    for (final fn in cancels) {
      try {
        fn();
      } catch (_) {}
    }

    if (_liveApprovals.isNotEmpty) {
      final pending = _liveApprovals.values.toList();
      _liveApprovals.clear();
      for (final entry in pending) {
        final denied = entry.card.copyWith(
          approvalStatus: ApprovalStatus.denied,
        );
        await repository.updateMessage(denied);
        _activeEmit?.call(RunMessage(denied));
        if (!entry.completer.isCompleted) {
          entry.completer.complete(false);
        }
      }
    }
  }

  // ---------------------------------------------------------------------------

  Stream<RunEvent> _runWithOptionalLock(
    VfsAccessLock? accessLock,
    Future<RunOutcome> Function(void Function(RunEvent) emit) body,
  ) {
    if (accessLock == null || tools is! FileDrivenToolHost) {
      return _run(body);
    }
    final vfs = (tools as FileDrivenToolHost).vfs;
    return _run((emit) => vfs.runWithAccessLock(accessLock, () => body(emit)));
  }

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
      _activeEmit = emit;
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
        _activeEmit = null;
        _activeCancels.clear();
        _liveApprovals.clear();
        if (outcome != RunOutcome.awaitingApproval) {
          _pendingToolImages.clear();
          _activeTurnSystemSuffix = null;
        }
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
      if (m.stepId == null ||
          m.toolCallId == null ||
          (m.approvalId?.startsWith('live_') ?? false)) {
        continue; // legacy card or live sub-call card: no top-level tool_use
      }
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
    final catalog = endpoint.enableTools
        ? await tools.catalog(endpoint)
        : const <HarnessToolDefinition>[];
    final toolSuffix =
        (endpoint.enableTools && tools is ContextualToolHost)
        ? await (tools as ContextualToolHost).systemPromptSuffix(endpoint)
        : null;
    final isRemoteStructured =
        endpoint.kind != AgentBackendKind.localOnDevice &&
        endpoint.kind != AgentBackendKind.remoteGateway;
    final soulSuffix = (isRemoteStructured && soulContext != null)
        ? await soulContext!(endpoint)
        : null;
    final skillsSuffix =
        (endpoint.enableTools && isRemoteStructured && skillsContext != null)
        ? await skillsContext!(endpoint)
        : null;
    final runtimeSuffix =
        (endpoint.enableTools && isRemoteStructured && runtimeContext != null)
        ? await runtimeContext!(endpoint)
        : null;
    // Prompt-cache-friendly ordering: SOUL -> Skills -> AppDocs -> ToolHost -> Runtime -> Per-turn slash skill.
    final systemSuffix = AppDocs.composeSuffix(
      soulSuffix: soulSuffix,
      skillsSuffix: skillsSuffix,
      toolSuffix: toolSuffix,
      runtimeSuffix: runtimeSuffix,
      turnSuffix: isRemoteStructured ? _activeTurnSystemSuffix : null,
      includeCapabilities: endpoint.enableTools,
    );
    final int? stepCap = endpoint.maxSteps > 0 ? endpoint.maxSteps : null;
    final guard = LoopGuard();

    var retriedOverflow = false;
    var pauseTurnRetries = 0;
    var emptyMaxTokensRetries = 0;
    int? nextMaxTokensOverride;
    String? nextRetrySuffix;
    for (var step = 0; stepCap == null || step < stepCap; step++) {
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

      emit(
        RunStatus(
          endpoint.kind == AgentBackendKind.localOnDevice
              ? 'Loading / thinking...'
              : 'Thinking...',
        ),
      );

      final stepSuffix =
          (nextRetrySuffix == null || nextRetrySuffix.isEmpty)
          ? systemSuffix
          : systemSuffix.isEmpty
          ? nextRetrySuffix
          : '$systemSuffix\n\n$nextRetrySuffix';
      final maxTokensForStep = nextMaxTokensOverride;
      nextMaxTokensOverride = null;
      nextRetrySuffix = null;

      final stepAttachments = switch ((
        step == 0 && attachments.isNotEmpty,
        _pendingToolImages.isNotEmpty,
      )) {
        (true, _) => [
          ...attachments,
          ..._pendingToolImages,
        ],
        (false, true) => List<AgentAttachment>.from(_pendingToolImages),
        (false, false) => const <AgentAttachment>[],
      };
      _pendingToolImages.clear();

      final calls = <AgentToolCallEvent>[];
      String? error;
      var timedOut = false;
      String? reasoningJson;
      String? stopReason;
      final stepText = await _streamStep(
        endpoint,
        conversationId,
        emit,
        stepId: stepId,
        stream: models.stream(
          endpoint: endpoint,
          history: history,
          tools: catalog,
          attachments: stepAttachments,
          systemPromptSuffix: stepSuffix,
          maxTokensOverride: maxTokensForStep,
        ),
        onToolCall: calls.add,
        onError: (e, {isTimeout = false}) {
          error = e;
          timedOut = isTimeout;
        },
        onReasoning: (r) => reasoningJson = r,
        onStopReason: (sr) => stopReason = sr,
      );
      if (_cancelled) return RunOutcome.stopped;
      if (error != null) {
        // Context overflow: compact via LLM summary, then retry this step once.
        if (!timedOut &&
            !retriedOverflow &&
            calls.isEmpty &&
            endpoint.kind != AgentBackendKind.localOnDevice &&
            endpoint.autoCompactEnabled &&
            _overflow.hasMatch(error!) &&
            await _compact(
              endpoint,
              conversationId,
              emit,
              allowMaskOnly: false,
            )) {
          retriedOverflow = true;
          step--;
          continue;
        }
        emit(RunError(error!));
        return timedOut ? RunOutcome.timeout : RunOutcome.error;
      }
      if (calls.isEmpty) {
        if (stepText.trim().isEmpty) {
          if (stopReason == 'pause_turn' && pauseTurnRetries < 2) {
            pauseTurnRetries++;
            step--;
            continue;
          }
          if ((stopReason == 'max_tokens' || stopReason == 'length') &&
              emptyMaxTokensRetries < 1) {
            emptyMaxTokensRetries++;
            if (endpoint.kind == AgentBackendKind.anthropic) {
              nextMaxTokensOverride =
                  AgentClientService.maxAnthropicMaxTokens(endpoint);
            }
            nextRetrySuffix =
                'IMPORTANT: Your previous attempt hit the output token limit ($stopReason) before emitting any visible text or tool call. Keep internal reasoning brief and immediately emit your answer or tool call (split large code across smaller steps if needed).';
            emit(
              const RunStatus(
                'Plafond de sortie atteint — nouvelle tentative…',
              ),
            );
            step--;
            continue;
          }
          emit(const RunStatus(null));
          emit(
            RunError(
              _emptyResponseError(
                stopReason,
                hasThinking: reasoningJson != null,
              ),
            ),
          );
          return RunOutcome.error;
        }
        emit(const RunStatus(null));
        return RunOutcome.completed;
      }

      if (stopReason == 'max_tokens' || stopReason == 'length') {
        final isLocal = endpoint.kind == AgentBackendKind.localOnDevice;
        final outputs = <String>[];
        for (var i = 0; i < calls.length; i++) {
          final call = calls[i];
          final callId = (isLocal || call.toolCallId == null)
              ? 'call_${stepId.substring(0, 8)}_$i'
              : call.toolCallId!;
          outputs.add(
            await _runTool(
              endpoint,
              conversationId,
              emit,
              stepId: stepId,
              reasoningJson: reasoningJson,
              callId: callId,
              name: call.name,
              input: call.input,
              target: null,
              tool: null,
              presetOutput:
                  'Error: tool call was truncated because the response hit the $stopReason limit. Do not rely on partial arguments/code; split into smaller steps or shorter code and retry.',
            ),
          );
        }
        final trip = (stepCap == null || step + 1 < stepCap)
            ? guard.observeBatch(
                calls: [for (final c in calls) (name: c.name, input: c.input)],
                outputs: outputs,
              )
            : null;
        if (trip != null) {
          final notice = await repository.saveMessage(
            endpointId: endpoint.id,
            conversationId: conversationId,
            role: AgentMessageRole.assistant,
            content: '⏸ $trip',
          );
          emit(RunMessage(notice));
          return RunOutcome.loopDetected;
        }
        continue;
      }

      final batch = await _handleBatch(
        endpoint,
        conversationId,
        emit,
        stepId: stepId,
        calls: calls,
        catalog: catalog,
        reasoningJson: reasoningJson,
      );
      if (_cancelled) return RunOutcome.stopped;
      if (batch.awaiting) return RunOutcome.awaitingApproval;
      // Plan Mode: `ask_user` persisted a question, so the turn ends here and
      // the user answers from the question card (no error, no extra model call).
      final pendingQuestionId = tools is FileDrivenToolHost
          ? (tools as FileDrivenToolHost).takePendingQuestionId()
          : null;
      if (pendingQuestionId != null) {
        emit(const RunStatus(null));
        return RunOutcome.awaitingUserInput;
      }

      final trip = (stepCap == null || step + 1 < stepCap)
          ? guard.observeBatch(
              calls: [for (final c in calls) (name: c.name, input: c.input)],
              outputs: batch.outputs,
            )
          : null;
      if (trip != null) {
        final notice = await repository.saveMessage(
          endpointId: endpoint.id,
          conversationId: conversationId,
          role: AgentMessageRole.assistant,
          content: '⏸ $trip',
        );
        emit(RunMessage(notice));
        return RunOutcome.loopDetected;
      }
    }

    final notice = await repository.saveMessage(
      endpointId: endpoint.id,
      conversationId: conversationId,
      role: AgentMessageRole.assistant,
      content:
          '⏸ Stopped after $stepCap steps (safety limit of this assistant). '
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
    required void Function(String, {bool isTimeout}) onError,
    void Function(String reasoningJson)? onReasoning,
    void Function(String? stopReason)? onStopReason,
  }) async {
    AgentMessage? assistant;
    final buf = StringBuffer();
    final reasoningBuf = StringBuffer();
    var reasoningField = 'reasoning_content';
    List<Map<String, dynamic>>? reasoningBlocks;
    var hasEmittedReasoningDone = false;
    var lastFlush = DateTime.fromMillisecondsSinceEpoch(0);
    var lastThinkingEmit = DateTime.fromMillisecondsSinceEpoch(0);
    var chain = Future<void>.value();
    final done = Completer<void>();
    _streamDone = done;
    Timer? watchdog;

    void resetWatchdog() {
      watchdog?.cancel();
      if (stepInactivityTimeout <= Duration.zero) return;
      watchdog = Timer(stepInactivityTimeout, () async {
        if (done.isCompleted || _cancelled) return;
        await _sub?.cancel();
        _sub = null;
        onError(
          'Model stream timed out after ${stepInactivityTimeout.inSeconds}s of inactivity.',
          isTimeout: true,
        );
        if (!done.isCompleted) done.complete();
      });
    }

    Future<void> flush({bool force = false}) async {
      final a = assistant;
      if (a == null) return;
      final now = DateTime.now();
      if (!force && now.difference(lastFlush) < flushInterval) return;
      lastFlush = now;
      await repository.updateMessage(a);
    }

    resetWatchdog();
    _sub = stream.listen(
      (event) {
        resetWatchdog();
        chain = chain.then((_) async {
          if (_cancelled) return;
          switch (event) {
            case AgentTextDeltaEvent(:final delta):
              if (delta.isEmpty) return;
              if (reasoningBuf.isNotEmpty && !hasEmittedReasoningDone) {
                hasEmittedReasoningDone = true;
                emit(
                  RunThinking(
                    stepId: stepId,
                    text: reasoningBuf.toString(),
                    isStreaming: false,
                  ),
                );
              }
              buf.write(delta);
              if (assistant == null) {
                assistant = await repository.saveMessage(
                  endpointId: endpoint.id,
                  conversationId: conversationId,
                  role: AgentMessageRole.assistant,
                  content: buf.toString(),
                  stepId: stepId,
                  reasoningJson:
                      (reasoningBuf.isNotEmpty || reasoningBlocks != null)
                      ? jsonEncode({
                          'field': reasoningField,
                          'text': reasoningBuf.toString(),
                          'blocks': ?reasoningBlocks,
                        })
                      : null,
                );
                lastFlush = DateTime.now();
              } else {
                assistant = assistant!.copyWith(content: buf.toString());
                await flush();
              }
              emit(RunMessage(assistant!));
            case AgentReasoningDeltaEvent(:final field, :final delta):
              if (delta.isEmpty) return;
              reasoningField = field;
              reasoningBuf.write(delta);
              final now = DateTime.now();
              if (now.difference(lastThinkingEmit) >= flushInterval) {
                lastThinkingEmit = now;
                emit(
                  RunThinking(
                    stepId: stepId,
                    text: reasoningBuf.toString(),
                    isStreaming: true,
                  ),
                );
              }
            case AgentActivityEvent(:final status):
              if (status.isNotEmpty) emit(RunStatus(status));
            case AgentToolCallEvent():
              onToolCall(event);
            case AgentUsageEvent():
              await _applyUsage(conversationId, event, emit);
            case AgentReasoningEvent(:final field, :final text, :final blocks):
              reasoningField = field;
              if (text.isNotEmpty) {
                reasoningBuf
                  ..clear()
                  ..write(text);
              }
              if (blocks != null && blocks.isNotEmpty) {
                reasoningBlocks = blocks;
              }
              hasEmittedReasoningDone = true;
              final encoded = jsonEncode({
                'field': field,
                'text': text,
                'blocks': ?reasoningBlocks,
              });
              onReasoning?.call(encoded);
              if (text.isNotEmpty) {
                emit(RunThinking(stepId: stepId, text: text, isStreaming: false));
              }
            case AgentErrorEvent(:final message):
              onError(message);
            case AgentDoneEvent(:final stopReason):
              onStopReason?.call(stopReason);
            case AgentToolResultEvent():
            case AgentApprovalRequestEvent():
              break;
          }
        });
      },
      onError: (Object e) {
        watchdog?.cancel();
        onError(e.toString());
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        watchdog?.cancel();
        chain.whenComplete(() {
          if (!done.isCompleted) done.complete();
        });
      },
      cancelOnError: true,
    );
    await done.future;
    watchdog?.cancel();
    await chain.catchError((_) {});
    _streamDone = null;
    if (reasoningBuf.isNotEmpty || reasoningBlocks != null) {
      final finalReasoningJson = jsonEncode({
        'field': reasoningField,
        'text': reasoningBuf.toString(),
        'blocks': ?reasoningBlocks,
      });
      onReasoning?.call(finalReasoningJson);
      if (reasoningBuf.isNotEmpty && !hasEmittedReasoningDone) {
        emit(
          RunThinking(
            stepId: stepId,
            text: reasoningBuf.toString(),
            isStreaming: false,
          ),
        );
      }
      if (assistant != null) {
        assistant = assistant!.copyWith(reasoningJson: finalReasoningJson);
        emit(RunMessage(assistant!));
      }
    }
    await flush(force: true);
    return buf.toString();
  }

  static String _emptyResponseError(
    String? stopReason, {
    required bool hasThinking,
  }) {
    final sr = stopReason?.trim() ?? '';
    if (sr == 'max_tokens' || sr == 'length') {
      if (hasThinking) {
        return 'Réponse vide : la réflexion du modèle a épuisé la limite de tokens de sortie ($sr), même après relance. Demandez une version découpée en étapes.';
      }
      return 'Réponse vide : la limite de tokens de sortie ($sr) a été atteinte avant toute réponse visible.';
    }
    if (sr == 'refusal') {
      return 'Le modèle a refusé de répondre (stop_reason=refusal).';
    }
    if (sr.isNotEmpty) {
      return 'Le modèle n\'a renvoyé ni texte ni outil (stop_reason=$sr).';
    }
    return 'Le modèle n\'a renvoyé aucune réponse${hasThinking ? ' après sa réflexion' : ''} (flux vide ou format inattendu).';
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

  /// Handles every tool call of one model response. Returns `awaiting` and
  /// all produced tool outputs (used by [LoopGuard]).
  Future<({bool awaiting, List<String> outputs})> _handleBatch(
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
    final outputs = <String>[];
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
      String? target = args['node']?.toString() ?? args['bucket']?.toString();
      if (target == null && call.name == 'sandbox_install_package') {
        final eco =
            PackageEcosystem.fromName(args['ecosystem']) ??
            PackageEcosystem.python;
        target = PackageManagerService.describeInstallTarget(
          ecosystem: eco,
          packageName: args['package']?.toString() ?? args['name']?.toString(),
          url: args['url']?.toString(),
          registry: args['registry']?.toString(),
          version: args['version']?.toString(),
        ).toSummaryString();
      }

      if (_cancelled) {
        outputs.add(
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
          ),
        );
        continue;
      }

      final tool = catalog.where((t) => t.name == call.name).firstOrNull;
      if (tool == null) {
        final noMatch = call.name == ToolRouter.noMatchName;
        outputs.add(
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
          ),
        );
        continue;
      }

      final decision = await tools.decide(endpoint, tool, args);
      switch (decision) {
        case EffectiveToolDecision.deny:
          outputs.add(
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
            ),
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
          emit(
            RunToolExecution(
              ToolExecutionMetadata(
                toolCallId: callId,
                toolName: call.name,
                status: ToolExecutionStatus.awaitingApproval,
                stepId: stepId,
                target: target,
                path: args['path']?.toString(),
                runtime: args['runtime']?.toString(),
              ),
            ),
          );
          awaiting = true;
        case EffectiveToolDecision.allow:
          emit(RunStatus('Running ${call.name}...'));
          outputs.add(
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
            ),
          );
      }
    }
    return (awaiting: awaiting, outputs: outputs);
  }

  /// Saves the tool row, runs [tool] (unless [presetOutput]) and stores the
  /// output. The row exists before the tool runs, so a crash leaves a row
  /// without output that the transcript answers as "interrupted".
  Future<String> _runTool(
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
    bool alreadyApprovedByUser = false,
  }) async {
    final decodedInputArgs = _decodeArgs(input);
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
    if (presetOutput != null || tool == null) {
      final presetText = presetOutput ?? '';
      emit(
        RunToolExecution(
          parseToolOutputMetadata(
            toolCallId: callId,
            toolName: name,
            output: presetText,
            args: decodedInputArgs,
            stepId: stepId,
            target: target,
            isDeniedPreset:
                presetText.contains('Permission denied') ||
                presetText.startsWith('User denied'),
          ),
        ),
      );
      return presetText;
    }

    emit(
      RunToolExecution(
        ToolExecutionMetadata(
          toolCallId: callId,
          toolName: name,
          status: ToolExecutionStatus.running,
          stepId: stepId,
          target: target,
          path: decodedInputArgs['path']?.toString(),
          runtime: decodedInputArgs['runtime']?.toString(),
        ),
      ),
    );

    final watch = Stopwatch()..start();
    String output;
    void Function()? registeredCancel;
    try {
      if (tools is ContextualToolHost) {
        final host = tools as ContextualToolHost;
        output = await host.executeWithContext(
          endpoint,
          tool,
          decodedInputArgs,
          ToolExecutionContext(
            alreadyApprovedByUser: alreadyApprovedByUser,
            isCancelled: () => _cancelled,
            onAttachImage: _pendingToolImages.add,
            onCancel: (fn) {
              registeredCancel = fn;
              _activeCancels.add(fn);
            },
            onProgressUpdate: (content) async {
              if (_cancelled) return;
              row = row.copyWith(content: content);
              await repository.updateMessage(row);
              emit(RunMessage(row));
            },
            requestApproval:
                ({
                  required String toolName,
                  required String inputJson,
                  String? target,
                }) async {
                  final liveId = 'live_${_uuid.v4()}';
                  final card = await repository.saveMessage(
                    endpointId: endpoint.id,
                    conversationId: conversationId,
                    role: AgentMessageRole.approval,
                    content: toolName,
                    toolCallId: null,
                    toolName: toolName,
                    toolTarget: target,
                    toolInput: inputJson,
                    approvalId: liveId,
                    approvalStatus: ApprovalStatus.pending,
                    stepId: stepId,
                    reasoningJson: reasoningJson,
                  );
                  final completer = Completer<bool>();
                  _liveApprovals[card.id] = (completer: completer, card: card);
                  emit(RunMessage(card));
                  try {
                    return await completer.future;
                  } finally {
                    _liveApprovals.remove(card.id);
                  }
                },
          ),
        );
      } else if (tools is LocalToolsHost) {
        output = await (tools as LocalToolsHost).executeForEndpoint(
          endpoint,
          tool,
          decodedInputArgs,
        );
      } else {
        output = await tools.execute(tool, decodedInputArgs);
      }
    } catch (e) {
      output = 'Tool execution error: $e';
    } finally {
      watch.stop();
      if (registeredCancel != null) {
        _activeCancels.remove(registeredCancel);
      }
    }
    if (_cancelled && output.isEmpty) output = 'Cancelled by the user.';
    row = row.copyWith(toolOutput: output);
    await repository.updateMessage(row);
    emit(RunMessage(row));
    emit(
      RunToolExecution(
        parseToolOutputMetadata(
          toolCallId: callId,
          toolName: name,
          output: output,
          args: decodedInputArgs,
          stepId: stepId,
          target: target,
          measuredDurationMs: watch.elapsedMilliseconds,
        ),
      ),
    );
    return output;
  }

  /// Parses structured tool outputs (`fs_edit`, `fs_write`, `sandbox_exec`,
  /// `sandbox_test_ui`, `noklyr_preview_render`, or VFS errors) into
  /// typed Timeline metadata.
  static ToolExecutionMetadata parseToolOutputMetadata({
    required String toolCallId,
    required String toolName,
    required String output,
    Map<String, dynamic> args = const {},
    String? stepId,
    String? target,
    int? measuredDurationMs,
    bool isDeniedPreset = false,
  }) {
    final trimmed = output.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final rawStatus = decoded['status']?.toString().trim().toLowerCase();
          final errCode =
              (decoded['error_code'] ?? decoded['code'])?.toString();
          final timedOut = decoded['timedOut'] == true || decoded['timed_out'] == true;
          final cancelled = decoded['cancelled'] == true;
          final okFlag = decoded['ok'];

          final ToolExecutionStatus status;
          if (rawStatus == 'timeout' || timedOut) {
            status = ToolExecutionStatus.timeout;
          } else if (rawStatus == 'cancelled' || cancelled) {
            status = ToolExecutionStatus.cancelled;
          } else if (rawStatus == 'denied' ||
              errCode == VfsErrorCode.policyBlocked.name ||
              isDeniedPreset) {
            status = ToolExecutionStatus.denied;
          } else if (rawStatus == 'awaiting_user' ||
              rawStatus == 'awaiting_user_input') {
            // Plan Mode `ask_user`: waiting on the user, not a failure.
            status = ToolExecutionStatus.awaitingApproval;
          } else if (rawStatus == 'ok' ||
              (rawStatus == null && okFlag != false && decoded['error'] == null)) {
            status = ToolExecutionStatus.ok;
          } else {
            status = ToolExecutionStatus.error;
          }

          String? screenshotPath =
              decoded['screenshot_path']?.toString() ??
              decoded['screenshot_vfs_path']?.toString();
          final savedShot = decoded['saved_screenshot_artifact'];
          if ((screenshotPath == null || screenshotPath.isEmpty) &&
              savedShot is Map) {
            screenshotPath =
                savedShot['ref_uri']?.toString() ?? savedShot['name']?.toString();
          }

          return ToolExecutionMetadata(
            toolCallId: toolCallId,
            toolName: toolName,
            status: status,
            stepId: stepId,
            target: target,
            path: decoded['path']?.toString() ?? args['path']?.toString(),
            diff: decoded['diff']?.toString(),
            screenshotPath: screenshotPath,
            runtime: decoded['runtime']?.toString() ?? args['runtime']?.toString(),
            errorCode: errCode,
            errorMessage: decoded['error']?.toString(),
            durationMs:
                (decoded['duration_ms'] as num?)?.toInt() ?? measuredDurationMs,
            truncated:
                decoded['truncated'] == true || decoded['console_truncated'] == true,
          );
        }
      } catch (_) {}
    }

    final ToolExecutionStatus fallbackStatus;
    String? fallbackErrCode;
    String? fallbackErrMsg;
    if (isDeniedPreset ||
        trimmed.startsWith('Permission denied') ||
        trimmed.startsWith('User denied')) {
      fallbackStatus = ToolExecutionStatus.denied;
      fallbackErrCode = VfsErrorCode.policyBlocked.name;
      fallbackErrMsg = trimmed;
    } else if (trimmed == 'Cancelled by the user.') {
      fallbackStatus = ToolExecutionStatus.cancelled;
      fallbackErrMsg = trimmed;
    } else if (trimmed.startsWith('Error:') ||
        trimmed.startsWith('Tool execution error:')) {
      fallbackStatus = ToolExecutionStatus.error;
      fallbackErrMsg = trimmed;
    } else {
      fallbackStatus = ToolExecutionStatus.ok;
    }

    return ToolExecutionMetadata(
      toolCallId: toolCallId,
      toolName: toolName,
      status: fallbackStatus,
      stepId: stepId,
      target: target,
      path: args['path']?.toString(),
      runtime: args['runtime']?.toString(),
      errorCode: fallbackErrCode,
      errorMessage: fallbackErrMsg,
      durationMs: measuredDurationMs,
    );
  }

  static Map<String, dynamic> _decodeArgs(String raw) {
    try {
      final d = jsonDecode(raw);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return {};
  }
}
