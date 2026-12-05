import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';

/// Preuve du starter « Duel de réaction » et du seed idempotent par titre.
void main() {
  late NoklyrDatabase db;
  late MiniGamesRepository repo;

  setUp(() {
    db = NoklyrDatabase(NativeDatabase.memory());
    repo = MiniGamesRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  const duelTitle = 'Duel de réaction';

  Future<void> backdate(String id, DateTime when) async {
    await (db.update(db.miniGamesTable)..where((t) => t.id.equals(id)))
        .write(MiniGamesTableCompanion(updatedAt: Value(when)));
  }

  test('base vide : 3 starters, duel présent et créé par Starter', () async {
    await repo.ensureStarterGames();

    final games = await repo.listGames();
    expect(games, hasLength(3));
    expect(
      games.map((g) => g.title).toSet(),
      {'Obsidian Snake', 'Obsidian 2048', duelTitle},
    );

    final duel = games.firstWhere((g) => g.title == duelTitle);
    expect(duel.createdBy, 'Starter');
    expect(duel.category, 'game');
    expect(duel.htmlCode, isNotEmpty);
  });

  test('un second appel ne duplique rien', () async {
    await repo.ensureStarterGames();
    await repo.ensureStarterGames();

    final games = await repo.listGames();
    expect(games, hasLength(3));
    expect(games.where((g) => g.title == duelTitle), hasLength(1));
  });

  test('base Snake + 2048 : seul le duel est ajouté, existants intacts',
      () async {
    final snake = await repo.createGame(
      title: 'Obsidian Snake',
      description: 'Snake de l’utilisateur',
      htmlCode: '<!doctype html><html><body>snake</body></html>',
      createdBy: 'Moi',
    );
    final tiles = await repo.createGame(
      title: 'Obsidian 2048',
      description: '2048 de l’utilisateur',
      htmlCode: '<!doctype html><html><body>2048</body></html>',
      createdBy: 'Moi',
    );
    await backdate(snake.id, DateTime(2024, 1, 2, 3, 4, 5));
    await backdate(tiles.id, DateTime(2024, 6, 7, 8, 9, 10));

    final before = {
      for (final g in await repo.listGames()) g.id: g,
    };
    expect(before, hasLength(2));

    await repo.ensureStarterGames();

    final after = {
      for (final g in await repo.listGames()) g.id: g,
    };
    expect(after, hasLength(3));
    expect(after.keys, containsAll([snake.id, tiles.id]));

    final duel = after.values.firstWhere((g) => g.title == duelTitle);
    expect(duel.createdBy, 'Starter');

    for (final id in [snake.id, tiles.id]) {
      final original = before[id]!;
      final current = after[id]!;
      expect(current.id, original.id);
      expect(current.updatedAt, original.updatedAt);
      expect(current.title, original.title);
      expect(current.htmlCode, original.htmlCode);
      expect(current.createdBy, 'Moi');
    }
    expect(after[snake.id]!.updatedAt, DateTime(2024, 1, 2, 3, 4, 5));
    expect(after[tiles.id]!.updatedAt, DateTime(2024, 6, 7, 8, 9, 10));
  });

  test('HTML du duel : autonome hors ligne et accès réseau gardé', () async {
    await repo.ensureStarterGames();
    final games = await repo.listGames();
    final html = games.firstWhere((g) => g.title == duelTitle).htmlCode;

    expect(html, contains('NoklyrMultiplayer'));
    expect(html, contains('onPeers'));
    expect(html, contains('onMessage'));
    expect(html, contains('localStorage'));
    expect(html, contains('mp.available'),
        reason: 'le shim doit être lu derrière une garde');

    final httpUrl = RegExp(r'https?://');
    expect(httpUrl.hasMatch(html), isFalse,
        reason: 'aucune ressource réseau dans le starter : $html');
    expect(html, isNot(contains('NoklyrMultiplayer.send')),
        reason: 'appel direct interdit : uniquement via la variable gardée');
  });
}
