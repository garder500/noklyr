import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Configuration globale des tests de l'app.
///
/// Flutter charge ce fichier avant CHAQUE fichier de `test/`. Il installe un
/// faux keystore pour `flutter_secure_storage` : sans lui, tout
/// `await FlutterSecureStorage.read(...)` reste en suspens sous le temps factice
/// d'un `testWidgets` (le canal de plateforme n'a pas de répondant), ce qui fai-
/// sait pendre `AgentViewModel.initialize()` jusqu'au timeout de 10 minutes du
/// harness — symptôme trompeur, sans rapport avec le test fautif.
///
/// Effet : les préférences (`AgentPreferences`) lisent un dictionnaire mémoire.
/// Aucun secret réel n'est jamais touché, et aucun test n'a besoin de doubler le
/// ViewModel.
Future<void> testExecutable(Future<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final store = <String, String>{};

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        final args = (call.arguments as Map?) ?? const <String, dynamic>{};
        final key = args['key']?.toString();
        switch (call.method) {
          case 'read':
            return key == null ? null : store[key];
          case 'write':
            if (key != null) store[key] = args['value']?.toString() ?? '';
            return null;
          case 'delete':
            if (key != null) store.remove(key);
            return null;
          case 'readAll':
            return Map<String, String>.from(store);
          case 'deleteAll':
            store.clear();
            return null;
          case 'containsKey':
            return key != null && store.containsKey(key);
          default:
            // `isAndroidOptions`/`configure`-like calls: benign no-op.
            return null;
        }
      });

  await testMain();
}
