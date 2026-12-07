import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/noklyr_database.dart';

/// The nine OAuth 2.1 columns added by schema v21, in declaration order.
const _oauthColumns = <String>[
  'oauth_client_id',
  'oauth_client_secret',
  'oauth_token_endpoint',
  'oauth_resource',
  'oauth_scopes',
  'oauth_access_token',
  'oauth_refresh_token',
  'oauth_expires_at',
  'oauth_connected_at',
];

/// Reads the nine OAuth columns of the single row, plus nothing else, so the
/// test cannot accidentally pass through another column's value.
Future<Map<String, Object?>> _readOauthRow(NoklyrDatabase db) async {
  final t = db.externalMcpServersTable;
  final query = db.selectOnly(t)
    ..addColumns([
      t.id,
      t.oauthClientId,
      t.oauthClientSecret,
      t.oauthTokenEndpoint,
      t.oauthResource,
      t.oauthScopes,
      t.oauthAccessToken,
      t.oauthRefreshToken,
      t.oauthExpiresAt,
      t.oauthConnectedAt,
    ]);
  final row = await query.getSingle();
  return {
    'id': row.read(t.id),
    'oauth_client_id': row.read(t.oauthClientId),
    'oauth_client_secret': row.read(t.oauthClientSecret),
    'oauth_token_endpoint': row.read(t.oauthTokenEndpoint),
    'oauth_resource': row.read(t.oauthResource),
    'oauth_scopes': row.read(t.oauthScopes),
    'oauth_access_token': row.read(t.oauthAccessToken),
    'oauth_refresh_token': row.read(t.oauthRefreshToken),
    'oauth_expires_at': row.read(t.oauthExpiresAt),
    'oauth_connected_at': row.read(t.oauthConnectedAt),
  };
}

Future<Set<String>> _columnNames(NoklyrDatabase db, String table) async {
  final rows = await db.customSelect("PRAGMA table_info('$table')").get();
  return rows.map((r) => r.read<String>('name')).toSet();
}

void main() {
  test('v21 OAuth columns round-trip on a fresh in-memory database', () async {
    final db = NoklyrDatabase.memory();
    addTearDown(db.close);

    // A fresh v21 vault already exposes all nine columns.
    expect(await _columnNames(db, 'external_mcp_servers_table'),
        containsAll(_oauthColumns));

    final expiresAt = DateTime.utc(2026, 12, 5, 10, 30, 15);
    final connectedAt = DateTime.utc(2026, 12, 5, 10, 30, 20);

    await db.into(db.externalMcpServersTable).insert(
          ExternalMcpServersTableCompanion.insert(
            id: 'srv-oauth',
            label: 'Remote MCP',
            url: 'https://mcp.example.com/mcp',
            createdAt: DateTime.utc(2026),
            oauthClientId: const Value('client-abc'),
            oauthClientSecret: const Value('secret-xyz'),
            oauthTokenEndpoint:
                const Value('https://auth.example.com/oauth/token'),
            oauthResource: const Value('https://mcp.example.com/mcp'),
            oauthScopes: const Value('mcp:tools mcp:resources'),
            oauthAccessToken: const Value('access-token-1'),
            oauthRefreshToken: const Value('refresh-token-1'),
            oauthExpiresAt: Value(expiresAt),
            oauthConnectedAt: Value(connectedAt),
          ),
        );

    final stored = await _readOauthRow(db);
    expect(stored['id'], 'srv-oauth');
    expect(stored['oauth_client_id'], 'client-abc');
    expect(stored['oauth_client_secret'], 'secret-xyz');
    expect(stored['oauth_token_endpoint'], 'https://auth.example.com/oauth/token');
    expect(stored['oauth_resource'], 'https://mcp.example.com/mcp');
    expect(stored['oauth_scopes'], 'mcp:tools mcp:resources');
    expect(stored['oauth_access_token'], 'access-token-1');
    expect(stored['oauth_refresh_token'], 'refresh-token-1');
    expect(
      (stored['oauth_expires_at']! as DateTime).isAtSameMomentAs(expiresAt),
      isTrue,
      reason: 'oauth_expires_at must survive the drift dateTime encoding',
    );
    expect(
      (stored['oauth_connected_at']! as DateTime).isAtSameMomentAs(connectedAt),
      isTrue,
    );

    // A refresh writes only the token fields and keeps the client registration.
    await (db.update(db.externalMcpServersTable)
          ..where((t) => t.id.equals('srv-oauth')))
        .write(
      ExternalMcpServersTableCompanion(
        oauthAccessToken: const Value('access-token-2'),
        oauthRefreshToken: const Value('refresh-token-2'),
        oauthExpiresAt: Value(expiresAt.add(const Duration(hours: 1))),
      ),
    );
    final refreshed = await _readOauthRow(db);
    expect(refreshed['oauth_client_id'], 'client-abc');
    expect(refreshed['oauth_access_token'], 'access-token-2');
    expect(refreshed['oauth_refresh_token'], 'refresh-token-2');
    expect(
      (refreshed['oauth_expires_at']! as DateTime)
          .isAtSameMomentAs(expiresAt.add(const Duration(hours: 1))),
      isTrue,
    );

    // Clearing the connection nulls every OAuth field, including the dates.
    await (db.update(db.externalMcpServersTable)
          ..where((t) => t.id.equals('srv-oauth')))
        .write(
      const ExternalMcpServersTableCompanion(
        oauthClientId: Value(null),
        oauthClientSecret: Value(null),
        oauthTokenEndpoint: Value(null),
        oauthResource: Value(null),
        oauthScopes: Value(null),
        oauthAccessToken: Value(null),
        oauthRefreshToken: Value(null),
        oauthExpiresAt: Value(null),
        oauthConnectedAt: Value(null),
      ),
    );
    final cleared = await _readOauthRow(db);
    expect(cleared['oauth_client_id'], isNull);
    expect(cleared['oauth_client_secret'], isNull);
    expect(cleared['oauth_token_endpoint'], isNull);
    expect(cleared['oauth_resource'], isNull);
    expect(cleared['oauth_scopes'], isNull);
    expect(cleared['oauth_access_token'], isNull);
    expect(cleared['oauth_refresh_token'], isNull);
    expect(cleared['oauth_expires_at'], isNull);
    expect(cleared['oauth_connected_at'], isNull);

    // Nullable columns: a row without any OAuth data is still valid (servers
    // that use a static auth header, and every pre-v21 row).
    await db.into(db.externalMcpServersTable).insert(
          ExternalMcpServersTableCompanion.insert(
            id: 'srv-legacy',
            label: 'Header MCP',
            url: 'https://legacy.example.com/mcp',
            createdAt: DateTime.utc(2026),
          ),
        );
    final legacy = await (db.select(db.externalMcpServersTable)
          ..where((t) => t.id.equals('srv-legacy')))
        .getSingle();
    expect(legacy.oauthClientId, isNull);
    expect(legacy.oauthAccessToken, isNull);
    expect(legacy.oauthExpiresAt, isNull);
    expect(legacy.oauthConnectedAt, isNull);
  });

  test('v20 -> v21 adds the OAuth columns on a real file and keeps rows',
      () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_oauth_mig');
    final file = File('${dir.path}/db.sqlite');

    // 1) Build a v21 file, then walk the MCP table back to its v20 shape.
    var db = NoklyrDatabase(NativeDatabase(file));
    await db.into(db.externalMcpServersTable).insert(
          ExternalMcpServersTableCompanion.insert(
            id: 'srv-pre21',
            label: 'Pre-21 MCP',
            url: 'https://pre21.example.com/mcp',
            createdAt: DateTime.utc(2026),
          ),
        );
    for (final column in _oauthColumns) {
      await db.customStatement(
        'ALTER TABLE external_mcp_servers_table DROP COLUMN $column',
      );
    }
    expect(
      await _columnNames(db, 'external_mcp_servers_table'),
      isNot(contains('oauth_client_id')),
    );
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_tools');
    await db.customStatement('ALTER TABLE mini_games_table DROP COLUMN config_json');
    await db.customStatement('DROP TABLE IF EXISTS mini_game_matches_table');
    await db.customStatement('DROP TABLE IF EXISTS artifacts_table');
    await db.customStatement('DROP TABLE IF EXISTS offline_map_routes_table');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN group_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_chain_node_ids_json');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN proxy_json');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN forwards_json');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN env_json');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN start_command');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN term_type');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN keep_alive_seconds');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN connect_timeout_seconds');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN agent_forwarding');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN extra_password');
    await db.customStatement('DROP TABLE IF EXISTS ssh_groups_table');
    await db.customStatement('DROP TABLE IF EXISTS plan_questions_table');
    await db.customStatement('PRAGMA user_version = 20');
    await db.close();

    // 2) Reopen: onUpgrade(20 -> 21) must add all nine columns.
    db = NoklyrDatabase(NativeDatabase(file));
    expect(
      await _columnNames(db, 'external_mcp_servers_table'),
      containsAll(_oauthColumns),
    );

    final migrated = await _readOauthRow(db);
    expect(migrated['id'], 'srv-pre21');
    expect(migrated['oauth_client_id'], isNull);
    expect(migrated['oauth_client_secret'], isNull);
    expect(migrated['oauth_token_endpoint'], isNull);
    expect(migrated['oauth_resource'], isNull);
    expect(migrated['oauth_scopes'], isNull);
    expect(migrated['oauth_access_token'], isNull);
    expect(migrated['oauth_refresh_token'], isNull);
    expect(migrated['oauth_expires_at'], isNull);
    expect(migrated['oauth_connected_at'], isNull);

    // 3) The migrated columns are writable on the pre-existing row.
    final expiry = DateTime.utc(2026, 12, 6, 8);
    await (db.update(db.externalMcpServersTable)
          ..where((t) => t.id.equals('srv-pre21')))
        .write(
      ExternalMcpServersTableCompanion(
        oauthClientId: const Value('client-migrated'),
        oauthTokenEndpoint: const Value('https://auth.example.com/token'),
        oauthResource: const Value('https://pre21.example.com/mcp'),
        oauthScopes: const Value('mcp:tools'),
        oauthAccessToken: const Value('access-migrated'),
        oauthRefreshToken: const Value('refresh-migrated'),
        oauthExpiresAt: Value(expiry),
        oauthConnectedAt: Value(DateTime.utc(2026, 12, 5, 9)),
      ),
    );
    final written = await _readOauthRow(db);
    expect(written['id'], 'srv-pre21');
    expect(written['oauth_client_id'], 'client-migrated');
    expect(written['oauth_token_endpoint'], 'https://auth.example.com/token');
    expect(written['oauth_resource'], 'https://pre21.example.com/mcp');
    expect(written['oauth_scopes'], 'mcp:tools');
    expect(written['oauth_access_token'], 'access-migrated');
    expect(written['oauth_refresh_token'], 'refresh-migrated');
    expect(
      (written['oauth_expires_at']! as DateTime).isAtSameMomentAs(expiry),
      isTrue,
    );

    await db.close();
    dir.deleteSync(recursive: true);
  });
}