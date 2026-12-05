/// Starter mini-game shipped with the app: a local reaction duel.
///
/// The page is fully self-contained (no CDN, no remote font, no network image)
/// so it stays playable offline. It reads `window.NoklyrMultiplayer` only when
/// that shim exists; without it the game stays in SOLO mode.
const String starterMultiplayerGameHtml = r'''
<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
<title>Duel de réaction</title>
<style>
  :root { --bg: #0B0D10; --fg: #FAFAFA; --muted: #8A8F98; --line: #24282F; }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  html, body { margin: 0; height: 100%; background: var(--bg); color: var(--fg); font-family: system-ui, sans-serif; }
  body { display: flex; flex-direction: column; gap: 12px; min-height: 100dvh; overflow: hidden;
    padding: 16px calc(16px + env(safe-area-inset-right)) calc(16px + env(safe-area-inset-bottom)) calc(16px + env(safe-area-inset-left));
    touch-action: manipulation; user-select: none; -webkit-user-select: none; }
  header { display: flex; align-items: baseline; justify-content: space-between; gap: 10px;
    font-size: 11px; letter-spacing: 0.09em; text-transform: uppercase; color: var(--muted); }
  header strong { color: var(--fg); font-weight: 600; font-size: 12px; white-space: nowrap; }
  .stats { display: flex; gap: 22px; font-size: 11px; letter-spacing: 0.09em; text-transform: uppercase; color: var(--muted); }
  .stats b { display: block; margin-top: 2px; font-size: 18px; letter-spacing: 0; color: var(--fg); font-variant-numeric: tabular-nums; }
  #stage { flex: 1; min-height: 200px; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 16px;
    border: 1px solid var(--line); border-radius: 16px; background: #0E1116; cursor: pointer;
    transition: background 0.1s linear, border-color 0.1s linear; }
  #stage.ready { background: #12151B; border-color: var(--muted); }
  #stage.go { background: var(--fg); border-color: var(--fg); }
  #stage.go #ring { border-color: var(--bg); }
  #stage.go #prompt, #stage.go #detail { color: var(--bg); }
  #stage.lost { border-style: dashed; opacity: 0.7; cursor: default; }
  #ring { width: min(52vw, 190px); height: min(52vw, 190px); border-radius: 50%; border: 2px solid var(--line);
    display: flex; align-items: center; justify-content: center; transition: border-color 0.1s linear; }
  #ringText { font-size: clamp(18px, 6.5vw, 28px); font-weight: 600; letter-spacing: 0.06em; font-variant-numeric: tabular-nums; }
  #prompt { margin: 0; padding: 0 14px; font-size: 15px; text-align: center; }
  #detail { margin: 0; padding: 0 14px; font-size: 12px; color: var(--muted); text-align: center; }
  .list { display: flex; flex-direction: column; gap: 6px; max-height: 30vh; overflow-y: auto; }
  .list[hidden] { display: none; }
  .row { display: flex; align-items: center; justify-content: space-between; gap: 10px; padding: 8px 10px;
    border: 1px solid var(--line); border-radius: 10px; font-size: 13px; }
  .row.me { border-color: var(--muted); }
  .row .who { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .row .ms { color: var(--muted); font-variant-numeric: tabular-nums; white-space: nowrap; }
  footer { font-size: 11px; color: var(--muted); text-align: center; }
</style>
</head>
<body>
<header><span id="mode">SOLO</span><strong>Duel de réaction</strong></header>
<div class="stats">
  <div>Tentatives<b id="tries">0</b></div>
  <div>Meilleur<b id="best">—</b></div>
</div>
<div id="stage" role="button" tabindex="0">
  <div id="ring"><span id="ringText">TAP</span></div>
  <p id="prompt">Touchez pour armer</p>
  <p id="detail">Mode solo — aucun réseau</p>
</div>
<div id="players" class="list" hidden></div>
<footer>Tapez dès le GO. Taper avant compte comme une faute.</footer>
<script>
(function () {
  'use strict';
  // Shim multijoueur optionnel : absent chez soi, présent côté invité réseau.
  var mp = window.NoklyrMultiplayer || null;
  var net = !!(mp && mp.available);
  var STORE_KEY = 'noklyr.duel.best';
  var stage = document.getElementById('stage');
  var ringText = document.getElementById('ringText');
  var promptEl = document.getElementById('prompt');
  var detailEl = document.getElementById('detail');
  var triesEl = document.getElementById('tries');
  var bestEl = document.getElementById('best');
  var modeEl = document.getElementById('mode');
  var playersEl = document.getElementById('players');
  var phase = 'idle';
  var tries = 0;
  var best = null;
  var lastMs = null;
  var peers = [];
  var peerBest = {};
  var goAt = 0;
  var timer = 0;
  var closed = false;

  function now() {
    try {
      if (window.performance && typeof window.performance.now === 'function') return window.performance.now();
    } catch (e) {}
    return Date.now();
  }

  function readBest() {
    try {
      var raw = window.localStorage.getItem(STORE_KEY);
      var n = Number(raw);
      if (raw !== null && isFinite(n) && n > 0) return Math.round(n);
    } catch (e) {}
    return null;
  }

  function writeBest(n) {
    try { window.localStorage.setItem(STORE_KEY, String(n)); } catch (e) {}
  }

  function paint() {
    stage.className = phase;
    if (phase === 'go') {
      ringText.textContent = 'GO';
      promptEl.textContent = 'TAPEZ !';
      detailEl.textContent = '';
    } else if (phase === 'ready') {
      ringText.textContent = 'PRÊT';
      promptEl.textContent = 'Attendez le GO';
      detailEl.textContent = 'Taper maintenant est une faute.';
    } else if (phase === 'early') {
      ringText.textContent = 'FAUTE';
      promptEl.textContent = 'Trop tôt !';
      detailEl.textContent = 'Faute comptée — rien n’est envoyé.';
    } else if (phase === 'result') {
      ringText.textContent = lastMs + ' ms';
      promptEl.textContent = 'Tapez pour rejouer';
      detailEl.textContent = 'Meilleur : ' + (best === null ? '—' : best + ' ms');
    } else {
      ringText.textContent = 'TAP';
      promptEl.textContent = 'Touchez pour armer';
      detailEl.textContent = net ? 'Le GO arrive entre 1 et 4 s' : 'Mode solo — aucun réseau';
    }
  }

  function arm() {
    if (closed) return;
    window.clearTimeout(timer);
    timer = 0;
    goAt = 0;
    phase = 'ready';
    paint();
    var delay = 1000 + Math.floor(Math.random() * 3000);
    timer = window.setTimeout(function () {
      if (phase !== 'ready') return;
      goAt = now();
      phase = 'go';
      paint();
    }, delay);
  }

  function settle(ms) {
    lastMs = ms;
    tries += 1;
    triesEl.textContent = String(tries);
    if (best === null || ms < best) {
      best = ms;
      bestEl.textContent = best + ' ms';
      writeBest(best);
    }
    phase = 'result';
    paint();
    renderPlayers();
    if (net && !closed && typeof mp.send === 'function') {
      try { mp.send({ t: 'react', ms: ms }); } catch (e) {}
    }
  }

  function onTap(ev) {
    if (ev && typeof ev.preventDefault === 'function') ev.preventDefault();
    if (closed) return;
    if (phase === 'ready') {
      window.clearTimeout(timer);
      timer = 0;
      tries += 1;
      triesEl.textContent = String(tries);
      phase = 'early';
      paint();
      return;
    }
    if (phase === 'go') {
      var ms = Math.round(now() - goAt);
      settle(ms < 0 ? 0 : ms);
      return;
    }
    arm();
  }
  stage.addEventListener('click', onTap);

  function makeRow(name, ms, me) {
    var row = document.createElement('div');
    row.className = me ? 'row me' : 'row';
    var who = document.createElement('span');
    who.className = 'who';
    who.textContent = name;
    var val = document.createElement('span');
    val.className = 'ms';
    val.textContent = (ms === null || ms === undefined) ? '—' : ms + ' ms';
    row.appendChild(who);
    row.appendChild(val);
    return row;
  }

  function renderPlayers() {
    if (!net) return;
    modeEl.textContent = 'RÉSEAU · ' + (peers.length + 1) + ' joueur(s)';
    playersEl.hidden = false;
    playersEl.innerHTML = '';
    playersEl.appendChild(makeRow('Moi', best, true));
    for (var i = 0; i < peers.length; i++) {
      var p = peers[i] || {};
      var key = String(p.id === undefined || p.id === null ? '' : p.id);
      var ms = Object.prototype.hasOwnProperty.call(peerBest, key) ? peerBest[key] : null;
      playersEl.appendChild(makeRow(String(p.name || 'Joueur'), ms, false));
    }
  }

  function wire() {
    if (!net) return;
    if (Array.isArray(mp.players)) peers = mp.players.slice();
    renderPlayers();
    if (typeof mp.onPeers === 'function') {
      try {
        mp.onPeers(function (list) {
          peers = Array.isArray(list) ? list : [];
          renderPlayers();
        });
      } catch (e) {}
    }
    if (typeof mp.onMessage === 'function') {
      try {
        mp.onMessage(function (payload, fromPeerId) {
          if (!payload || payload.t !== 'react') return;
          var ms = Math.round(Number(payload.ms));
          if (!isFinite(ms) || ms <= 0 || ms > 60000) return;
          var key = String(fromPeerId === undefined || fromPeerId === null ? '' : fromPeerId);
          if (!key) return;
          if (!Object.prototype.hasOwnProperty.call(peerBest, key) || ms < peerBest[key]) {
            peerBest[key] = ms;
            renderPlayers();
          }
        });
      } catch (e) {}
    }
    if (typeof mp.onClose === 'function') {
      try {
        mp.onClose(function () {
          closed = true;
          window.clearTimeout(timer);
          timer = 0;
          stage.removeEventListener('click', onTap);
          phase = 'idle';
          stage.className = 'lost';
          ringText.textContent = '—';
          promptEl.textContent = 'Connexion perdue';
          detailEl.textContent = 'Le duel réseau est terminé. Relancez la partie.';
        });
      } catch (e) {}
    }
  }

  best = readBest();
  bestEl.textContent = best === null ? '—' : best + ' ms';
  paint();
  wire();
})();
</script>
</body>
</html>
''';
