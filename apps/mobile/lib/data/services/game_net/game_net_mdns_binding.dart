/// Façade d'exposition du nom mDNS pour une partie hébergée.
///
/// Seule surface utilisée par l'UI : elle acquiert le MulticastLock Android
/// (sans lui, Android filtre le multicast entrant et les requêtes mDNS
/// n'arrivent jamais), démarre [GameNetMdnsResponder], puis rend l'URL complète
/// `http://<nom>:<port>/?t=<jeton>`. Le port reste celui du serveur de jeu
/// (8766) : c'est le nom que l'invité tape, pas de port privilégié.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'game_net_mdns.dart';

const _multicastChannel = MethodChannel('com.noklyr.app/game_net_multicast');

class GameNetMdnsBinding {
  GameNetMdnsBinding({
    String? baseName,
    String? addressOverride,
    int mdnsPort = 5353,
  }) : _responder = GameNetMdnsResponder(
          baseName: baseName,
          addressOverride: addressOverride,
          port: mdnsPort,
        );

  final GameNetMdnsResponder _responder;
  bool _lockHeld = false;
  String? _url;

  /// Nom court annoncé (ex. `noklyr-ab12.local`), `null` avant [start].
  String? get hostname => _responder.isRunning ? _responder.hostname : null;

  /// URL prête à afficher, `null` tant que le répondeur ne tourne pas.
  String? get url => _url;

  /// Vrai quand le nom est annoncé et l'URL disponible.
  bool get isRunning => _responder.isRunning;

  /// Acquiert le lock multicast puis démarre le répondeur.
  ///
  /// [port] est celui du serveur de jeu, [token] le jeton d'appairage déjà
  /// encodé dans le QR. Renvoie l'URL complète des invités.
  Future<String> start({required int port, required String token}) async {
    if (_responder.isRunning) await stop();
    await _acquireMulticastLock();
    try {
      final host = await _responder.start();
      final query = Uri.encodeQueryComponent(token);
      final url = 'http://$host:$port/?t=$query';
      _url = url;
      return url;
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  /// Libère le nom et le lock. Idempotent.
  Future<void> stop() async {
    _url = null;
    await _responder.stop();
    await _releaseMulticastLock();
  }

  /// Échec toléré : hors Android (ou sans Wi-Fi), on continue en mDNS simple.
  Future<void> _acquireMulticastLock() async {
    if (!Platform.isAndroid || _lockHeld) return;
    try {
      final reply = await _multicastChannel.invokeMapMethod<String, dynamic>('acquire');
      _lockHeld = reply?['ok'] == true;
      if (!_lockHeld) {
        debugPrint('mDNS: MulticastLock refusé (${reply?['code']})');
      }
    } on PlatformException catch (e) {
      debugPrint('mDNS: MulticastLock indisponible (${e.code})');
    } on MissingPluginException {
      debugPrint('mDNS: canal MulticastLock absent (plateforme sans Wi-Fi ?)');
    }
  }

  Future<void> _releaseMulticastLock() async {
    if (!Platform.isAndroid || !_lockHeld) return;
    _lockHeld = false;
    try {
      await _multicastChannel.invokeMethod<void>('release');
    } on PlatformException catch (e) {
      debugPrint('mDNS: libération du MulticastLock ignorée (${e.code})');
    } on MissingPluginException {
      // Rien à libérer sans canal natif.
    }
  }
}
