import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ActiveModelDownload {
  const ActiveModelDownload({
    required this.downloadId,
    required this.fileName,
    required this.modelName,
    required this.targetPath,
    this.status = 'pending',
    this.bytesDownloaded = 0,
    this.bytesTotal = 0,
  });

  final int downloadId;
  final String fileName;
  final String modelName;
  final String targetPath;
  final String status;
  final int bytesDownloaded;
  final int bytesTotal;

  double get progress =>
      bytesTotal > 0 ? (bytesDownloaded / bytesTotal).clamp(0.0, 1.0) : 0.0;

  String get progressLabel {
    final dlMb = (bytesDownloaded / (1024 * 1024)).toStringAsFixed(1);
    final totMb =
        bytesTotal > 0 ? (bytesTotal / (1024 * 1024)).toStringAsFixed(0) : '?';
    final pct = bytesTotal > 0 ? ' (${(progress * 100).round()}%)' : '';
    return '$dlMb / $totMb MB$pct · running in background';
  }

  ActiveModelDownload copyWith({
    String? status,
    int? bytesDownloaded,
    int? bytesTotal,
  }) =>
      ActiveModelDownload(
        downloadId: downloadId,
        fileName: fileName,
        modelName: modelName,
        targetPath: targetPath,
        status: status ?? this.status,
        bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
        bytesTotal: bytesTotal ?? this.bytesTotal,
      );
}

/// Singleton background model download manager backed by Android's native `DownloadManager`.
/// Downloads continue even when leaving the screen, switching apps, or locking the phone,
/// with a native Android system notification progress bar.
class LocalModelDownloadManager extends ChangeNotifier {
  LocalModelDownloadManager._();
  static final LocalModelDownloadManager instance =
      LocalModelDownloadManager._();

  static const _channel = MethodChannel('com.noklyr.app/local_llm');

  ActiveModelDownload? _active;
  ActiveModelDownload? get active => _active;

  Map<String, String> _installed = const {};
  Map<String, String> get installed => _installed;

  Map<String, int> _installedSizes = const {};
  Map<String, int> get installedSizes => _installedSizes;

  String? _lastError;
  String? get lastError => _lastError;

  Timer? _pollTimer;

  Future<void> refreshInstalled() async {
    final merged = <String, String>{};
    final sizes = <String, int>{};
    // 1. Check Android DownloadManager external models dir
    if (Platform.isAndroid) {
      try {
        final nativeMap = await _channel
            .invokeMapMethod<String, String>('listDownloadedModels');
        if (nativeMap != null) merged.addAll(nativeMap);
      } catch (_) {}
    }
    // 2. Also check app documents models/ dir (for Pick File copies)
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'models'));
      if (dir.existsSync()) {
        for (final e in dir.listSync()) {
          if (e is File && e.lengthSync() > 1024 * 1024) {
            merged[p.basename(e.path)] = e.path;
          }
        }
      }
    } catch (_) {}

    for (final entry in merged.entries) {
      try {
        final f = File(entry.value);
        if (f.existsSync()) sizes[entry.key] = f.lengthSync();
      } catch (_) {}
    }

    _installed = merged;
    _installedSizes = sizes;
    notifyListeners();
  }

  Future<void> deleteModel(String path) async {
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod<bool>(
          'deleteDownloadedModel',
          {'path': path},
        );
      } else {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      }
    } catch (e) {
      _lastError = 'Delete failed: $e';
    }
    await refreshInstalled();
  }

  static String formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  }

  Future<void> startBackgroundDownload({
    required String url,
    required String fileName,
    required String modelName,
    String? hfToken,
  }) async {
    if (!Platform.isAndroid) {
      _lastError = 'Background DownloadManager is only supported on Android.';
      notifyListeners();
      return;
    }

    _lastError = null;
    notifyListeners();

    final auth = (hfToken != null && hfToken.trim().isNotEmpty)
        ? (hfToken.trim().startsWith('Bearer ')
            ? hfToken.trim()
            : 'Bearer ${hfToken.trim()}')
        : null;

    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'startDownload',
        {
          'url': url,
          'fileName': fileName,
          'title': modelName,
          'authHeader': ?auth,
        },
      );
      if (res == null) throw Exception('Failed to enqueue download');
      _active = ActiveModelDownload(
        downloadId: (res['downloadId'] as num).toInt(),
        fileName: fileName,
        modelName: modelName,
        targetPath: res['targetPath'].toString(),
        status: 'pending',
      );
      notifyListeners();
      _startPolling();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> cancelActive() async {
    final cur = _active;
    if (cur == null) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      await _channel.invokeMethod<void>(
        'cancelDownload',
        {'downloadId': cur.downloadId},
      );
    } catch (_) {}
    _active = null;
    notifyListeners();
  }

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      final cur = _active;
      if (cur == null) {
        _pollTimer?.cancel();
        return;
      }
      try {
        final info = await _channel.invokeMapMethod<String, dynamic>(
          'queryDownload',
          {'downloadId': cur.downloadId},
        );
        if (info == null) return;
        final status = info['status']?.toString() ?? 'unknown';
        final dl = (info['bytesDownloaded'] as num?)?.toInt() ?? 0;
        final tot = (info['bytesTotal'] as num?)?.toInt() ?? 0;
        final reason = (info['reason'] as num?)?.toInt() ?? 0;

        if (status == 'successful') {
          _pollTimer?.cancel();
          _pollTimer = null;
          _active = null;
          await refreshInstalled();
          return;
        }
        if (status == 'failed' || status == 'not_found') {
          _pollTimer?.cancel();
          _pollTimer = null;
          _active = null;
          _lastError = reason == 401 || reason == 403
              ? 'HTTP $reason: Gemma requires a HuggingFace token (hf_...) after accepting the license on huggingface.co.'
              : 'Background download failed (code $reason).';
          notifyListeners();
          return;
        }

        _active = cur.copyWith(
          status: status,
          bytesDownloaded: dl,
          bytesTotal: tot,
        );
        notifyListeners();
      } catch (_) {}
    });
  }
}
