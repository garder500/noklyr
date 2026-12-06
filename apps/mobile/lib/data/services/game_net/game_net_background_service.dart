import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Coordinates Android Foreground Service promotion, WakeLock retention,
/// lifecycle resume nudges, and native share-sheet invocation so hosted
/// multiplayer sessions stay alive when switching apps to send the invite link.
class GameNetBackgroundService with WidgetsBindingObserver {
  GameNetBackgroundService({
    MethodChannel? channel,
    this.startNative,
    this.updateNative,
    this.stopNative,
    this.shareTextNative,
    bool? enablePlatformChannel,
  }) : _channel = channel ?? _defaultChannel,
       _enablePlatformChannel =
           enablePlatformChannel ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    if (_enablePlatformChannel &&
        startNative == null &&
        updateNative == null &&
        stopNative == null) {
      try {
        _channel.setMethodCallHandler(_handleNativeCall);
      } catch (_) {
        // Ignore when running without a binary messenger in pure Dart tests.
      }
    }
  }

  static const MethodChannel _defaultChannel = MethodChannel(
    'com.noklyr.app/game_net_bg',
  );

  final MethodChannel _channel;
  final Future<void> Function(String title, String status)? startNative;
  final Future<void> Function(String title, String status)? updateNative;
  final Future<void> Function()? stopNative;
  final Future<bool> Function(String text, String subject)? shareTextNative;
  final bool _enablePlatformChannel;

  bool _attachedObserver = false;
  bool _active = false;
  String _lastTitle = '';
  String _lastStatus = '';

  /// Called when the user taps "Terminer" in the ongoing Android notification.
  VoidCallback? onStopRequested;

  /// Called when the app returns to the foreground so transports can probe/reconnect.
  VoidCallback? onAppResumed;

  bool get isActive => _active;

  void _ensureObserverAttached() {
    if (_attachedObserver) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _attachedObserver = true;
    } catch (_) {
      // WidgetsBinding may not be initialized in pure Dart unit tests.
    }
  }

  void _detachObserver() {
    if (!_attachedObserver) return;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {
      // Ignore if binding was already torn down.
    }
    _attachedObserver = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onAppResumed?.call();
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onStopRequested') {
      onStopRequested?.call();
    }
    return null;
  }

  Future<void> startHosting({
    required String title,
    required String status,
  }) async {
    _ensureObserverAttached();
    final cleanTitle = title.trim().isEmpty ? 'Partie hébergée' : title.trim();
    final cleanStatus = status.trim().isEmpty
        ? 'Relais actif en arrière-plan'
        : status.trim();
    _active = true;
    _lastTitle = cleanTitle;
    _lastStatus = cleanStatus;

    if (startNative != null) {
      await startNative!(cleanTitle, cleanStatus);
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('start', {
        'title': cleanTitle,
        'status': cleanStatus,
      });
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> updateHosting({
    required String title,
    required String status,
  }) async {
    if (!_active) return;
    final cleanTitle = title.trim().isEmpty ? _lastTitle : title.trim();
    final cleanStatus = status.trim();
    if (cleanStatus.isEmpty ||
        (cleanTitle == _lastTitle && cleanStatus == _lastStatus)) {
      return;
    }
    _lastTitle = cleanTitle;
    _lastStatus = cleanStatus;

    if (updateNative != null) {
      await updateNative!(cleanTitle, cleanStatus);
      return;
    }
    if (!_enablePlatformChannel) return;
    try {
      await _channel.invokeMethod<void>('update', {
        'title': cleanTitle,
        'status': cleanStatus,
      });
    } on MissingPluginException {
      // Non-Android / unit tests.
    } catch (_) {}
  }

  Future<void> stopHosting() async {
    _detachObserver();
    if (!_active) return;
    _active = false;
    _lastTitle = '';
    _lastStatus = '';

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

  Future<bool> shareInvite({
    required String text,
    String subject = '',
  }) async {
    if (shareTextNative != null) {
      return shareTextNative!(text, subject);
    }
    return shareInviteText(
      text: text,
      subject: subject,
      channel: _channel,
      enablePlatformChannel: _enablePlatformChannel,
    );
  }

  /// Convenience helper usable from UI views (e.g. [GameNetSheet]) without
  /// altering [GameNetSession]'s public surface.
  static Future<bool> shareInviteLink({
    required String url,
    required String gameTitle,
    MethodChannel? channel,
  }) {
    final cleanTitle = gameTitle.trim();
    final subject = cleanTitle.isEmpty
        ? 'Rejoindre ma partie Noklyr'
        : 'Rejoindre "$cleanTitle" sur Noklyr';
    final text = cleanTitle.isEmpty
        ? url
        : 'Rejoins ma partie de $cleanTitle sur Noklyr :\n$url';
    return shareInviteText(
      text: text,
      subject: subject,
      channel: channel ?? _defaultChannel,
    );
  }

  static Future<bool> shareInviteText({
    required String text,
    String subject = '',
    MethodChannel? channel,
    bool? enablePlatformChannel,
  }) async {
    final enabled = enablePlatformChannel ??
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
    if (!enabled || text.trim().isEmpty) return false;
    try {
      final ok = await (channel ?? _defaultChannel).invokeMethod<bool>(
        'shareText',
        {
          'text': text,
          'subject': subject,
        },
      );
      return ok == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    onStopRequested = null;
    onAppResumed = null;
    _detachObserver();
    if (_enablePlatformChannel &&
        startNative == null &&
        updateNative == null &&
        stopNative == null) {
      try {
        _channel.setMethodCallHandler(null);
      } catch (_) {}
    }
  }
}
