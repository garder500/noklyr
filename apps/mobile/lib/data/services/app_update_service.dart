import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Lifecycle states for Google Play In-App Updates.
enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  downloaded,
  unsupported,
  error,
}

/// Manages Play Store In-App Update checks, flexible background downloads, and
/// restart-to-install prompts via `com.noklyr.app/app_update`.
class AppUpdateService extends ChangeNotifier {
  AppUpdateService({
    MethodChannel? channel,
    this.isAndroidOverride,
    this.defaultVersionName = '1.1.0',
    this.defaultVersionCode = 2,
  }) : _channel = channel ?? const MethodChannel(_channelName) {
    _installedVersionName = defaultVersionName;
    _installedVersionCode = defaultVersionCode;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String _channelName = 'com.noklyr.app/app_update';

  final MethodChannel _channel;
  final bool? isAndroidOverride;
  final String defaultVersionName;
  final int defaultVersionCode;

  AppUpdateStatus _status = AppUpdateStatus.idle;
  late String _installedVersionName;
  late int _installedVersionCode;
  int? _availableVersionCode;
  int _bytesDownloaded = 0;
  int _totalBytesToDownload = 0;
  String? _lastError;
  bool _bannerDismissed = false;
  bool _disposed = false;

  AppUpdateStatus get status => _status;
  String get installedVersionName => _installedVersionName;
  int get installedVersionCode => _installedVersionCode;
  int? get availableVersionCode => _availableVersionCode;
  int get bytesDownloaded => _bytesDownloaded;
  int get totalBytesToDownload => _totalBytesToDownload;
  String? get lastError => _lastError;
  bool get bannerDismissed => _bannerDismissed;

  double? get downloadProgress {
    if (_totalBytesToDownload <= 0) return null;
    return (_bytesDownloaded / _totalBytesToDownload).clamp(0.0, 1.0);
  }

  bool get _isAndroid =>
      isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (_disposed || call.method != 'onInstallState') return null;
    final raw = call.arguments;
    if (raw is! Map) return null;
    final args = Map<String, dynamic>.from(raw);
    final nativeStatus = args['status']?.toString();
    switch (nativeStatus) {
      case 'pending':
      case 'downloading':
        _status = AppUpdateStatus.downloading;
        _bytesDownloaded = (args['bytesDownloaded'] as num?)?.toInt() ?? 0;
        _totalBytesToDownload =
            (args['totalBytesToDownload'] as num?)?.toInt() ?? 0;
        _lastError = null;
      case 'downloaded':
        _status = AppUpdateStatus.downloaded;
        _bannerDismissed = false;
        _lastError = null;
      case 'installed':
        _status = AppUpdateStatus.upToDate;
        _bytesDownloaded = 0;
        _totalBytesToDownload = 0;
        _lastError = null;
      case 'canceled':
        if (_availableVersionCode != null) {
          _status = AppUpdateStatus.available;
        } else {
          _status = AppUpdateStatus.idle;
        }
      case 'failed':
        final code = (args['installErrorCode'] as num?)?.toInt();
        _status = AppUpdateStatus.error;
        _lastError = code != null ? 'Install error ($code)' : 'Install failed';
      default:
        break;
    }
    _safeNotify();
    return null;
  }

  /// Queries Android `PackageInfo` for `versionName` and `versionCode`.
  Future<void> loadInstalledVersion() async {
    if (!_isAndroid) return;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getAppVersion',
      );
      if (_disposed || raw == null) return;
      final name = raw['versionName']?.toString().trim();
      final code = (raw['versionCode'] as num?)?.toInt();
      if (name != null && name.isNotEmpty) {
        _installedVersionName = name;
      }
      if (code != null && code > 0) {
        _installedVersionCode = code;
      }
      _safeNotify();
    } catch (_) {
      // Fall back silently to pubspec defaults when platform info is absent.
    }
  }

  /// Checks Google Play for an available update (`silent: true` suppresses errors).
  Future<AppUpdateStatus> checkForUpdate({bool silent = true}) async {
    if (_disposed) return _status;
    await loadInstalledVersion();
    if (!_isAndroid) {
      _status = AppUpdateStatus.unsupported;
      _safeNotify();
      return _status;
    }

    _status = AppUpdateStatus.checking;
    _lastError = null;
    _safeNotify();

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('checkUpdate');
      if (_disposed) return _status;
      if (raw == null || raw['supported'] != true) {
        _status = AppUpdateStatus.unsupported;
        _lastError = raw?['error']?.toString();
        _safeNotify();
        return _status;
      }

      final availCode = (raw['availableVersionCode'] as num?)?.toInt();
      if (availCode != null && availCode > 0) {
        _availableVersionCode = availCode;
      }

      if (raw['downloaded'] == true) {
        _status = AppUpdateStatus.downloaded;
        _bannerDismissed = false;
      } else if (raw['available'] == true || raw['inProgress'] == true) {
        _status = AppUpdateStatus.available;
        _bannerDismissed = false;
      } else {
        _status = AppUpdateStatus.upToDate;
      }
      _safeNotify();
      return _status;
    } catch (e) {
      if (_disposed) return _status;
      _status = silent ? AppUpdateStatus.unsupported : AppUpdateStatus.error;
      _lastError = e.toString();
      _safeNotify();
      return _status;
    }
  }

  /// Starts Play Store flexible download flow (falls back to immediate if required).
  Future<bool> startFlexibleUpdate() async {
    if (_disposed || !_isAndroid) return false;
    try {
      final started = await _channel.invokeMethod<bool>('startUpdate', const {
        'mode': 'flexible',
      });
      if (_disposed) return false;
      if (started == true && _status == AppUpdateStatus.available) {
        _status = AppUpdateStatus.downloading;
        _safeNotify();
      }
      return started == true;
    } catch (e) {
      if (!_disposed) {
        _status = AppUpdateStatus.error;
        _lastError = e.toString();
        _safeNotify();
      }
      return false;
    }
  }

  /// Completes a downloaded Play Store flexible update (restarts the app).
  Future<void> completeUpdate() async {
    if (_disposed || !_isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('completeUpdate');
    } catch (e) {
      if (!_disposed) {
        _status = AppUpdateStatus.error;
        _lastError = e.toString();
        _safeNotify();
      }
    }
  }

  void dismissBanner() {
    if (_bannerDismissed) return;
    _bannerDismissed = true;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
