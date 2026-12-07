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
  TextColumn get accessMode =>
      text().withDefault(const Constant('direct'))();
  TextColumn get jumpHostNodeId => text().nullable()();
  IntColumn get tunnelRemotePort => integer().nullable()();
  TextColumn get groupId => text().nullable()();
  TextColumn get jumpChainNodeIdsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get proxyJson => text().withDefault(const Constant('{}'))();
  TextColumn get forwardsJson => text().withDefault(const Constant('[]'))();
  TextColumn get envJson => text().withDefault(const Constant('{}'))();
  TextColumn get startCommand => text().nullable()();
  TextColumn get termType =>
      text().withDefault(const Constant('xterm-256color'))();
  IntColumn get keepAliveSeconds =>
      integer().withDefault(const Constant(30))();
  IntColumn get connectTimeoutSeconds =>
      integer().withDefault(const Constant(15))();
  BoolColumn get agentForwarding =>
      boolean().withDefault(const Constant(false))();
  TextColumn get extraPassword => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Folders grouping SSH nodes; children inherit [defaultsJson] settings.
class SshGroupsTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get parentId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get defaultsJson => text().withDefault(const Constant('{}'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted Plan-Mode `ask_user` questions (QCM / multi-select / free text).
class PlanQuestionsTable extends Table {
  TextColumn get id => text()();
  TextColumn get conversationId => text()();
  TextColumn get prompt => text()();
  TextColumn get kind => text().withDefault(const Constant('freeText'))();
  TextColumn get optionsJson => text().withDefault(const Constant('[]'))();
  BoolColumn get allowOther => boolean().withDefault(const Constant(true))();
  TextColumn get answerOptionsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get answerText => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get answeredAt => dateTime().nullable()();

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
  TextColumn get passphrase => text().nullable()();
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
  TextColumn get executionMode =>
      text().withDefault(const Constant('policy'))();
  TextColumn get toolCallingMode =>
      text().withDefault(const Constant('code'))();
  IntColumn get maxSteps => integer().withDefault(const Constant(0))();
  BoolColumn get enableLocalSshTools =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get enableLocalS3Tools =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get enableLocalMemoryTools =>
      boolean().withDefault(const Constant(true))();
  TextColumn get enabledMcpServerIdsJson =>
      text().withDefault(const Constant('[]'))();

  /// Model context window in tokens (null = auto from the known-models table).
  IntColumn get contextWindow => integer().nullable()();
  BoolColumn get autoCompactEnabled =>
      boolean().withDefault(const Constant(true))();
  IntColumn get autoCompactThresholdPercent =>
      integer().withDefault(const Constant(80))();
  TextColumn get responseStyle =>
      text().withDefault(const Constant('concise'))();
  TextColumn get compactionModel => text().nullable()();

  /// JSON object of extra HTTP headers (OpenRouter metadata, CF gateway auth).
  TextColumn get extraHeadersJson => text().withDefault(const Constant('{}'))();

  /// JSON array of provider ids for OpenRouter request-body routing.
  TextColumn get providerOrderJson => text().withDefault(const Constant('[]'))();

  /// Owning Cockpit project; null = assistant not attached to a project.
  TextColumn get projectId => text().nullable()();

  /// Dedicated assistant used for isolated WebView screenshot Vision reviews.
  TextColumn get visionEndpointId => text().nullable()();

  /// Optional Vision model override for WebView screenshot reviews.
  TextColumn get visionModel => text().nullable()();

  /// Exposes `noklyr_preview_render` in this assistant's tool catalog.
  BoolColumn get enableVisualPreview =>
      boolean().withDefault(const Constant(true))();

  /// Master switch: `false` disables all tools for this assistant (pure chat).
  BoolColumn get enableTools =>
      boolean().withDefault(const Constant(true))();

  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AgentConversationsTable extends Table {
  TextColumn get id => text()();
  TextColumn get endpointId => text()();
  TextColumn get title => text()();
  TextColumn get toolSnapshotJson => text().nullable()();
  IntColumn get inputTokens => integer().withDefault(const Constant(0))();
  IntColumn get outputTokens => integer().withDefault(const Constant(0))();
  IntColumn get cacheReadTokens => integer().withDefault(const Constant(0))();
  IntColumn get cacheCreationTokens =>
      integer().withDefault(const Constant(0))();

  /// Prompt size (incl. cached tokens) of the LAST model request: what the
  /// conversation currently occupies in the context window (not a sum).
  IntColumn get contextPromptTokens =>
      integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AgentMessagesTable extends Table {
  TextColumn get id => text()();
  TextColumn get endpointId => text()();
  TextColumn get conversationId =>
      text().withDefault(const Constant('default'))();
  TextColumn get role => text()();
  TextColumn get content => text()();
  TextColumn get toolCallId => text().nullable()();
  TextColumn get toolName => text().nullable()();
  TextColumn get toolTarget => text().nullable()();
  TextColumn get toolInput => text().nullable()();
  TextColumn get toolOutput => text().nullable()();
  TextColumn get approvalId => text().nullable()();
  TextColumn get approvalStatus => text().nullable()();

  /// Groups the rows produced by ONE model response (text + its tool calls)
  /// so the transcript replays them as one assistant turn. Null = legacy row.
  TextColumn get stepId => text().nullable()();

  /// Reasoning to replay with this step's tool calls (thinking models):
  /// {"field": "reasoning_content", "text": "..."}.
  TextColumn get reasoningJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ExternalMcpServersTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get url => text()();
  TextColumn get authHeader => text().nullable()();
  TextColumn get defaultPolicy =>
      text().withDefault(const Constant('confirm'))();
  TextColumn get cachedToolsJson => text().withDefault(const Constant('[]'))();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// Global on/off switch: an enabled server is exposed to every assistant.
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();

  // OAuth 2.1 persistence (schema v21). Every field is nullable: a server
  // configured with a static auth header keeps the whole block null.
  /// Dynamically registered client id (RFC 7591); null until OAuth is set up.
  TextColumn get oauthClientId => text().nullable()();

  /// Client secret issued by the authorization server, if it is confidential.
  TextColumn get oauthClientSecret => text().nullable()();

  /// Token endpoint resolved from the RFC 9728 discovery document.
  TextColumn get oauthTokenEndpoint => text().nullable()();

  /// The MCP resource the tokens are scoped to (RFC 8707).
  TextColumn get oauthResource => text().nullable()();

  /// Space-delimited scopes granted with the tokens.
  TextColumn get oauthScopes => text().nullable()();

  TextColumn get oauthAccessToken => text().nullable()();
  TextColumn get oauthRefreshToken => text().nullable()();

  /// Absolute expiry of [oauthAccessToken]; null = non-expiring token.
  DateTimeColumn get oauthExpiresAt => dateTime().nullable()();

  /// When the connection was last authorized; null = never connected.
  DateTimeColumn get oauthConnectedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AgentMemoryTable extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {key};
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

class AutomationsTable extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get kind => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get intervalMinutes => integer().nullable()();
  DateTimeColumn get nextRunAt => dateTime()();
  TextColumn get targetNodeId => text().nullable()();
  TextColumn get targetEndpointId => text().nullable()();
  TextColumn get commandOrPrompt => text()();
  TextColumn get notifyCondition =>
      text().withDefault(const Constant('always'))();
  DateTimeColumn get lastRunAt => dateTime().nullable()();
  TextColumn get lastStatus => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ProjectsTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class DashboardPanelsTable extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get subtitle => text().nullable()();
  TextColumn get kind => text()();
  TextColumn get payloadJson => text()();
  TextColumn get dataSourceJson => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ApiConnectorsTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get preset => text()();
  TextColumn get baseUrl => text()();
  TextColumn get secretToken => text()();
  TextColumn get defaultPolicy =>
      text().withDefault(const Constant('confirm'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted dynamic tools created by the Agent or user (`js`, `sh`, or `ssh`).
class DynamicToolsTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().unique()();
  TextColumn get description => text()();
  TextColumn get runtime => text().withDefault(const Constant('js'))();
  TextColumn get nodeId => text().nullable()();
  TextColumn get script => text()();
  TextColumn get inputSchemaJson => text().withDefault(
        const Constant('{"type":"object","properties":{}}'),
      )();
  TextColumn get policy => text().withDefault(const Constant('confirm'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Saved Mini-Map location pins stored locally in the Vault.
class MapPinsTable extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  RealColumn get lat => real()();
  RealColumn get lng => real()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Offline-capable saved routes (geometry, turn-by-turn steps, & tile pack metadata).
class OfflineMapRoutesTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get profile => text().withDefault(const Constant('driving'))();
  TextColumn get originLabel => text()();
  RealColumn get originLat => real()();
  RealColumn get originLng => real()();
  TextColumn get destLabel => text()();
  RealColumn get destLat => real()();
  RealColumn get destLng => real()();
  TextColumn get waypointsJson => text().withDefault(const Constant('[]'))();
  RealColumn get distanceMeters => real()();
  RealColumn get durationSeconds => real()();
  TextColumn get geometryJson => text().withDefault(const Constant('[]'))();
  TextColumn get stepsJson => text().withDefault(const Constant('[]'))();
  TextColumn get tileKeysJson => text().withDefault(const Constant('[]'))();
  IntColumn get tileBytes => integer().withDefault(const Constant(0))();
  TextColumn get tileStatus => text().withDefault(const Constant('none'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// AI-generated or starter HTML5/JS Mini-Games & interactive Mini-Apps stored in the Vault.
class MiniGamesTable extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get description => text()();
  TextColumn get category => text().withDefault(const Constant('game'))();
  TextColumn get htmlCode => text()();
  IntColumn get highScore => integer().withDefault(const Constant(0))();
  TextColumn get stateJson => text().withDefault(const Constant('{}'))();
  TextColumn get configJson => text().withDefault(const Constant('{}'))();
  TextColumn get createdBy => text().withDefault(const Constant('AI'))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Saved match / run instances belonging to a Mini-Game or Mini-App ("plusieurs parties").
class MiniGameMatchesTable extends Table {
  TextColumn get id => text()();
  TextColumn get gameId => text()();
  TextColumn get name => text()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get configJson => text().withDefault(const Constant('{}'))();
  TextColumn get stateJson => text().withDefault(const Constant('{}'))();
  TextColumn get summary => text().withDefault(const Constant(''))();
  IntColumn get score => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Unified vault-persisted artifacts (`global`, `game`, `project`, `conversation`).
class ArtifactsTable extends Table {
  TextColumn get id => text()();
  TextColumn get scope => text().withDefault(const Constant('global'))();
  TextColumn get scopeId => text().withDefault(const Constant(''))();
  TextColumn get name => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get mimeType => text()();
  TextColumn get content => text()();
  BoolColumn get isBase64 => boolean().withDefault(const Constant(false))();
  TextColumn get storagePath => text().nullable()();
  IntColumn get sizeBytes => integer().withDefault(const Constant(0))();
  TextColumn get sha256 => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    SshNodesTable,
    SshGroupsTable,
    SshKeysTable,
    SshSnippetsTable,
    PlanQuestionsTable,
    S3ProfilesTable,
    AgentEndpointsTable,
    AgentConversationsTable,
    AgentMessagesTable,
    ExternalMcpServersTable,
    AgentMemoryTable,
    McpPeersTable,
    AutomationsTable,
    ProjectsTable,
    DashboardPanelsTable,
    ApiConnectorsTable,
    DynamicToolsTable,
    MapPinsTable,
    OfflineMapRoutesTable,
    MiniGamesTable,
    MiniGameMatchesTable,
    ArtifactsTable,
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
  int get schemaVersion => 28;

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
          if (from < 5) {
            await m.createTable(agentConversationsTable);
            await m.createTable(externalMcpServersTable);
            await m.createTable(agentMemoryTable);
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.executionMode,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.maxSteps,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.enableLocalSshTools,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.enableLocalS3Tools,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.enableLocalMemoryTools,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.enabledMcpServerIdsJson,
            );
            await m.addColumn(
              agentMessagesTable,
              agentMessagesTable.conversationId,
            );
            await m.addColumn(
              agentMessagesTable,
              agentMessagesTable.toolCallId,
            );
          }
          if (from < 6) {
            await m.createTable(automationsTable);
          }
          if (from < 7) {
            await m.createTable(projectsTable);
            await m.createTable(dashboardPanelsTable);
          }
          if (from < 8) {
            await m.createTable(apiConnectorsTable);
          }
          if (from < 9) {
            await m.createTable(dynamicToolsTable);
            await m.createTable(mapPinsTable);
          }
          if (from < 10) {
            await m.createTable(miniGamesTable);
          }
          if (from < 11) {
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.enabled,
            );
          }
          if (from < 12) {
            await m.addColumn(
              agentConversationsTable,
              agentConversationsTable.contextPromptTokens,
            );
          }
          if (from < 13) {
            await m.addColumn(agentMessagesTable, agentMessagesTable.stepId);
            await m.addColumn(
              agentMessagesTable,
              agentMessagesTable.reasoningJson,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.contextWindow,
            );
          }
          if (from < 14) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.toolCallingMode,
            );
          }
          if (from < 15) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.autoCompactEnabled,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.autoCompactThresholdPercent,
            );
          }
          if (from < 16) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.responseStyle,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.compactionModel,
            );
          }
          if (from < 17) {
            await m.addColumn(sshNodesTable, sshNodesTable.accessMode);
            await m.addColumn(sshNodesTable, sshNodesTable.jumpHostNodeId);
            await m.addColumn(sshNodesTable, sshNodesTable.tunnelRemotePort);
            await customStatement(
              'UPDATE agent_endpoints_table SET max_steps = 0 WHERE max_steps = 8',
            );
          }
          if (from < 18) {
            await m.addColumn(sshKeysTable, sshKeysTable.passphrase);
          }
          if (from < 19) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.extraHeadersJson,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.providerOrderJson,
            );
          }
          if (from < 20) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.projectId,
            );
          }
          if (from < 21) {
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthClientId,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthClientSecret,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthTokenEndpoint,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthResource,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthScopes,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthAccessToken,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthRefreshToken,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthExpiresAt,
            );
            await m.addColumn(
              externalMcpServersTable,
              externalMcpServersTable.oauthConnectedAt,
            );
          }
          if (from < 22) {
            await m.addColumn(miniGamesTable, miniGamesTable.configJson);
            await m.createTable(miniGameMatchesTable);
          }
          if (from < 23) {
            await m.createTable(offlineMapRoutesTable);
          }
          if (from < 24) {
            await m.createTable(artifactsTable);
          }
          if (from < 25) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.visionEndpointId,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.visionModel,
            );
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.enableVisualPreview,
            );
          }
          if (from >= 24 && from < 26) {
            await m.addColumn(artifactsTable, artifactsTable.storagePath);
          }
          if (from < 27) {
            await m.createTable(sshGroupsTable);
            await m.createTable(planQuestionsTable);
            await m.addColumn(sshNodesTable, sshNodesTable.groupId);
            await m.addColumn(
              sshNodesTable,
              sshNodesTable.jumpChainNodeIdsJson,
            );
            await m.addColumn(sshNodesTable, sshNodesTable.proxyJson);
            await m.addColumn(sshNodesTable, sshNodesTable.forwardsJson);
            await m.addColumn(sshNodesTable, sshNodesTable.envJson);
            await m.addColumn(sshNodesTable, sshNodesTable.startCommand);
            await m.addColumn(sshNodesTable, sshNodesTable.termType);
            await m.addColumn(sshNodesTable, sshNodesTable.keepAliveSeconds);
            await m.addColumn(
              sshNodesTable,
              sshNodesTable.connectTimeoutSeconds,
            );
            await m.addColumn(sshNodesTable, sshNodesTable.agentForwarding);
            await m.addColumn(sshNodesTable, sshNodesTable.extraPassword);
          }
          if (from < 28) {
            await m.addColumn(
              agentEndpointsTable,
              agentEndpointsTable.enableTools,
            );
          }
        },
      );
}
