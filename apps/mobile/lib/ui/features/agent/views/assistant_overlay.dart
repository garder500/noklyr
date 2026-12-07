import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/assistant_overlay_panels.dart';
import 'package:noklyr/ui/features/agent/widgets/assistant_status_badge.dart';

/// Opens the visible assistant surface for Android's assist gesture, wake word
/// or `ACTION_ASSIST`. The sheet always shows what happens: it listens, sends,
/// renders the answer, or explains that no assistant is configured.
///
/// Completes when the sheet is fully dismissed — including its exit animation —
/// so the caller can reveal the Agent tab without rebuilding the shell under a
/// route that is still animating (that race red-screens with
/// `_dependents.isEmpty`).
Future<void> showAssistantOverlay(
  BuildContext context, {
  required AgentViewModel viewModel,
  required WakeWordService? wakeWordService,
  required MlKitToolsService? mlKitToolsService,
  String? initialPrompt,
}) async {
  final cs = Theme.of(context).colorScheme;
  final navigator = Navigator.of(context);
  final route = ModalBottomSheetRoute<void>(
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: cs.surface,
    modalBarrierColor: Colors.black.withValues(alpha: 0.5),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => AssistantOverlay(
      viewModel: viewModel,
      wakeWordService: wakeWordService,
      mlKitToolsService: mlKitToolsService,
      initialPrompt: initialPrompt,
    ),
  );
  await navigator.push(route);
  await route.completed;
}

/// Bottom-sheet body: one spoken turn, from microphone to rendered answer.
class AssistantOverlay extends StatefulWidget {
  const AssistantOverlay({
    super.key,
    required this.viewModel,
    required this.wakeWordService,
    required this.mlKitToolsService,
    this.initialPrompt,
  });

  final AgentViewModel viewModel;
  final WakeWordService? wakeWordService;
  final MlKitToolsService? mlKitToolsService;
  final String? initialPrompt;

  @override
  State<AssistantOverlay> createState() => _AssistantOverlayState();
}

class _AssistantOverlayState extends State<AssistantOverlay> {
  static const _locales = ['fr-FR', 'en-US'];

  AssistantPhase _phase = AssistantPhase.idle;
  String _heard = '';
  String _reply = '';
  String? _errorMessage;
  bool _closing = false;
  bool _sawStreaming = false;
  Completer<void>? _runDone;
  MlKitToolsService? _voice;

  AgentViewModel get _vm => widget.viewModel;

  /// Without an assistant and a thread `sendPrompt` silently returns, so the
  /// sheet refuses to open the microphone at all in that case.
  bool get _canAnswer =>
      _vm.selectedEndpoint != null && _vm.selectedConversation != null;

  @override
  void initState() {
    super.initState();
    _vm.addListener(_onViewModelChanged);
    final prompt = _resolveInitialPrompt();
    if (!_canAnswer) {
      _phase = AssistantPhase.noAssistant;
      _heard = prompt;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      prompt.isEmpty ? _startListening() : _dispatch(prompt);
    });
  }

  @override
  void dispose() {
    _vm.removeListener(_onViewModelChanged);
    super.dispose();
  }

  /// Only the explicit prompt the shell passes: the one-shot trigger belongs to
  /// NoklyrShell, and claiming it here would empty it for the owner.
  String _resolveInitialPrompt() {
    return (widget.initialPrompt ?? '').trim();
  }

  void _onViewModelChanged() {
    if (!mounted) return;
    if (_vm.isStreaming) {
      _sawStreaming = true;
      return;
    }
    final done = _runDone;
    if (done != null && !done.isCompleted && _sawStreaming) done.complete();
  }

  Future<void> _startListening() async {
    if (!mounted || _closing) return;
    if (!_canAnswer) {
      setState(() => _phase = AssistantPhase.noAssistant);
      return;
    }
    final voice = _voice ??= widget.mlKitToolsService ?? MlKitToolsService();
    final speechLocale = context.speechLocale;
    setState(() {
      _phase = AssistantPhase.listening;
      _errorMessage = null;
    });

    String transcript;
    try {
      transcript = (await voice.listenOnce(
        locale: speechLocale,
        allowedLocales: _locales,
      )).trim();
    } catch (error) {
      if (!mounted || _closing) return;
      setState(() {
        _phase = AssistantPhase.error;
        _errorMessage = assistantVoiceErrorMessage(error, context: context);
      });
      return;
    }
    if (!mounted || _closing) return;
    if (transcript.isEmpty) {
      setState(() => _phase = AssistantPhase.idle);
      return;
    }
    await _dispatch(transcript);
  }

  Future<void> _stopListening() async {
    try {
      await _voice?.stopListening();
    } catch (_) {
      // Cancelling a recognizer must never surface an error to the user.
    }
    if (!mounted || _closing) return;
    setState(() => _phase = AssistantPhase.idle);
  }

  Future<void> _dispatch(String raw) async {
    final prompt = raw.trim();
    if (!mounted || _closing || prompt.isEmpty) return;
    if (!_canAnswer) {
      // Never drop what the user said: keep it visible next to the CTA.
      setState(() {
        _heard = prompt;
        _phase = AssistantPhase.noAssistant;
      });
      return;
    }

    _runDone = Completer<void>();
    _sawStreaming = false;
    setState(() {
      _heard = prompt;
      _reply = '';
      _errorMessage = null;
      _phase = AssistantPhase.thinking;
    });

    try {
      await _vm.sendPrompt(prompt);
      if (!mounted || _closing) return;
      if (_vm.isStreaming) {
        await _runDone!.future.timeout(
          const Duration(minutes: 3),
          onTimeout: () {},
        );
        if (!mounted || _closing) return;
      }
    } catch (error) {
      if (!mounted || _closing) return;
      setState(() {
        _phase = AssistantPhase.error;
        _errorMessage = context.tr(
          'Échec de l’envoi : $error',
          'Send failed: $error',
        );
      });
      return;
    }
    _settle();
  }

  /// Reads the finished turn from the view model: error first, then the answer.
  void _settle() {
    final error = _vm.error?.trim() ?? '';
    final answer = error.isEmpty ? _lastAssistantMessage() : '';
    setState(() {
      if (error.isNotEmpty) {
        _phase = AssistantPhase.error;
        _errorMessage = error;
      } else if (answer.isEmpty) {
        _phase = AssistantPhase.error;
        _errorMessage = context.tr(
          'L’assistant n’a renvoyé aucune réponse.',
          'The assistant returned no reply.',
        );
      } else {
        _reply = answer;
        _phase = AssistantPhase.answered;
      }
    });
  }

  String _lastAssistantMessage() {
    for (final message in _vm.messages.reversed) {
      if (message.role != AgentMessageRole.assistant) continue;
      final text = message.content.trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<void> _retry() =>
      _heard.trim().isEmpty ? _startListening() : _dispatch(_heard);

  Future<void> _newQuestion() async {
    setState(() {
      _heard = '';
      _reply = '';
      _errorMessage = null;
      _phase = AssistantPhase.idle;
    });
    await _startListening();
  }

  Future<void> _stopThinking() async {
    try {
      await _vm.stopStreaming();
    } catch (_) {
      // A failed stop must still release the UI.
    }
    if (!mounted || _closing) return;
    setState(() => _phase = AssistantPhase.idle);
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      // Bottom inset (gesture nav bar / notch) is NOT covered by
      // useSafeArea on the route: it only guards the top edge. Without this the
      // action row sits under the system bar.
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: ListenableBuilder(
          listenable: _vm,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AssistantHeader(phase: _phase, onClose: _close),
                const SizedBox(height: 8),
                Expanded(
                  child: AssistantTurnPanel(
                    phase: _phase,
                    heard: _heard,
                    reply: _reply,
                    errorMessage: _errorMessage,
                    assistantLabel: (_vm.selectedEndpoint?.label ?? '').trim(),
                    streamingStatus: _vm.streamingStatus?.trim() ?? '',
                    onMic: _startListening,
                    onStopListening: _stopListening,
                    onStopThinking: _stopThinking,
                    onRetry: _retry,
                    onNewQuestion: _newQuestion,
                    onClose: _close,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
