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

import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Sert le mini-jeu d'un hôte à un navigateur invité, sous contrôle du jeton.
class GameWebHost {
  GameWebHost({
    required this.game,
    required this.token,
    required this.brightness,
    this.wsPath = '/ws',
    this.hostName = 'Hôte',
    this.artifacts = const [],
    this.globalArtifacts = const [],
  });

  final MiniGame game;

  /// Jeton d'appairage du QR. Jamais réémis tel quel hors de la vérification.
  final String token;
  final Brightness brightness;

  /// Chemin WebSocket utilisé par le navigateur (`/ws` en LAN/hotspot,
  /// `/v1/rooms/<id>/ws?t={t}` via le relais public).
  final String wsPath;

  /// Pseudo affiché de l'hôte dans le lobby navigateur avant d'entrer en jeu.
  final String hostName;

  /// Artifacts locaux et globaux (SVG, JSON, CSS, JS, images/audio)
  /// empaquetés à l'identique pour que chaque invité voie le même jeu.
  final List<AppArtifact> artifacts;
  final List<AppArtifact> globalArtifacts;

  /// Route déléguée par le transport pour tout ce qui n'est pas `/ws`.
  FutureOr<void> handle(HttpRequest request) async {
    if (request.method != 'GET') {
      _reply(request, HttpStatus.methodNotAllowed, 'Seul GET est accepté.',
          plain: true, extra: const {'Allow': 'GET'});
      return;
    }
    final reqPath = request.uri.path;
    final isRoot = reqPath == '/';
    final isArtifactReq = reqPath.startsWith('/artifacts/');
    if (!isRoot && !isArtifactReq) {
      _reply(request, HttpStatus.notFound, 'Page inconnue.', plain: true);
      return;
    }
    if (!_isValidToken(request.uri.queryParameters['t'])) {
      _reply(request, HttpStatus.forbidden,
          "Jeton invalide. Scannez le QR affiché par l'hôte.", plain: true);
      return;
    }
    if (isArtifactReq) {
      _serveArtifact(request, reqPath.substring('/artifacts/'.length));
      return;
    }
    _reply(request, HttpStatus.ok, buildPage());
  }

  /// HTML complet du jeu, thème + shim + artifacts embarqués. Rien n'est lu sur le disque.
  String buildPage() {
    final bundled = MiniGameArtifactBundler.bundle(
      game.htmlCode,
      artifacts,
      globalArtifacts: globalArtifacts,
    );
    final html = bundled.html;
    final injection = '${_themeCss()}\n${_pageMeta()}\n${_shimScript()}';
    final head =
        RegExp(r'<head\b[^>]*>', caseSensitive: false).firstMatch(html);
    if (head != null) {
      return '${html.substring(0, head.end)}\n$injection\n'
          '${html.substring(head.end)}';
    }
    return '$injection\n$html';
  }

  void _serveArtifact(HttpRequest request, String rawRel) {
    final ref = MiniGameArtifactBundler.resolveArtifactRef(
      '/artifacts/${Uri.decodeComponent(rawRel)}',
    );
    if (ref == null) {
      _reply(request, HttpStatus.notFound, 'Asset inconnu.', plain: true);
      return;
    }
    AppArtifact? found;
    if (!ref.isGlobal) {
      for (final a in artifacts) {
        if (a.name == ref.name) {
          found = a;
          break;
        }
      }
    }
    found ??= () {
      for (final g in globalArtifacts) {
        if (g.name == ref.name) return g;
      }
      return null;
    }();
    if (found == null) {
      _reply(request, HttpStatus.notFound, 'Asset introuvable.', plain: true);
      return;
    }

    final List<int>? bytes;
    try {
      bytes = readArtifactBytesSync(found);
    } catch (_) {
      _reply(request, HttpStatus.internalServerError, 'Asset corrompu.',
          plain: true);
      return;
    }
    if (bytes == null) {
      _reply(request, HttpStatus.notFound, 'Asset manquant sur le disque.',
          plain: true);
      return;
    }

    final isText = !found.isBase64;
    final contentType = isText
        ? '${found.mimeType}; charset=utf-8'
        : found.mimeType;
    final response = request.response
      ..statusCode = HttpStatus.ok
      ..persistentConnection = false
      ..headers.set(HttpHeaders.cacheControlHeader, 'private, max-age=3600')
      ..headers.contentType = ContentType.parse(contentType);
    response.add(bytes);
    unawaited(response.close());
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
    final hostLabel = _escapeHtml(hostName.trim().isEmpty ? 'Hôte' : hostName.trim());
    return '<meta name="viewport" content="width=device-width, initial-scale=1, '
        'maximum-scale=1, user-scalable=no, viewport-fit=cover">\n'
        '<meta name="color-scheme" content="${_isDark ? 'dark' : 'light'}">\n'
        '<meta name="noklyr-game-title" content="$title">\n'
        '<meta name="noklyr-host-name" content="$hostLabel">';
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
#nb-lobby{position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;
justify-content:center;padding:calc(16px + env(safe-area-inset-top)) 16px calc(16px + env(safe-area-inset-bottom));
background:radial-gradient(circle at 50% 0%,rgba(108,140,255,.14),transparent 58%),var(--nb-bg)}
#nb-lobby[hidden]{display:none}
#nb-card{width:100%;max-width:420px;max-height:100%;overflow:auto;background:var(--nb-surface);
border:1px solid var(--nb-border);border-radius:20px;padding:20px 18px;
box-shadow:0 24px 64px rgba(0,0,0,.45);display:flex;flex-direction:column;gap:14px}
.nb-head{display:flex;align-items:flex-start;justify-content:space-between;gap:10px}
.nb-kicker{font-size:11px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;color:var(--nb-muted)}
#nb-game{margin:2px 0 0;font-size:20px;line-height:1.2;font-weight:700;color:var(--nb-text)}
#nb-host-sub{font-size:12px;color:var(--nb-muted);margin-top:3px}
.nb-badge{font-size:11px;font-weight:700;padding:4px 10px;border-radius:999px;
border:1px solid var(--nb-border);color:var(--nb-muted);white-space:nowrap}
.nb-badge.ok{color:var(--nb-ok);border-color:rgba(61,220,151,.35);background:rgba(61,220,151,.12)}
.nb-badge.lost{color:var(--nb-danger);border-color:rgba(255,107,107,.35);background:rgba(255,107,107,.12)}
.nb-label{font-size:11px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:var(--nb-muted)}
.nb-form{display:flex;gap:8px;align-items:center}
#nb-name-input{flex:1 1 auto;min-width:0;padding:10px 12px;border-radius:11px;
border:1px solid var(--nb-border);background:var(--nb-bg);color:var(--nb-text);font:inherit;font-size:14px}
#nb-name-input:focus{outline:none;border-color:var(--nb-accent)}
.nb-btn-sec{padding:10px 12px;border-radius:11px;border:1px solid var(--nb-border);
background:transparent;color:var(--nb-text);font:inherit;font-size:13px;font-weight:600;cursor:pointer}
.nb-note{font-size:12px;color:var(--nb-warn);background:rgba(240,180,41,.1);
border:1px solid rgba(240,180,41,.28);border-radius:10px;padding:8px 10px}
.nb-note[hidden]{display:none}
#nb-roster{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:6px}
.nb-row{display:flex;align-items:center;gap:8px;padding:8px 11px;border-radius:11px;
border:1px solid var(--nb-border);background:var(--nb-bg);font-size:14px}
.nb-row-dot{width:8px;height:8px;border-radius:50%;background:var(--nb-ok);flex:0 0 auto}
.nb-row-name{flex:1 1 auto;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-weight:600}
.nb-tag{font-size:10px;font-weight:700;letter-spacing:.05em;text-transform:uppercase;
padding:2px 7px;border-radius:999px;border:1px solid var(--nb-border);color:var(--nb-muted)}
.nb-tag.self{color:var(--nb-accent);border-color:rgba(108,140,255,.4)}
.nb-tag.host{color:var(--nb-ok);border-color:rgba(61,220,151,.4)}
#nb-enter{width:100%;padding:12px 16px;border-radius:12px;border:none;cursor:pointer;
background:var(--nb-text);color:var(--nb-bg);font:inherit;font-size:14px;font-weight:700}
#nb-enter:disabled{opacity:.45;cursor:default}
#nb-pill{position:fixed;top:calc(8px + env(safe-area-inset-top));right:10px;z-index:2147483644;
display:inline-flex;align-items:center;gap:6px;padding:5px 10px;border-radius:999px;
background:var(--nb-surface);border:1px solid var(--nb-border);color:var(--nb-text);
font:600 12px/1.2 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;cursor:pointer;opacity:.88}
#nb-pill[hidden]{display:none}
#nb-pill-dot{width:7px;height:7px;border-radius:50%;background:var(--nb-ok)}
</style>''';
  }

  String _shimScript() {
    final gameId = jsonEncode(game.id);
    final wsPathJson = jsonEncode(wsPath);
    final hostLabelJson = jsonEncode(hostName.trim().isEmpty ? 'Hôte' : hostName.trim());
    final configLiteral = jsonEncode(_decodeConfig(game.configJson))
        .replaceAll('<', r'\u003c');
    return '''
<script data-noklyr-multiplayer>
(function () {
  'use strict';
  var params = new URLSearchParams(location.search);
  var token = params.get('t') || '';
  var storageKey = 'noklyr.mp.pseudo';
  function readSavedName() {
    try { return (localStorage.getItem(storageKey) || '').trim(); } catch (e) { return ''; }
  }
  function writeSavedName(v) {
    try { if (v) localStorage.setItem(storageKey, v); } catch (e) {}
  }
  var initialName = (params.get('n') || '').trim().slice(0, 40) || readSavedName().slice(0, 40) || 'Invité';
  var requestedName = initialName;
  var selfName = initialName;
  var gameId = $gameId;
  var initialHostName = $hostLabelJson;
  var players = [];
  var roster = [];
  var msgFns = [], peerFns = [], closeFns = [];
  var ws = null, welcomed = false, ended = false, selfId = '';
  var inGame = params.get('autostart') === '1';
  var bar = null, statusEl = null, titleEl = null;
  var lobby = null, nameInput = null, rosterEl = null, countBadge = null;
  var connBadge = null, dedupNote = null, enterBtn = null, pill = null, pillText = null;

  function call(fns, a, b) {
    for (var i = 0; i < fns.length; i++) { try { fns[i](a, b); } catch (e) {} }
  }
  function metaValue(name, fallback) {
    var m = document.querySelector('meta[name="' + name + '"]');
    var v = m ? (m.getAttribute('content') || '').trim() : '';
    return v || fallback;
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
    if (titleEl) titleEl.textContent = metaValue('noklyr-game-title', '');
  }
  function ensureLobby() {
    if (lobby || !document.body) return;
    lobby = document.createElement('div');
    lobby.id = 'nb-lobby';
    lobby.innerHTML =
      '<div id="nb-card" role="dialog" aria-modal="true" aria-label="Salon multijoueur">' +
        '<div class="nb-head">' +
          '<div>' +
            '<div class="nb-kicker">Noklyr · Multijoueur</div>' +
            '<h2 id="nb-game"></h2>' +
            '<div id="nb-host-sub"></div>' +
          '</div>' +
          '<span id="nb-conn-badge" class="nb-badge">Connexion…</span>' +
        '</div>' +
        '<div>' +
          '<div class="nb-label">Votre pseudo unique</div>' +
          '<form id="nb-name-form" class="nb-form">' +
            '<input id="nb-name-input" type="text" maxlength="40" autocomplete="nickname" placeholder="Votre pseudo">' +
            '<button class="nb-btn-sec" type="submit">Appliquer</button>' +
          '</form>' +
        '</div>' +
        '<div id="nb-dedup-note" class="nb-note" hidden></div>' +
        '<div>' +
          '<div class="nb-head" style="margin-bottom:6px">' +
            '<span class="nb-label">Joueurs connectés</span>' +
            '<span id="nb-count-badge" class="nb-badge">1 joueur</span>' +
          '</div>' +
          '<ul id="nb-roster"></ul>' +
        '</div>' +
        '<button id="nb-enter" type="button" disabled>Entrer dans le jeu</button>' +
      '</div>';
    document.body.appendChild(lobby);

    document.getElementById('nb-game').textContent = metaValue('noklyr-game-title', 'Mini-jeu');
    document.getElementById('nb-host-sub').textContent = 'Hébergé par ' + metaValue('noklyr-host-name', initialHostName);
    nameInput = document.getElementById('nb-name-input');
    rosterEl = document.getElementById('nb-roster');
    countBadge = document.getElementById('nb-count-badge');
    connBadge = document.getElementById('nb-conn-badge');
    dedupNote = document.getElementById('nb-dedup-note');
    enterBtn = document.getElementById('nb-enter');
    if (nameInput) nameInput.value = selfName;

    var form = document.getElementById('nb-name-form');
    if (form) {
      form.addEventListener('submit', function (ev) {
        ev.preventDefault();
        applyRename();
      });
    }
    if (enterBtn) {
      enterBtn.addEventListener('click', function () {
        inGame = true;
        syncLobbyVisibility();
      });
    }

    pill = document.createElement('button');
    pill.id = 'nb-pill';
    pill.type = 'button';
    pill.title = 'Ouvrir le salon et changer de pseudo';
    pill.innerHTML = '<span id="nb-pill-dot"></span><span id="nb-pill-text"></span>';
    pill.addEventListener('click', function () {
      inGame = false;
      syncLobbyVisibility();
    });
    document.body.appendChild(pill);
    pillText = document.getElementById('nb-pill-text');
    syncLobbyVisibility();
    renderLobby();
  }
  function applyRename() {
    if (!nameInput) return;
    var next = (nameInput.value || '').trim().slice(0, 40) || 'Invité';
    requestedName = next;
    writeSavedName(next);
    if (ws && ws.readyState === 1 && !ended) {
      try { ws.send(JSON.stringify({ t: 'rename', name: next })); } catch (e) {}
    } else {
      selfName = next;
      nameInput.value = next;
      renderLobby();
    }
  }
  function syncLobbyVisibility() {
    if (!lobby) return;
    lobby.hidden = inGame;
    if (pill) pill.hidden = !inGame || !welcomed;
  }
  function renderLobby() {
    ensureLobby();
    if (!rosterEl) return;
    while (rosterEl.firstChild) rosterEl.removeChild(rosterEl.firstChild);
    for (var i = 0; i < roster.length; i++) {
      var p = roster[i];
      var li = document.createElement('li');
      li.className = 'nb-row';
      var dot = document.createElement('span');
      dot.className = 'nb-row-dot';
      var label = document.createElement('span');
      label.className = 'nb-row-name';
      label.textContent = p.name;
      li.appendChild(dot);
      li.appendChild(label);
      if (p.host) {
        var hb = document.createElement('span');
        hb.className = 'nb-tag host';
        hb.textContent = 'Hôte';
        li.appendChild(hb);
      }
      if (p.self) {
        var sb = document.createElement('span');
        sb.className = 'nb-tag self';
        sb.textContent = 'Vous';
        li.appendChild(sb);
      }
      rosterEl.appendChild(li);
    }
    var n = roster.length || 1;
    if (countBadge) countBadge.textContent = n > 1 ? (n + ' joueurs') : '1 joueur';
    if (pillText) pillText.textContent = selfName + ' · ' + n;
    if (connBadge) {
      if (ended) {
        connBadge.className = 'nb-badge lost';
        connBadge.textContent = 'Déconnecté';
      } else if (welcomed) {
        connBadge.className = 'nb-badge ok';
        connBadge.textContent = 'Connecté';
      } else {
        connBadge.className = 'nb-badge';
        connBadge.textContent = 'Connexion…';
      }
    }
    if (enterBtn) enterBtn.disabled = !welcomed || ended;
    if (dedupNote) {
      if (welcomed && requestedName && selfName && selfName.toLowerCase() !== requestedName.toLowerCase() && selfName.toLowerCase().indexOf(requestedName.toLowerCase()) === 0) {
        dedupNote.hidden = false;
        dedupNote.textContent = 'Pseudo déjà utilisé — attribué dans cette partie : ' + selfName;
      } else {
        dedupNote.hidden = true;
      }
    }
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
    renderLobby();
    syncLobbyVisibility();
    call(closeFns, reason || 'closed');
  }
  function frame(raw) {
    var f;
    try { f = JSON.parse(raw); } catch (e) { return; }
    if (!f || typeof f !== 'object') return;
    if (f.t === 'welcome') {
      selfId = String(f.id || '');
      if (typeof f.name === 'string' && f.name.trim()) {
        selfName = f.name.trim();
        api.selfName = selfName;
        if (nameInput) nameInput.value = selfName;
      }
      api.selfId = selfId;
      return;
    }
    if (f.t === 'renamed') {
      if (typeof f.name === 'string' && f.name.trim()) {
        selfName = f.name.trim();
        api.selfName = selfName;
        if (nameInput) nameInput.value = selfName;
        renderLobby();
      }
      return;
    }
    if (f.t === 'players') {
      players = [];
      roster = [];
      if (Array.isArray(f.players)) {
        for (var i = 0; i < f.players.length; i++) {
          var p = f.players[i];
          if (p && typeof p === 'object') {
            var pid = String(p.id || '');
            var pname = String(p.name || '');
            var isHost = !!p.host || pid === 'host';
            var isSelf = pid !== '' && pid === selfId;
            if (isHost && pname) {
              api.hostName = pname;
              var hostSub = document.getElementById('nb-host-sub');
              if (hostSub) hostSub.textContent = 'Hébergé par ' + pname;
            }
            if (isSelf && pname) {
              selfName = pname;
              api.selfName = pname;
              if (nameInput && document.activeElement !== nameInput) nameInput.value = pname;
            }
            roster.push({ id: pid, name: pname, host: isHost, self: isSelf });
            if (isSelf) continue;
            players.push({ id: pid, name: pname });
          }
        }
      }
      api.players = players.slice();
      api.allPlayers = roster.slice();
      if (!welcomed) {
        welcomed = true;
        ensureBar();
        if (bar) bar.hidden = true;
      }
      renderLobby();
      syncLobbyVisibility();
      call(peerFns, players.slice(), selfName);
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
    ensureLobby();
    var wsProto = location.protocol === 'https:' ? 'wss://' : 'ws://';
    var wsPath = $wsPathJson;
    var wsUrl = wsProto + location.host + (wsPath.indexOf('{t}') >= 0 ? wsPath.replace('{t}', encodeURIComponent(token)) : wsPath);
    try { ws = new WebSocket(wsUrl); }
    catch (e) { lost('connect_failed'); return; }
    ws.onopen = function () {
      ws.send(JSON.stringify({ t: 'hello', name: requestedName, token: token, game: gameId }));
    };
    ws.onmessage = function (ev) { frame(ev.data); };
    ws.onerror = function () {};
    ws.onclose = function () { lost('closed'); };
  }

  var api = {
    available: true,
    isHost: false,
    selfId: '',
    selfName: selfName,
    hostName: initialHostName,
    players: [],
    allPlayers: [],
    openLobby: function () {
      inGame = false;
      syncLobbyVisibility();
    },
    send: function (payload) {
      if (!ws || ws.readyState !== 1 || ended) return;
      try { ws.send(JSON.stringify({ t: 'msg', payload: payload })); } catch (e) {}
    },
    onMessage: function (fn) { if (typeof fn === 'function') msgFns.push(fn); },
    onPeers: function (fn) {
      if (typeof fn !== 'function') return;
      peerFns.push(fn);
      fn(players.slice(), selfName);
    },
    onClose: function (fn) {
      if (typeof fn !== 'function') return;
      closeFns.push(fn);
      if (ended) fn('closed');
    }
  };
  window.NoklyrMultiplayer = api;

  if (typeof window.NoklyrGame === 'undefined') {
    var localState = {}, localConfig = $configLiteral, localMatch = null;
    window.NOKLYR_GAME_CONFIG = localConfig;
    window.NoklyrGame = {
      saveScore: function () {},
      reportScore: function () {},
      getHighScore: function () { return 0; },
      resetHighScore: function () {},
      saveState: function (s) { localState = s && typeof s === 'object' ? s : {}; },
      loadState: function () { return localState; },
      getConfig: function () { return localConfig; },
      saveConfig: function (c) { localConfig = c && typeof c === 'object' ? c : {}; return Promise.resolve(localConfig); },
      getMatch: function () { return localMatch; },
      listMatches: function () { return Promise.resolve(localMatch ? [localMatch] : []); },
      createMatch: function (opts) {
        var o = opts && typeof opts === 'object' ? opts : {};
        localMatch = { id: 'guest-local', name: o.name || 'Partie', status: o.status || 'active', config: o.config || {}, state: o.state || {}, summary: o.summary || '', score: o.score || 0 };
        return Promise.resolve(localMatch);
      },
      loadMatch: function () { return Promise.resolve(localMatch); },
      saveMatch: function (patch) {
        if (localMatch && patch && typeof patch === 'object') {
          for (var k in patch) { if (Object.prototype.hasOwnProperty.call(patch, k)) localMatch[k] = patch[k]; }
        }
        return Promise.resolve(localMatch);
      },
      deleteMatch: function () { localMatch = null; return Promise.resolve(true); },
      matches: {
        listSync: function () { return localMatch ? [localMatch] : []; },
        list: function () { return Promise.resolve(localMatch ? [localMatch] : []); },
        current: function () { return localMatch; },
        create: function (opts) { return window.NoklyrGame.createMatch(opts); },
        load: function (id) { return window.NoklyrGame.loadMatch(id); },
        save: function (patch) { return window.NoklyrGame.saveMatch(patch); },
        delete: function (id) { return window.NoklyrGame.deleteMatch(id); }
      },
      haptic: function () {},
      assets: window.NoklyrAssets || null,
      ai: { ask: function (_p, o) { return Promise.resolve({ ok: false, engine: 'fallback', text: o && o.fallback || '' }); }, askJson: function (_p, o) { return Promise.resolve({ ok: false, engine: 'fallback', data: o && o.fallback || null }); }, isBusy: function () { return false; }, status: function () { return { remaining: 0, used: 0 }; }, onLoadingChange: function () { return function () {}; } }
    };
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', connect);
  } else {
    connect();
  }
})();
</script>''';
  }

  static Map<String, dynamic> _decodeConfig(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const <String, dynamic>{};
  }

  static String _escapeHtml(String raw) => raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}
