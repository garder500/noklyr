import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:noklyr/data/services/vault_key_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'noklyr_database.g.dart';

class SshNodesTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get host => text()();
  IntColumn get port => integer().withDefault(const Constant(22))();
  TextColumn get username => text()();
  TextColumn get authKind => text()();
  TextColumn get sshKeyId => text().nullable()();
  TextColumn get password => text().nullable()();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get hostKeyFingerprint => text().nullable()();
  BoolColumn get shareWithMcp => boolean().withDefault(const Constant(false))();
  TextColumn get mcpReadonlyPolicy =>
      text().withDefault(const Constant('auto'))();
  TextColumn get mcpExecPolicy =>
      text().withDefault(const Constant('confirm'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class SshKeysTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get algorithm => text()();
  TextColumn get privateKeyPem => text()();
  TextColumn get publicKeyOpenSsh => text().nullable()();
  TextColumn get fingerprint => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class SshSnippetsTable extends Table {
  TextColumn get id => text()();
  TextColumn get nodeId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get command => text()();
  BoolColumn get confirmBeforeRun =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class S3ProfilesTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get provider => text().withDefault(const Constant('r2'))();
  TextColumn get endpoint => text()();
  TextColumn get region => text()();
  TextColumn get bucket => text()();
  TextColumn get accessKeyId => text()();
  TextColumn get secretAccessKey => text()();
  BoolColumn get pathStyle => boolean().withDefault(const Constant(true))();
  BoolColumn get shareWithMcp => boolean().withDefault(const Constant(false))();
  TextColumn get mcpListPolicy => text().withDefault(const Constant('auto'))();
  TextColumn get mcpGetPolicy => text().withDefault(const Constant('auto'))();
  TextColumn get mcpPutPolicy =>
      text().withDefault(const Constant('confirm'))();
  TextColumn get mcpDeletePolicy =>
      text().withDefault(const Constant('deny'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AgentEndpointsTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get baseUrl => text()();
  TextColumn get kind => text()();
  TextColumn get model => text().nullable()();
  TextColumn get apiKey => text().nullable()();
  TextColumn get systemPrompt => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AgentMessagesTable extends Table {
  TextColumn get id => text()();
  TextColumn get endpointId => text()();
  TextColumn get role => text()();
  TextColumn get content => text()();
  TextColumn get toolName => text().nullable()();
  TextColumn get toolTarget => text().nullable()();
  TextColumn get toolInput => text().nullable()();
  TextColumn get toolOutput => text().nullable()();
  TextColumn get approvalId => text().nullable()();
  TextColumn get approvalStatus => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class McpPeersTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get endpoint => text()();
  TextColumn get serverPublicKeyB64 => text()();
  TextColumn get publicKeyFingerprint => text()();
  TextColumn get devicePrivateKeyB64 => text()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    SshNodesTable,
    SshKeysTable,
    SshSnippetsTable,
    S3ProfilesTable,
    AgentEndpointsTable,
    AgentMessagesTable,
    McpPeersTable,
  ],
)
class NoklyrDatabase extends _$NoklyrDatabase {
  NoklyrDatabase(super.e);

  /// In-memory database for unit & widget tests.
  factory NoklyrDatabase.memory() => NoklyrDatabase(NativeDatabase.memory());

  /// Opens the encrypted local database using the Android Keystore master key.
  static Future<NoklyrDatabase> openEncrypted({
    VaultKeyService? keyService,
  }) async {
    final service = keyService ?? VaultKeyService();
    final masterKey = await service.getOrCreateMasterKey();

    final docsDir = await getApplicationDocumentsDirectory();
    final file = File(p.join(docsDir.path, 'noklyr_vault.db'));

    final executor = NativeDatabase.createInBackground(
      file,
      setup: (rawDb) {
        if (Platform.isAndroid) {
          rawDb.execute("PRAGMA key = \"x'$masterKey'\";");
        }
        rawDb.execute('PRAGMA foreign_keys = ON;');
      },
    );

    return NoklyrDatabase(executor);
  }

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(s3ProfilesTable);
          }
          if (from < 3) {
            await m.createTable(agentEndpointsTable);
            await m.createTable(agentMessagesTable);
          }
          if (from < 4) {
            await m.createTable(mcpPeersTable);
          }
        },
      );
}
