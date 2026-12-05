import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Metadata for a temporary file copied from an Android Share (`ACTION_SEND`).
class SharedAttachmentFile {
  const SharedAttachmentFile({
    required this.name,
    required this.mimeType,
    required this.path,
    required this.isImage,
  });

  factory SharedAttachmentFile.fromMap(Map<dynamic, dynamic> raw) {
    return SharedAttachmentFile(
      name: raw['name']?.toString() ?? 'shared_file',
      mimeType: raw['mimeType']?.toString() ?? 'application/octet-stream',
      path: raw['path']?.toString() ?? '',
      isImage: raw['isImage'] == true,
    );
  }

  final String name;
  final String mimeType;
  final String path;
  final bool isImage;
}

/// Content delivered when the user shares text, links, images, or files to Noklyr.
class SharedIntakePayload {
  const SharedIntakePayload({
    this.subject = '',
    this.text = '',
    this.files = const [],
  });

  factory SharedIntakePayload.fromMap(Map<dynamic, dynamic> raw) {
    final rawFiles = raw['files'];
    final files = rawFiles is List
        ? [
            for (final item in rawFiles.whereType<Map>())
              SharedAttachmentFile.fromMap(item),
          ]
        : const <SharedAttachmentFile>[];
    return SharedIntakePayload(
      subject: raw['subject']?.toString().trim() ?? '',
      text: raw['text']?.toString().trim() ?? '',
      files: files,
    );
  }

  final String subject;
  final String text;
  final List<SharedAttachmentFile> files;

  bool get isEmpty => subject.isEmpty && text.isEmpty && files.isEmpty;

  String get composedText {
    if (subject.isEmpty) return text;
    if (text.isEmpty) return subject;
    if (text.toLowerCase().contains(subject.toLowerCase())) return text;
    return '$subject\n$text';
  }
}

/// Dart coordinator for `com.noklyr.app/share_intake` (`ACTION_SEND` /
/// `ACTION_SEND_MULTIPLE`), routing incoming shares to the Agent composer.
class ShareIntakeService extends ChangeNotifier {
  ShareIntakeService({
    MethodChannel? channel,
    this.invoker,
  }) : _channel = channel ?? const MethodChannel('com.noklyr.app/share_intake');

  final MethodChannel _channel;
  final Future<dynamic> Function(String method, Map<String, dynamic>? args)?
      invoker;

  final ValueNotifier<SharedIntakePayload?> pendingShare = ValueNotifier(null);
  bool _handlerAttached = false;

  Future<dynamic> _call(String method, [Map<String, dynamic>? args]) async {
    final fn = invoker;
    if (fn != null) return fn(method, args);
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<dynamic>(method, args);
  }

  void attachChannelHandler() {
    if (_handlerAttached) return;
    _handlerAttached = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShareReceived' && call.arguments is Map) {
        final payload =
            SharedIntakePayload.fromMap(call.arguments as Map<dynamic, dynamic>);
        if (!payload.isEmpty) {
          pendingShare.value = payload;
          notifyListeners();
        }
      }
      return true;
    });
  }

  /// Consomme un partage en attente ; retourne le payload pour que l'appelant
  /// puisse basculer d'onglet même si la vue Agent l'a déjà pris (démarrage à
  /// froid : la valeur peut précéder les abonnements).
  Future<SharedIntakePayload?> checkPendingShare() async {
    try {
      final raw = await _call('consumePendingShare');
      if (raw is Map && raw.isNotEmpty) {
        final payload = SharedIntakePayload.fromMap(raw);
        if (!payload.isEmpty) {
          pendingShare.value = payload;
          notifyListeners();
          return payload;
        }
      }
    } on MissingPluginException {
      // Safe no-op in non-Android / unit tests.
    } catch (_) {
      // Ignore bridge errors at startup.
    }
    return pendingShare.value;
  }

  SharedIntakePayload? takePendingShare() {
    final payload = pendingShare.value;
    if (payload != null) {
      pendingShare.value = null;
    }
    return payload;
  }

  @override
  void dispose() {
    pendingShare.dispose();
    super.dispose();
  }
}
