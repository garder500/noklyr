import 'package:drift/drift.dart';
import 'package:noklyr/data/minigames/starter_multiplayer_game.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Persists AI-generated & starter HTML5/Canvas/JS Mini-Games & Mini-Apps in the Vault.
class MiniGamesRepository {
  MiniGamesRepository(this._db, {ArtifactsRepository? artifactsRepository})
      : artifacts = artifactsRepository ?? ArtifactsRepository(_db);

  final NoklyrDatabase _db;
  final ArtifactsRepository artifacts;
  static const _uuid = Uuid();
  static const int maxArtifactBytes = ArtifactsRepository.maxArtifactBytes;

  Future<void> ensureStarterGames() async {
    // Seed idempotent PAR TITRE exact : une seule lecture de la table, puis un
    // insert uniquement par starter absent. Conséquence assumée (pas d'état
    // « déjà semé » en base) : un starter supprimé ou renommé par l'utilisateur
    // est vu comme manquant et peut revenir une fois ; en revanche un titre
    // existant n'est jamais dupliqué, et une base Snake + 2048 ne reçoit que
    // les starters manquants.
    final existing = await _db.select(_db.miniGamesTable).get();
    final titles = existing.map((row) => row.title.trim()).toSet();

    Future<void> seed(String title, String description, String htmlCode) async {
      if (titles.contains(title)) return;
      await createGame(
        title: title,
        description: description,
        category: 'game',
        htmlCode: htmlCode,
        createdBy: 'Starter',
      );
      titles.add(title);
    }

    await seed(
      'Obsidian Snake',
      'Classic monochrome arcade snake with swipe & D-pad controls.',
      _starterSnakeHtml,
    );
    await seed(
      'Obsidian 2048',
      'Minimalist swipe puzzle — merge tiles to reach 2048.',
      _starter2048Html,
    );
    await seed(
      'Duel de réaction',
      'Solo ou réseau local : tapez dès le GO, le meilleur temps gagne.',
      starterMultiplayerGameHtml,
    );
  }

  Future<List<MiniGame>> listGames() async {
    final rows = await (_db.select(_db.miniGamesTable)
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
    return rows.map(_map).toList();
  }

  Future<MiniGame?> findByIdOrTitle(String ref) async {
    final lower = ref.trim().toLowerCase();
    final all = await listGames();
    for (final g in all) {
      if (g.id == ref || g.title.toLowerCase() == lower) return g;
    }
    return null;
  }

  Future<MiniGame> createGame({
    required String title,
    required String description,
    String category = 'game',
    required String htmlCode,
    String configJson = '{}',
    String stateJson = '{}',
    String createdBy = 'AI',
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.miniGamesTable).insert(
          MiniGamesTableCompanion.insert(
            id: id,
            title: title.trim(),
            description: description.trim(),
            category: Value(category == 'app' ? 'app' : 'game'),
            htmlCode: htmlCode,
            configJson: Value(configJson),
            stateJson: Value(stateJson),
            createdBy: Value(createdBy),
            updatedAt: now,
            createdAt: now,
          ),
        );
    return MiniGame(
      id: id,
      title: title.trim(),
      description: description.trim(),
      category: category == 'app' ? 'app' : 'game',
      htmlCode: htmlCode,
      configJson: configJson,
      stateJson: stateJson,
      createdBy: createdBy,
      updatedAt: now,
      createdAt: now,
    );
  }

  Future<MiniGame> updateGame(MiniGame game) async {
    final now = DateTime.now();
    final updated = game.copyWith(updatedAt: now);
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(game.id)))
        .write(
      MiniGamesTableCompanion(
        title: Value(updated.title),
        description: Value(updated.description),
        category: Value(updated.category),
        htmlCode: Value(updated.htmlCode),
        highScore: Value(updated.highScore),
        stateJson: Value(updated.stateJson),
        configJson: Value(updated.configJson),
        updatedAt: Value(now),
      ),
    );
    return updated;
  }

  Future<void> updateHighScore(String id, int score) async {
    final row = await (_db.select(_db.miniGamesTable)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null || score <= row.highScore) return;
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(id)))
        .write(MiniGamesTableCompanion(highScore: Value(score)));
  }

  Future<void> resetHighScore(String id) async {
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(id))).write(
      MiniGamesTableCompanion(
        highScore: const Value(0),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> updateState(String id, String stateJson) async {
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(id)))
        .write(MiniGamesTableCompanion(stateJson: Value(stateJson)));
  }

  Future<void> updateConfig(String id, String configJson) async {
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(id)))
        .write(
      MiniGamesTableCompanion(
        configJson: Value(configJson),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteGame(String idOrTitle) async {
    final found = await findByIdOrTitle(idOrTitle);
    if (found == null) return;
    await artifacts.deleteByScope(ArtifactScope.game, found.id);
    await (_db.delete(_db.miniGameMatchesTable)
          ..where((t) => t.gameId.equals(found.id)))
        .go();
    await (_db.delete(_db.miniGamesTable)
          ..where((t) => t.id.equals(found.id)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Saved Matches ("plusieurs parties" per game)
  // ---------------------------------------------------------------------------

  Future<List<MiniGameMatch>> listMatches(String gameId) async {
    final rows = await (_db.select(_db.miniGameMatchesTable)
          ..where((t) => t.gameId.equals(gameId))
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
    return rows.map(_mapMatch).toList();
  }

  Future<Map<String, int>> countMatchesByGame() async {
    final rows = await _db.select(_db.miniGameMatchesTable).get();
    final counts = <String, int>{};
    for (final r in rows) {
      counts[r.gameId] = (counts[r.gameId] ?? 0) + 1;
    }
    return counts;
  }

  Future<MiniGameMatch?> getMatch(String matchId) async {
    final row = await (_db.select(_db.miniGameMatchesTable)
          ..where((t) => t.id.equals(matchId)))
        .getSingleOrNull();
    return row == null ? null : _mapMatch(row);
  }

  Future<MiniGameMatch> createMatch({
    required String gameId,
    required String name,
    String status = 'active',
    String configJson = '{}',
    String stateJson = '{}',
    String summary = '',
    int score = 0,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    final cleanName = name.trim().isEmpty ? 'Partie' : name.trim();
    final cleanStatus = const {'active', 'finished', 'archived'}.contains(status)
        ? status
        : 'active';
    await _db.into(_db.miniGameMatchesTable).insert(
          MiniGameMatchesTableCompanion.insert(
            id: id,
            gameId: gameId,
            name: cleanName,
            status: Value(cleanStatus),
            configJson: Value(configJson),
            stateJson: Value(stateJson),
            summary: Value(summary),
            score: Value(score),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return MiniGameMatch(
      id: id,
      gameId: gameId,
      name: cleanName,
      status: cleanStatus,
      configJson: configJson,
      stateJson: stateJson,
      summary: summary,
      score: score,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<MiniGameMatch> updateMatch(MiniGameMatch match) async {
    final now = DateTime.now();
    final updated = match.copyWith(updatedAt: now);
    await (_db.update(_db.miniGameMatchesTable)
          ..where((t) => t.id.equals(match.id)))
        .write(
      MiniGameMatchesTableCompanion(
        name: Value(updated.name),
        status: Value(updated.status),
        configJson: Value(updated.configJson),
        stateJson: Value(updated.stateJson),
        summary: Value(updated.summary),
        score: Value(updated.score),
        updatedAt: Value(now),
      ),
    );
    return updated;
  }

  Future<void> deleteMatch(String matchId) async {
    await (_db.delete(_db.miniGameMatchesTable)
          ..where((t) => t.id.equals(matchId)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Bundled Artifacts (delegated to unified ArtifactsRepository + global scope)
  // ---------------------------------------------------------------------------

  Future<List<AppArtifact>> listArtifacts(String gameId) =>
      artifacts.listForScope(ArtifactScope.game, gameId);

  Future<List<AppArtifact>> listGlobalArtifacts() => artifacts.listGlobal();

  Future<AppArtifact?> getArtifact(String gameId, String name) =>
      artifacts.getArtifact(
        scope: ArtifactScope.game,
        scopeId: gameId,
        name: name,
      );

  Future<AppArtifact> upsertArtifact({
    required String gameId,
    required String name,
    required String content,
    String? title,
    String? description,
    String? mimeType,
    bool? isBase64,
  }) async {
    final saved = await artifacts.upsertArtifact(
      scope: ArtifactScope.game,
      scopeId: gameId,
      name: name,
      content: content,
      title: title,
      description: description,
      mimeType: mimeType,
      isBase64: isBase64,
    );
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(gameId)))
        .write(MiniGamesTableCompanion(updatedAt: Value(saved.updatedAt)));
    return saved;
  }

  Future<bool> deleteArtifact(String gameId, String name) async {
    final deleted = await artifacts.deleteArtifact(
      scope: ArtifactScope.game,
      scopeId: gameId,
      name: name,
    );
    if (deleted) {
      await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(gameId)))
          .write(MiniGamesTableCompanion(updatedAt: Value(DateTime.now())));
    }
    return deleted;
  }

  Future<Map<String, ({int count, int totalBytes})>> countArtifactsByGame() =>
      artifacts.statsByScopeId(ArtifactScope.game);

  MiniGame _map(MiniGamesTableData r) => MiniGame(
        id: r.id,
        title: r.title,
        description: r.description,
        category: r.category,
        htmlCode: r.htmlCode,
        highScore: r.highScore,
        stateJson: r.stateJson,
        configJson: r.configJson,
        createdBy: r.createdBy,
        updatedAt: r.updatedAt,
        createdAt: r.createdAt,
      );

  MiniGameMatch _mapMatch(MiniGameMatchesTableData r) => MiniGameMatch(
        id: r.id,
        gameId: r.gameId,
        name: r.name,
        status: r.status,
        configJson: r.configJson,
        stateJson: r.stateJson,
        summary: r.summary,
        score: r.score,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );

  static const _starterSnakeHtml = r'''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
<style>
  * { box-sizing: border-box; user-select: none; -webkit-user-select: none; }
  html, body { margin: 0; padding: 12px; background: var(--noklyr-bg, #0A0B0E); color: var(--noklyr-text, #F3F4F6); font-family: ui-monospace, monospace; min-height: 100dvh; overflow: hidden; display: flex; flex-direction: column; align-items: center; justify-content: space-between; }
  .hud { width: min(92vw, 340px); display: flex; justify-content: space-between; font-size: 13px; color: var(--noklyr-text-muted, #9499A8); }
  .hud strong { color: var(--noklyr-text, #F3F4F6); }
  canvas { width: min(86vw, 320px); height: min(86vw, 320px); background: var(--noklyr-surface, #12141A); border: 1px solid var(--noklyr-border, #262A36); border-radius: 10px; touch-action: none; }
  .pad { display: grid; grid-template-columns: repeat(3, 60px); gap: 8px; margin-bottom: 6px; }
  .btn { height: 50px; background: var(--noklyr-surface-elevated, #1A1D26); border: 1px solid var(--noklyr-border, #262A36); border-radius: 10px; color: var(--noklyr-text, #F3F4F6); font-size: 18px; display: flex; align-items: center; justify-content: center; }
  .btn:active { opacity: 0.75; }
  .empty { visibility: hidden; }
</style>
</head>
<body>
  <div class="hud">
    <div>SCORE <strong id="score">0</strong></div>
    <div>TOP <strong id="best">0</strong></div>
  </div>
  <canvas id="c" width="320" height="320"></canvas>
  <div class="pad">
    <div class="empty"></div><button class="btn" onclick="setDir(0,-1)">▲</button><div class="empty"></div>
    <button class="btn" onclick="setDir(-1,0)">◀</button><button class="btn" onclick="reset()">↻</button><button class="btn" onclick="setDir(1,0)">▶</button>
    <div class="empty"></div><button class="btn" onclick="setDir(0,1)">▼</button><div class="empty"></div>
  </div>
<script>
const c = document.getElementById('c'), ctx = c.getContext('2d');
const N = 16, S = c.width / N;
const cssVar = (name, fb) => getComputedStyle(document.documentElement).getPropertyValue(name).trim() || fb;
let snake, dir, nextDir, food, score = 0, best = Number(window.NOKLYR_HIGH_SCORE || 0), dead = false;
document.getElementById('best').textContent = best;
window.addEventListener('noklyr:highscore', (e) => {
  best = Number(e.detail?.highScore || 0);
  document.getElementById('best').textContent = best;
});
function spawnFood() {
  do { food = { x: Math.floor(Math.random()*N), y: Math.floor(Math.random()*N) }; }
  while (snake.some(s => s.x === food.x && s.y === food.y));
}
function reset() {
  snake = [{x:8,y:8},{x:7,y:8},{x:6,y:8}];
  dir = {x:1,y:0}; nextDir = {x:1,y:0}; score = 0; dead = false;
  document.getElementById('score').textContent = 0;
  window.NoklyrGame?.reportScore(0);
  spawnFood(); draw();
}
function setDir(x, y) {
  if (dead) { reset(); return; }
  if (x === -dir.x && y === -dir.y) return;
  nextDir = {x, y};
}
let tx=0, ty=0;
c.addEventListener('touchstart', e => { tx = e.touches[0].clientX; ty = e.touches[0].clientY; }, {passive:true});
c.addEventListener('touchend', e => {
  const dx = e.changedTouches[0].clientX - tx, dy = e.changedTouches[0].clientY - ty;
  if (Math.max(Math.abs(dx), Math.abs(dy)) < 18) return;
  if (Math.abs(dx) > Math.abs(dy)) setDir(dx > 0 ? 1 : -1, 0);
  else setDir(0, dy > 0 ? 1 : -1);
});
function tick() {
  if (dead) return;
  dir = nextDir;
  const head = { x: (snake[0].x + dir.x + N) % N, y: (snake[0].y + dir.y + N) % N };
  if (snake.some(s => s.x === head.x && s.y === head.y)) {
    dead = true; window.NoklyrGame?.haptic(); window.NoklyrGame?.saveScore(best); draw(); return;
  }
  snake.unshift(head);
  if (head.x === food.x && head.y === food.y) {
    score += 10; document.getElementById('score').textContent = score;
    window.NoklyrGame?.reportScore(score);
    if (score > best) { best = score; document.getElementById('best').textContent = best; window.NoklyrGame?.saveScore(best); }
    window.NoklyrGame?.haptic();
    spawnFood();
  } else snake.pop();
  draw();
}
function draw() {
  ctx.fillStyle = cssVar('--noklyr-surface', '#12141A'); ctx.fillRect(0,0,c.width,c.height);
  ctx.fillStyle = cssVar('--noklyr-success', '#34D399'); ctx.fillRect(food.x*S+3, food.y*S+3, S-6, S-6);
  snake.forEach((s, i) => {
    ctx.fillStyle = i === 0 ? cssVar('--noklyr-text', '#F3F4F6') : cssVar('--noklyr-text-muted', '#9499A8');
    ctx.fillRect(s.x*S+2, s.y*S+2, S-4, S-4);
  });
  if (dead) {
    ctx.fillStyle = 'rgba(10,11,14,0.78)'; ctx.fillRect(0,0,c.width,c.height);
    ctx.fillStyle = cssVar('--noklyr-danger', '#F87171'); ctx.font = 'bold 20px monospace'; ctx.textAlign = 'center';
    ctx.fillText('GAME OVER', c.width/2, c.height/2 - 8);
    ctx.fillStyle = '#E5E7EB'; ctx.font = '12px monospace';
    ctx.fillText('Tap ↻ to restart', c.width/2, c.height/2 + 18);
  }
}
reset();
setInterval(tick, 130);
</script>
</body>
</html>
''';

  static const _starter2048Html = r'''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
<style>
  * { box-sizing: border-box; user-select: none; -webkit-user-select: none; }
  html, body { margin: 0; padding: 14px; background: var(--noklyr-bg, #0A0B0E); color: var(--noklyr-text, #F3F4F6); font-family: ui-monospace, monospace; min-height: 100dvh; overflow: hidden; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; }
  .hud { width: min(90vw, 320px); display: flex; justify-content: space-between; align-items: center; font-size: 13px; color: var(--noklyr-text-muted, #9499A8); }
  .hud strong { color: var(--noklyr-text, #F3F4F6); }
  .grid { width: min(90vw, 320px); height: min(90vw, 320px); background: var(--noklyr-surface, #12141A); border: 1px solid var(--noklyr-border, #262A36); border-radius: 10px; padding: 10px; display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; touch-action: none; }
  .cell { background: var(--noklyr-surface-elevated, #1A1D26); border-radius: 6px; display: flex; align-items: center; justify-content: center; font-size: 20px; font-weight: 700; transition: transform 0.08s; }
  button { background: var(--noklyr-surface-elevated, #1A1D26); color: var(--noklyr-text, #F3F4F6); border: 1px solid var(--noklyr-border, #262A36); border-radius: 8px; min-height: 40px; padding: 8px 14px; font-family: inherit; font-size: 12px; }
</style>
</head>
<body>
  <div class="hud">
    <div>SCORE <strong id="score">0</strong></div>
    <div>TOP <strong id="best">0</strong></div>
    <button onclick="reset()">Nouveau</button>
  </div>
  <div class="grid" id="grid"></div>
<script>
let board, score = 0, best = Number(window.NOKLYR_HIGH_SCORE || 0);
window.addEventListener('noklyr:highscore', (e) => {
  best = Number(e.detail?.highScore || 0);
  document.getElementById('best').textContent = best;
});
const colors = { 2:'#2A3142', 4:'#364156', 8:'#3E4E6E', 16:'#4A608A', 32:'#5672A8', 64:'#6384FF', 128:'#3B82F6', 256:'#2563EB', 512:'#10B981', 1024:'#34D399', 2048:'#FBBF24' };
function reset() {
  board = Array.from({length:4}, () => Array(4).fill(0));
  score = 0; window.NoklyrGame?.reportScore(0); add(); add(); render();
}
function add() {
  const empty = [];
  for (let r=0;r<4;r++) for (let c=0;c<4;c++) if (!board[r][c]) empty.push([r,c]);
  if (!empty.length) return;
  const [r,c] = empty[Math.floor(Math.random()*empty.length)];
  board[r][c] = Math.random() < 0.9 ? 2 : 4;
}
function slide(row) {
  let a = row.filter(v => v), gained = 0;
  for (let i=0;i<a.length-1;i++) {
    if (a[i] === a[i+1]) { a[i]*=2; gained += a[i]; a.splice(i+1,1); }
  }
  while (a.length < 4) a.push(0);
  return { row: a, gained };
}
function move(dir) {
  const prev = JSON.stringify(board);
  let gained = 0;
  for (let i=0;i<4;i++) {
    let line = [];
    for (let j=0;j<4;j++) line.push(dir==='L'?board[i][j]:dir==='R'?board[i][3-j]:dir==='U'?board[j][i]:board[3-j][i]);
    const res = slide(line); gained += res.gained;
    for (let j=0;j<4;j++) {
      const v = res.row[j];
      if (dir==='L') board[i][j]=v; else if (dir==='R') board[i][3-j]=v; else if (dir==='U') board[j][i]=v; else board[3-j][i]=v;
    }
  }
  if (JSON.stringify(board) !== prev) {
    score += gained;
    window.NoklyrGame?.reportScore(score);
    if (score > best) { best = score; window.NoklyrGame?.saveScore(best); }
    if (gained > 0) window.NoklyrGame?.haptic();
    add(); render();
  }
}
function render() {
  document.getElementById('score').textContent = score;
  document.getElementById('best').textContent = best;
  const g = document.getElementById('grid'); g.innerHTML = '';
  for (let r=0;r<4;r++) for (let c=0;c<4;c++) {
    const v = board[r][c], d = document.createElement('div');
    d.className = 'cell'; d.textContent = v || '';
    if (v) {
      d.style.background = colors[v] || '#34D399';
      d.style.color = v >= 1024 ? '#0A0B0E' : '#F3F4F6';
    }
    g.appendChild(d);
  }
}
let tx=0, ty=0;
document.addEventListener('touchstart', e => { tx=e.touches[0].clientX; ty=e.touches[0].clientY; }, {passive:true});
document.addEventListener('touchend', e => {
  const dx = e.changedTouches[0].clientX-tx, dy = e.changedTouches[0].clientY-ty;
  if (Math.max(Math.abs(dx), Math.abs(dy)) < 24) return;
  move(Math.abs(dx) > Math.abs(dy) ? (dx>0?'R':'L') : (dy>0?'D':'U'));
});
reset();
</script>
</body>
</html>
''';
}
