import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Persists AI-generated & starter HTML5/Canvas/JS Mini-Games & Mini-Apps in the Vault.
class MiniGamesRepository {
  MiniGamesRepository(this._db);

  final NoklyrDatabase _db;
  static const _uuid = Uuid();

  Future<void> ensureStarterGames() async {
    final existing = await _db.select(_db.miniGamesTable).get();
    if (existing.isNotEmpty) return;

    await createGame(
      title: 'Obsidian Snake',
      description: 'Classic monochrome arcade snake with swipe & D-pad controls.',
      category: 'game',
      htmlCode: _starterSnakeHtml,
      createdBy: 'Starter',
    );
    await createGame(
      title: 'Obsidian 2048',
      description: 'Minimalist swipe puzzle — merge tiles to reach 2048.',
      category: 'game',
      htmlCode: _starter2048Html,
      createdBy: 'Starter',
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

  Future<void> updateState(String id, String stateJson) async {
    await (_db.update(_db.miniGamesTable)..where((t) => t.id.equals(id)))
        .write(MiniGamesTableCompanion(stateJson: Value(stateJson)));
  }

  Future<void> deleteGame(String idOrTitle) async {
    final found = await findByIdOrTitle(idOrTitle);
    if (found == null) return;
    await (_db.delete(_db.miniGamesTable)
          ..where((t) => t.id.equals(found.id)))
        .go();
  }

  MiniGame _map(MiniGamesTableData r) => MiniGame(
        id: r.id,
        title: r.title,
        description: r.description,
        category: r.category,
        htmlCode: r.htmlCode,
        highScore: r.highScore,
        stateJson: r.stateJson,
        createdBy: r.createdBy,
        updatedAt: r.updatedAt,
        createdAt: r.createdAt,
      );

  static const _starterSnakeHtml = r'''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  * { box-sizing: border-box; user-select: none; -webkit-user-select: none; }
  html, body { margin: 0; padding: 0; background: #0B0B0D; color: #F4F4F6; font-family: ui-monospace, monospace; height: 100%; overflow: hidden; display: flex; flex-direction: column; align-items: center; justify-content: space-between; padding: 14px; }
  .hud { width: 100%; max-width: 360px; display: flex; justify-content: space-between; font-size: 13px; color: #8E8E98; }
  .hud strong { color: #F4F4F6; }
  canvas { background: #121215; border: 1px solid #232329; border-radius: 8px; touch-action: none; }
  .pad { display: grid; grid-template-columns: repeat(3, 56px); gap: 8px; margin-top: 8px; }
  .btn { height: 48px; background: #18181C; border: 1px solid #232329; border-radius: 8px; color: #F4F4F6; font-size: 18px; display: flex; align-items: center; justify-content: center; }
  .btn:active { background: #2A2A32; }
  .empty { visibility: hidden; }
</style>
</head>
<body>
  <div class="hud">
    <div>SCORE <strong id="score">0</strong></div>
    <div>BEST <strong id="best">0</strong></div>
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
let snake, dir, nextDir, food, score, best = window.NOKLYR_HIGH_SCORE || 0, dead = false;
document.getElementById('best').textContent = best;
function spawnFood() {
  do { food = { x: Math.floor(Math.random()*N), y: Math.floor(Math.random()*N) }; }
  while (snake.some(s => s.x === food.x && s.y === food.y));
}
function reset() {
  snake = [{x:8,y:8},{x:7,y:8},{x:6,y:8}];
  dir = {x:1,y:0}; nextDir = {x:1,y:0}; score = 0; dead = false;
  document.getElementById('score').textContent = 0;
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
    dead = true; window.NoklyrGame?.haptic(); draw(); return;
  }
  snake.unshift(head);
  if (head.x === food.x && head.y === food.y) {
    score += 10; document.getElementById('score').textContent = score;
    if (score > best) { best = score; document.getElementById('best').textContent = best; window.NoklyrGame?.saveScore(best); }
    window.NoklyrGame?.haptic();
    spawnFood();
  } else snake.pop();
  draw();
}
function draw() {
  ctx.fillStyle = '#121215'; ctx.fillRect(0,0,c.width,c.height);
  ctx.fillStyle = '#4ADE80'; ctx.fillRect(food.x*S+3, food.y*S+3, S-6, S-6);
  snake.forEach((s, i) => {
    ctx.fillStyle = i === 0 ? '#F4F4F6' : '#8E8E98';
    ctx.fillRect(s.x*S+2, s.y*S+2, S-4, S-4);
  });
  if (dead) {
    ctx.fillStyle = 'rgba(11,11,13,0.78)'; ctx.fillRect(0,0,c.width,c.height);
    ctx.fillStyle = '#F87171'; ctx.font = 'bold 20px monospace'; ctx.textAlign = 'center';
    ctx.fillText('GAME OVER', c.width/2, c.height/2 - 8);
    ctx.fillStyle = '#8E8E98'; ctx.font = '12px monospace';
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
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  * { box-sizing: border-box; user-select: none; -webkit-user-select: none; }
  html, body { margin: 0; padding: 16px; background: #0B0B0D; color: #F4F4F6; font-family: ui-monospace, monospace; height: 100%; overflow: hidden; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; }
  .hud { width: 320px; display: flex; justify-content: space-between; align-items: center; font-size: 13px; color: #8E8E98; }
  .hud strong { color: #F4F4F6; }
  .grid { width: 320px; height: 320px; background: #121215; border: 1px solid #232329; border-radius: 10px; padding: 10px; display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; touch-action: none; }
  .cell { background: #18181C; border-radius: 6px; display: flex; align-items: center; justify-content: center; font-size: 22px; font-weight: 700; transition: transform 0.08s; }
  button { background: #18181C; color: #F4F4F6; border: 1px solid #232329; border-radius: 6px; padding: 8px 14px; font-family: inherit; font-size: 12px; }
</style>
</head>
<body>
  <div class="hud">
    <div>SCORE <strong id="score">0</strong></div>
    <div>BEST <strong id="best">0</strong></div>
    <button onclick="reset()">New</button>
  </div>
  <div class="grid" id="grid"></div>
<script>
let board, score, best = window.NOKLYR_HIGH_SCORE || 0;
const colors = { 0:'#18181C', 2:'#232329', 4:'#2E2E38', 8:'#3D3D4A', 16:'#525263', 32:'#6B6B80', 64:'#8E8E98', 128:'#B4B4C0', 256:'#D4D4DC', 512:'#E4E4EA', 1024:'#4ADE80', 2048:'#FBBF24' };
function reset() {
  board = Array.from({length:4}, () => Array(4).fill(0));
  score = 0; add(); add(); render();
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
    d.style.background = colors[v] || '#4ADE80';
    d.style.color = v >= 128 ? '#0B0B0D' : '#F4F4F6';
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
