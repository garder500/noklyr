/// Pendant APP du shim navigateur de `game_web_host.dart` : la page du jeu
/// tourne dans la WebView du téléphone, pas dans un navigateur.
///
/// Même API exacte pour le jeu (`window.NoklyrMultiplayer`) et même protocole,
/// mais le transport est le canal JS `NoklyrNetBridge` (déclaré par le lecteur
/// de mini-jeu) au lieu d'un WebSocket. Un jeu écrit une fois est jouable côté
/// app comme côté navigateur.
///
/// Sens jeu → app (via `NoklyrNetBridge.postMessage`) :
/// - `{t:'ready', name, isHost}` à l'initialisation ;
/// - `{t:'send', payload}` quand le jeu appelle `send(obj)`.
///
/// Sens app → jeu (via `runJavaScript`) : `window.__noklyrNetPush(<json>)`,
/// avec `{t:'peers', players, self}`, `{t:'msg', payload, from}` ou
/// `{t:'close', reason}`.
///
/// IMPORTANT — paramètre `session` des `push*` : les méthodes statiques ne
/// possèdent pas le `WebViewController`. `session` est donc le handle opaque de
/// la session (identifiant du contrôleur sérialisé par l'appelant) ; il sert à
/// router le script quand plusieurs WebViews coexistent. L'exécution passe par
/// le `runner` installé UNE FOIS par le lecteur :
///
/// ```dart
/// GameNetShim.runner = (session, script) => _webCtrl.runJavaScript(script);
/// ```
///
/// Sans runner, les `push*` journalisent et ne lèvent jamais.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'game_net_transport.dart';

/// Exécute [script] dans la WebView désignée par [session].
typedef GameNetShimRunner = Future<void> Function(String session, String script);

/// Injecte et alimente `window.NoklyrMultiplayer` dans la WebView du jeu.
class GameNetShim {
  const GameNetShim._();

  /// Installé par le lecteur (`runJavaScript` du contrôleur de la WebView).
  static GameNetShimRunner? runner;

  /// Script autonome à poser dans le `<head>` du jeu, après `NoklyrGame` et
  /// `GameAI`. Ne dépend d'aucune ressource distante.
  static String injection({required bool isHost, required String playerName}) {
    final hostFlag = isHost ? 'true' : 'false';
    final name = jsonEncode(playerName.trim().isEmpty ? 'Joueur' : playerName.trim());
    return '''
<script data-noklyr-multiplayer>
(function () {
  'use strict';
  var isHost = $hostFlag;
  var selfName = $name;
  var msgFns = [], peerFns = [], closeFns = [];
  var ended = false;

  function post(message) {
    try {
      if (typeof NoklyrNetBridge === 'undefined' || !NoklyrNetBridge) return false;
      NoklyrNetBridge.postMessage(JSON.stringify(message));
      return true;
    } catch (e) { return false; }
  }
  function fanout(fns, a, b) {
    for (var i = 0; i < fns.length; i++) { try { fns[i](a, b); } catch (e) {} }
  }

  var api = {
    available: true,
    isHost: isHost,
    selfName: selfName,
    players: [],
    send: function (payload) {
      if (ended || payload === undefined || payload === null) return;
      post({ t: 'send', payload: payload });
    },
    onMessage: function (fn) { if (typeof fn === 'function') msgFns.push(fn); },
    onPeers: function (fn) {
      if (typeof fn !== 'function') return;
      peerFns.push(fn);
      try { fn(api.players, api.selfName); } catch (e) {}
    },
    onClose: function (fn) {
      if (typeof fn !== 'function') return;
      closeFns.push(fn);
      if (ended) { try { fn('closed'); } catch (e) {} }
    }
  };
  window.NoklyrMultiplayer = api;

  // Appelé par l'app : un seul point d'entrée, toute la logique est ici.
  window.__noklyrNetPush = function (raw) {
    var evt;
    try { evt = typeof raw === 'string' ? JSON.parse(raw) : raw; } catch (e) { return; }
    if (!evt || typeof evt !== 'object') return;
    if (evt.t === 'peers') {
      var next = [];
      if (Array.isArray(evt.players)) {
        for (var i = 0; i < evt.players.length; i++) {
          var p = evt.players[i];
          if (!p || typeof p !== 'object') continue;
          next.push({ id: String(p.id || ''), name: String(p.name || '') });
        }
      }
      api.players = next; // remplacé par référence : le jeu relit le tableau
      if (evt.self) api.selfName = String(evt.self);
      fanout(peerFns, api.players, api.selfName);
    } else if (evt.t === 'msg') {
      if (evt.payload && typeof evt.payload === 'object') {
        fanout(msgFns, evt.payload, String(evt.from || ''));
      }
    } else if (evt.t === 'close') {
      if (ended) return;
      ended = true;
      fanout(closeFns, String(evt.reason || 'closed'));
    }
  };

  // Canal absent (aperçu hors app) : on ne lève pas, le jeu reste en solo.
  post({ t: 'ready', name: selfName, isHost: isHost });
})();
</script>''';
  }

  /// Remplace la liste des joueurs côté jeu (`players`, `selfName`).
  static Future<void> pushPlayers(String session, List<GameNetPeer> players, String selfName) =>
      _push(session, <String, dynamic>{
        't': 'peers',
        'self': selfName,
        'players': <Map<String, dynamic>>[for (final peer in players) peer.toMap()],
      });

  /// Remet un message applicatif au jeu, avec le nom de son expéditeur.
  static Future<void> pushMessage(String session, Map<String, dynamic> payload, String fromName) =>
      _push(session, <String, dynamic>{'t': 'msg', 'from': fromName, 'payload': payload});

  /// Signale la fin de partie (départ de l'hôte, réseau coupé).
  static Future<void> pushClosed(String session, String reason) =>
      _push(session, <String, dynamic>{'t': 'close', 'reason': reason});

  static Future<void> _push(String session, Map<String, dynamic> payload) async {
    final runner = GameNetShim.runner;
    final kind = payload['t'];
    if (runner == null) {
      debugPrint('[game_net] shim sans runner : $kind non poussé');
      return;
    }
    // Double encodage : JSON du payload, puis littéral JS sûr (guillemets et
    // sauts de ligne échappés) passé à __noklyrNetPush.
    final script = 'window.__noklyrNetPush(${jsonEncode(jsonEncode(payload))});';
    try {
      await runner(session, script);
    } catch (failure) {
      debugPrint('[game_net] push $kind: $failure');
    }
  }
}
