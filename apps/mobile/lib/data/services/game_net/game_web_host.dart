/// Page web servie par l'hôte LAN aux invités qui n'ont pas l'app.
///
/// `lan_game_transport.dart` sert `GET /ws` (WebSocket) et délègue tout le
/// reste à [GameWebHost.handle]. Une seule page auto-suffisante, générée en
/// mémoire : aucun fichier du disque, aucun CDN, aucune police distante — elle
/// doit s'ouvrir sur un Wi-Fi de hotspot sans Internet.
///
/// Protocole (figé par `game_net_transport.dart` / `lan_game_transport.dart`) :
/// - client → hôte : `{"t":"hello","name":…,"token":…,"game":…}` puis
///   `{"t":"msg","payload":{…}}` ;
/// - hôte → client : `{"t":"welcome","id":…}`, `{"t":"players","players":[…]}`
///   (id/name), `{"t":"msg","from":"<id>","payload":{…}}`, `{"t":"bye"}`.
///
/// La page envoie exactement :
/// `{"t":"hello","name":"Invité","token":"<t de l'URL>","game":"<game.id>"}`
/// (`&n=` surcharge le nom). Aucune reconnexion : une partie, une connexion.
///
/// Shim exposé aux jeux : `window.NoklyrMultiplayer` =
/// `{available:true, isHost:false, players, send(obj), onMessage(cb),
/// onPeers(cb), onClose(cb)}`. `onMessage` reçoit `(payload, fromId)`,
/// `onPeers` reçoit `[{id,name}]` (hôte exclu), `onClose` reçoit `(raison)`.
/// `isHost` est toujours faux : cette page n'est servie qu'aux invités.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Brightness;

import 'package:noklyr/domain/models/noklyr_models.dart';

/// Sert le mini-jeu d'un hôte à un navigateur invité, sous contrôle du jeton.
class GameWebHost {
  GameWebHost({
    required this.game,
    required this.token,
    required this.brightness,
    this.wsPath = '/ws',
  });

  final MiniGame game;

  /// Jeton d'appairage du QR. Jamais réémis tel quel hors de la vérification.
  final String token;
  final Brightness brightness;

  /// Chemin WebSocket utilisé par le navigateur (`/ws` en LAN/hotspot,
  /// `/v1/rooms/<id>/ws?t={t}` via le relais public).
  final String wsPath;

  /// Route déléguée par le transport pour tout ce qui n'est pas `/ws`.
  FutureOr<void> handle(HttpRequest request) async {
    if (request.method != 'GET') {
      _reply(request, HttpStatus.methodNotAllowed, 'Seul GET est accepté.',
          plain: true, extra: const {'Allow': 'GET'});
      return;
    }
    if (request.uri.path != '/') {
      _reply(request, HttpStatus.notFound, 'Page inconnue.', plain: true);
      return;
    }
    if (!_isValidToken(request.uri.queryParameters['t'])) {
      _reply(request, HttpStatus.forbidden,
          "Jeton invalide. Scannez le QR affiché par l'hôte.", plain: true);
      return;
    }
    _reply(request, HttpStatus.ok, buildPage());
  }

  /// HTML complet du jeu, thème + shim inclus. Rien n'est lu sur le disque.
  String buildPage() {
    final html = game.htmlCode;
    final injection = '${_themeCss()}\n${_pageMeta()}\n${_shimScript()}';
    final head =
        RegExp(r'<head\b[^>]*>', caseSensitive: false).firstMatch(html);
    if (head != null) {
      return '${html.substring(0, head.end)}\n$injection\n'
          '${html.substring(head.end)}';
    }
    return '$injection\n$html';
  }

  /// Comparaison à durée constante : un mauvais jeton ne fuit pas sa position.
  bool _isValidToken(String? candidate) {
    if (token.isEmpty || candidate == null || candidate.length != token.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < token.length; i++) {
      diff |= token.codeUnitAt(i) ^ candidate.codeUnitAt(i);
    }
    return diff == 0;
  }

  void _reply(
    HttpRequest request,
    int status,
    String body, {
    bool plain = false,
    Map<String, String>? extra,
  }) {
    final response = request.response
      ..statusCode = status
      ..persistentConnection = false
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.contentType = ContentType.parse(
        plain ? 'text/plain; charset=utf-8' : 'text/html; charset=utf-8',
      );
    extra?.forEach(response.headers.set);
    response.write(body);
    unawaited(response.close());
  }

  bool get _isDark => brightness == Brightness.dark;

  String _pageMeta() {
    final title = _escapeHtml(game.title);
    return '<meta name="viewport" content="width=device-width, initial-scale=1, '
        'maximum-scale=1, user-scalable=no, viewport-fit=cover">\n'
        '<meta name="color-scheme" content="${_isDark ? 'dark' : 'light'}">\n'
        '<meta name="noklyr-game-title" content="$title">';
  }

  String _themeCss() {
    final bg = _isDark ? '#0B0D12' : '#F6F7FB';
    final surface = _isDark ? '#151922' : '#FFFFFF';
    final border = _isDark ? '#262B36' : '#DDE1EA';
    final text = _isDark ? '#E8EAF0' : '#161A22';
    final muted = _isDark ? '#9AA3B2' : '#5B6472';
    final accent = _isDark ? '#6C8CFF' : '#3A5BFF';
    final ok = _isDark ? '#3DDC97' : '#1E9E6A';
    final danger = _isDark ? '#FF6B6B' : '#D64545';
    final warn = _isDark ? '#F0B429' : '#B7791F';
    return '''
<style data-noklyr-web>
:root{color-scheme:${_isDark ? 'dark' : 'light'};
--nb-bg:$bg;--nb-surface:$surface;--nb-border:$border;--nb-text:$text;
--nb-muted:$muted;--nb-accent:$accent;--nb-ok:$ok;--nb-danger:$danger;
--nb-warn:$warn;
--noklyr-bg:var(--nb-bg);--noklyr-surface:var(--nb-surface);
--noklyr-border:var(--nb-border);--noklyr-text:var(--nb-text);
--noklyr-text-muted:var(--nb-muted);--noklyr-accent:var(--nb-accent);
--noklyr-success:var(--nb-ok);--noklyr-danger:var(--nb-danger)}
html,body{margin:0;min-height:100%;background:var(--nb-bg);color:var(--nb-text);
font:16px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;
-webkit-text-size-adjust:100%;overscroll-behavior:none}
canvas{touch-action:none;-webkit-user-select:none;user-select:none}
#nb-bar{position:fixed;inset:0 0 auto 0;z-index:2147483645;display:flex;gap:8px;
align-items:center;padding:calc(6px + env(safe-area-inset-top)) 12px 6px;
background:var(--nb-surface);border-bottom:1px solid var(--nb-border);
font-size:13px;color:var(--nb-muted)}
#nb-bar[hidden]{display:none}
#nb-dot{width:9px;height:9px;border-radius:50%;background:var(--nb-warn);
flex:0 0 auto}
#nb-bar.ok #nb-dot{background:var(--nb-ok)}
#nb-bar.lost #nb-dot{background:var(--nb-danger)}
#nb-title{margin-left:auto;font-weight:600;opacity:.85}
</style>''';
  }

  String _shimScript() {
    final gameId = jsonEncode(game.id);
    final wsPathJson = jsonEncode(wsPath);
    return '''
<script data-noklyr-multiplayer>
(function () {
  'use strict';
  var params = new URLSearchParams(location.search);
  var token = params.get('t') || '';
  var name = (params.get('n') || '').trim().slice(0, 20) || 'Invité';
  var gameId = $gameId;
  var players = [];
  var msgFns = [], peerFns = [], closeFns = [];
  var ws = null, welcomed = false, ended = false, selfId = '';
  var bar = null, statusEl = null, titleEl = null;

  function call(fns, a, b) {
    for (var i = 0; i < fns.length; i++) { try { fns[i](a, b); } catch (e) {} }
  }
  function ensureBar() {
    if (bar || !document.body) return;
    bar = document.createElement('div');
    bar.id = 'nb-bar';
    bar.setAttribute('role', 'status');
    bar.innerHTML = '<span id="nb-dot"></span>' +
      '<span id="nb-status">En attente de l’hôte…</span>' +
      '<span id="nb-title"></span>';
    document.body.appendChild(bar);
    statusEl = document.getElementById('nb-status');
    titleEl = document.getElementById('nb-title');
    var meta = document.querySelector('meta[name="noklyr-game-title"]');
    if (titleEl && meta) titleEl.textContent = meta.getAttribute('content') || '';
  }
  function showBar(kind, text) {
    ensureBar();
    if (!bar) return;
    bar.hidden = false;
    bar.className = kind;
    if (statusEl) statusEl.textContent = text;
  }
  function lost(reason) {
    if (ended) return;
    ended = true;
    try { if (ws) ws.close(); } catch (e) {}
    showBar('lost', 'Connexion perdue');
    call(closeFns, reason || 'closed');
  }
  function frame(raw) {
    var f;
    try { f = JSON.parse(raw); } catch (e) { return; }
    if (!f || typeof f !== 'object') return;
    if (f.t === 'welcome') {
      // L'id que l'hote nous attribue : sans lui, la page se compte elle-meme
      // deux fois (elle et son propre echo dans 'players') et affiche une ligne
      // vide qui ne se remplira jamais.
      selfId = String(f.id || '');
      return;
    }
    if (f.t === 'players') {
      players = [];
      if (Array.isArray(f.players)) {
        for (var i = 0; i < f.players.length; i++) {
          var p = f.players[i];
          if (p && typeof p === 'object') {
            var pid = String(p.id || '');
            if (pid !== '' && pid === selfId) continue; // soi-meme : deja affiche
            players.push({ id: pid, name: String(p.name || '') });
          }
        }
      }
      api.players = players.slice();
      if (!welcomed) {
        welcomed = true;
        ensureBar();
        if (bar) bar.hidden = true;
      }
      call(peerFns, players.slice());
    } else if (f.t === 'msg') {
      if (f.payload && typeof f.payload === 'object') {
        call(msgFns, f.payload, String(f.from || ''));
      }
    } else if (f.t === 'bye') {
      lost(String(f.reason || 'bye'));
    }
  }
  function connect() {
    ensureBar();
    var wsProto = location.protocol === 'https:' ? 'wss://' : 'ws://';
    var wsPath = $wsPathJson;
    var wsUrl = wsProto + location.host + (wsPath.indexOf('{t}') >= 0 ? wsPath.replace('{t}', encodeURIComponent(token)) : wsPath);
    try { ws = new WebSocket(wsUrl); }
    catch (e) { lost('connect_failed'); return; }
    ws.onopen = function () {
      ws.send(JSON.stringify({ t: 'hello', name: name, token: token, game: gameId }));
    };
    ws.onmessage = function (ev) { frame(ev.data); };
    ws.onerror = function () {};
    ws.onclose = function () { lost('closed'); };
  }

  var api = {
    available: true,
    isHost: false,
    players: [],
    send: function (payload) {
      if (!ws || ws.readyState !== 1 || ended) return;
      try { ws.send(JSON.stringify({ t: 'msg', payload: payload })); } catch (e) {}
    },
    onMessage: function (fn) { if (typeof fn === 'function') msgFns.push(fn); },
    onPeers: function (fn) {
      if (typeof fn !== 'function') return;
      peerFns.push(fn);
      fn(players.slice());
    },
    onClose: function (fn) {
      if (typeof fn !== 'function') return;
      closeFns.push(fn);
      if (ended) fn('closed');
    }
  };
  window.NoklyrMultiplayer = api;

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', connect);
  } else {
    connect();
  }
})();
</script>''';
  }

  static String _escapeHtml(String raw) => raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}
