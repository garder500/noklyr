import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Liens entrants `noklyr://pair?...` (intent Android `ACTION_VIEW`).
///
/// Sert le setup « adb oblige » : le PC lance
/// `adb shell am start -d "noklyr://pair?h=127.0.0.1&p=8765&t=…"` après un
/// `adb reverse`, et l'app s'appaire sans rien faire taper.
class LinkIntakeService extends ChangeNotifier {
  LinkIntakeService({
    MethodChannel? channel,
    this.invoker,
  }) : _channel = channel ?? const MethodChannel('com.noklyr.app/deeplink');

  final MethodChannel _channel;
  final Future<dynamic> Function(String method, Map<String, dynamic>? args)?
  invoker;

  /// Dernier lien reçu non traité (consommé par le shell).
  final ValueNotifier<String?> pendingLink = ValueNotifier(null);
  bool _attached = false;

  Future<dynamic> _call(String method, [Map<String, dynamic>? args]) async {
    final fn = invoker;
    if (fn != null) return fn(method, args);
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<dynamic>(method, args);
  }

  /// Branche le canal natif et récupère un éventuel lien de lancement.
  Future<void> attachChannelHandler() async {
    if (!_attached) {
      _attached = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onLink' && call.arguments is Map) {
          final url = '${(call.arguments as Map)['url'] ?? ''}'.trim();
          if (url.isNotEmpty) _publish(url);
        }
        return null;
      });
    }
    final initial = await _call('getPendingLink');
    if (initial is String && initial.trim().isNotEmpty) {
      _publish(initial.trim());
    }
  }

  void _publish(String url) {
    pendingLink.value = url;
    notifyListeners();
  }

  /// À appeler une fois le lien traité.
  void consume() => pendingLink.value = null;

  /// Injecte un lien comme s'il venait du natif (tests, partage interne).
  @visibleForTesting
  void inject(String url) => _publish(url);
}
