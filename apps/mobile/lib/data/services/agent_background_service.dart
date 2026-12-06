import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/services/notification_service.dart';

/// Coordinates Android Foreground Service promotion, throttled notification
/// updates, interactive Accept/Deny approval notifications, lifecycle tracking,
/// and out-of-app completion alerts so running Agent loops continue reliably
/// when the user leaves Noklyr.
class AgentBackgroundService with WidgetsBindingObserver {
  AgentBackgroundService({
    this.notificationService,
    MethodChannel? channel,
    this.startNative,
    this.updateNative,
    this.stopNative,
    this.showApprovalNative,
    this.cancelApprovalNative,
    this.isBackgroundOverride,
    DateTime Function()? clock,
    this.minUpdateInterval = const Duration(milliseconds: 800),
    bool? enablePlatformChannel,
  }) : _channel = channel ?? const MethodChannel('com.noklyr.app/agent_bg'),
       _clock = clock ?? DateTime.now,
       _enablePlatformChannel =
           enablePlatformChannel ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    if (_enablePlatformChannel) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  static const int completionNotifId = 74102;

  final NotificationService? notificationService;
  final MethodChannel _channel;
  final Future<void> Function(String title, String status)? startNative;
  final Future<void> Function(String title, String status)? updateNative;
  final Future<void> Function()? stopNative;
  final Future<void> Function(
    String approvalMessageId,
    String title,
    String body,
  )? showApprovalNative;
  final Future<void> Function()? cancelApprovalNative;
  final bool Function()? isBackgroundOverride;
  final DateTime Function() _clock;
  final Duration minUpdateInterval;
  final bool _enablePlatformChannel;

  bool _attachedObserver = false;
  bool _inBackground = false;
  bool _active = false;
  bool _approvalPromptActive = false;
  String _currentTitle = 'Noklyr Agent';
  String _lastStatus = '';
  DateTime? _lastUpdateAt;

  /// Invoked when the user taps Stop inside the ongoing foreground notification.
  VoidCallback? onStopRequested;

  /// Invoked when the user taps Accept/Deny directly inside the approval notification.
  Future<void> Function(String approvalMessageId, bool approved)?
      onApprovalDecision;

  /// Invoked when the app returns to foreground so UI state can resync from DB.
  VoidCallback? onAppResumed;

  bool get isPlatformActive => _enablePlatformChannel;
  bool get isActive => _active;
  bool get hasActiveApprovalPrompt => _approvalPromptActive;
  bool get isAppInBackground => isBackgroundOverride?.call() ?? _inBackground;

  void attachLifecycleObserver() {
    if (_attachedObserver) return;
    WidgetsBinding.instance.addObserver(this);
    _attachedObserver = true;
  }

  void detachLifecycleObserver() {
    if (!_attachedObserver) return;
    WidgetsBinding.instance.removeObserver(this);
    _attachedObserver = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        _inBackground = true;
      case AppLifecycleState.resumed:
        _inBackground = false;
        notificationService?.cancel(completionNotifId);
        cancelApprovalPrompt();
        onAppResumed?.call();
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onStopRequested') {
      onStopRequested?.call();
    } else if (call.method == 'onApprovalDecision') {
      final args = call.arguments;
      if (args is Map) {
        final msgId = args['approvalMessageId']?.toString() ?? '';
        final approved = args['approved'] == true;
        _approvalPromptActive = false;
        if (msgId.isNotEmpty) {
          await onApprovalDecision?.call(msgId, approved);
        }
      }
    }
    return null;
  }

  Future<void> startRun({
    required String assistantLabel,
    String? status,
  }) async {
    final cleanLabel =
        assistantLabel.trim().isEmpty ? 'Agent' : assistantLabel.trim();
    _active = true;
    _approvalPromptActive = false;
    _currentTitle = 'Noklyr · $cleanLabel';
    _lastStatus = (status ?? 'Réflexion en cours…').trim();
    _lastUpdateAt = _clock();

    await notificationService?.cancel(completionNotifId);

    if (startNative != null) {
      await startNative!(_currentTitle, _lastStatus);
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('start', {
        'title': _currentTitle,
        'status': _lastStatus,
      });
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> updateStatus(String status, {bool force = false}) async {
    if (!_active) return;
    final clean = status.trim();
    if (clean.isEmpty || clean == _lastStatus) return;

    final now = _clock();
    if (!force &&
        _lastUpdateAt != null &&
        now.difference(_lastUpdateAt!) < minUpdateInterval) {
      return;
    }

    _lastStatus = clean;
    _lastUpdateAt = now;

    if (updateNative != null) {
      await updateNative!(_currentTitle, clean);
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('update', {
        'title': _currentTitle,
        'status': clean,
      });
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> showApprovalPrompt({
    required String assistantLabel,
    required String approvalMessageId,
    required String toolName,
    String? inputPreview,
  }) async {
    if (!isAppInBackground || approvalMessageId.trim().isEmpty) return;
    final cleanLabel =
        assistantLabel.trim().isEmpty ? 'Agent' : assistantLabel.trim();
    final title = 'Accord requis · $cleanLabel';
    final compactArgs = summarizePreview(inputPreview ?? '', maxChars: 110);
    final body = compactArgs.isEmpty ? toolName : '$toolName · $compactArgs';

    _approvalPromptActive = true;

    if (showApprovalNative != null) {
      await showApprovalNative!(approvalMessageId, title, body);
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('showApproval', {
        'approvalMessageId': approvalMessageId,
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> cancelApprovalPrompt() async {
    if (!_approvalPromptActive) return;
    _approvalPromptActive = false;

    if (cancelApprovalNative != null) {
      await cancelApprovalNative!();
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('cancelApproval');
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> stopRun() async {
    if (!_active && _lastStatus.isEmpty) return;
    _active = false;
    _lastStatus = '';
    _lastUpdateAt = null;

    if (stopNative != null) {
      await stopNative!();
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> finishRun({
    required String assistantLabel,
    required RunOutcome outcome,
    String? preview,
    String? errorMessage,
  }) async {
    await stopRun();
    if (!isAppInBackground || outcome == RunOutcome.stopped) return;
    if (outcome == RunOutcome.awaitingApproval && _approvalPromptActive) {
      return;
    }

    final cleanLabel =
        assistantLabel.trim().isEmpty ? 'Agent' : assistantLabel.trim();

    late final String title;
    late final String body;

    switch (outcome) {
      case RunOutcome.completed:
        title = 'Noklyr · $cleanLabel';
        final compact = summarizePreview(preview ?? '');
        body = compact.isEmpty ? 'Réponse prête.' : compact;
      case RunOutcome.awaitingApproval:
        title = 'Approbation requise · $cleanLabel';
        body = 'Un outil attend votre confirmation pour continuer.';
      case RunOutcome.awaitingUserInput:
        title = 'Question en attente · $cleanLabel';
        body = 'L’agent attend votre réponse pour continuer le plan.';
      case RunOutcome.error:
      case RunOutcome.timeout:
      case RunOutcome.loopDetected:
      case RunOutcome.stepLimit:
        title = 'Exécution interrompue · $cleanLabel';
        final err = summarizePreview(errorMessage ?? '');
        body = err.isNotEmpty
            ? err
            : switch (outcome) {
                RunOutcome.timeout => 'Délai d’inactivité dépassé.',
                RunOutcome.loopDetected => 'Boucle répétitive arrêtée.',
                RunOutcome.stepLimit => 'Limite d’étapes atteinte.',
                _ => 'Erreur pendant l’exécution de l’agent.',
              };
      case RunOutcome.stopped:
        return;
    }

    await notificationService?.showNow(
      id: completionNotifId,
      title: title,
      body: body,
    );
  }

  /// Strips Markdown punctuation and whitespace into a compact single-line alert.
  static String summarizePreview(String raw, {int maxChars = 160}) {
    if (raw.trim().isEmpty) return '';
    var clean = raw
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' [code] ')
        .replaceAll(RegExp(r'[`*_#>\[\]]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.length <= maxChars) return clean;
    return '${clean.substring(0, maxChars - 1)}…';
  }
}
