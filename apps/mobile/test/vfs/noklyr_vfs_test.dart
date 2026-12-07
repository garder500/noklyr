import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/companion_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/vfs/mounts/companion_vfs_mount.dart';
import 'package:noklyr/data/vfs/mounts/nodes_vfs_mount.dart';
import 'package:noklyr/data/vfs/mounts/s3_vfs_mount.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

class _NoopSandbox implements CodeSandbox {
  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async =>
      const CodeSandboxResult(ok: true, result: 'sandbox');
}

class _FakeInnerHost implements ContextualToolHost {
  _FakeInnerHost(this._tools);

  final List<HarnessToolDefinition> _tools;
  final List<String> executedTools = [];

  @override
  List<String> get issues => const [];

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      _tools;

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async =>
      '## Inner Suffix';

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async =>
      EffectiveToolDecision.allow;

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    executedTools.add(tool.name);
    return 'inner:${tool.name}';
  }

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) =>
      execute(tool, arguments);
}

ToolExecutionContext _noopContext() => ToolExecutionContext(
      onProgressUpdate: (_) async {},
      requestApproval: ({
        required String toolName,
        required String inputJson,
        String? target,
      }) async =>
          true,
      isCancelled: () => false,
      onCancel: (_) {},
    );

void main() {
  group('VfsPath', () {
    test('normalizes paths and identifies virtual mount roots', () {
      final root = VfsPath.parse('/');
      expect(root.normalized, '/');
      expect(root.mountKind, VfsMountKind.workspace);
      expect(root.isRoot, isTrue);

      final ws = VfsPath.parse('projects//demo/./README.md');
      expect(ws.normalized, '/projects/demo/README.md');
      expect(ws.mountKind, VfsMountKind.workspace);
      expect(ws.mountSegments, ['projects', 'demo', 'README.md']);

      final s3 = VfsPath.parse(r'\s3\prod\my-bucket\configs\app.yaml');
      expect(s3.normalized, '/s3/prod/my-bucket/configs/app.yaml');
      expect(s3.mountKind, VfsMountKind.s3);
      expect(s3.mountSegments, ['prod', 'my-bucket', 'configs', 'app.yaml']);

      final node = VfsPath.parse('/nodes/vps-1/etc/nginx');
      expect(node.mountKind, VfsMountKind.node);
      expect(node.mountSegments, ['vps-1', 'etc', 'nginx']);

      final companion = VfsPath.parse('/companion/desktop/repo/lib/main.dart');
      expect(companion.mountKind, VfsMountKind.companion);
      expect(companion.mountSegments, ['desktop', 'repo', 'lib', 'main.dart']);
    });

    test('rejects path traversal and null bytes', () {
      expect(
        () => VfsPath.parse('/projects/../secrets'),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.pathTraversal),
        ),
      );
      expect(
        () => VfsPath.parse('/MEMORY.md\x00.txt'),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.invalidPath),
        ),
      );
    });
  });

  group('WorkspaceStore', () {
    late Directory tempRoot;
    late WorkspaceStore store;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('noklyr_vfs_ws_');
      store = WorkspaceStore(rootDir: tempRoot);
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('ensureInitialized creates standard dirs, SOUL.md, and MEMORY.md', () async {
      await store.ensureInitialized();
      for (final dir in WorkspaceStore.standardDirectories) {
        expect(await Directory('${tempRoot.path}/$dir').exists(), isTrue);
      }
      final soul = await store.read(VfsPath.parse('/SOUL.md'));
      expect(soul.content, contains('Noklyr SOUL'));
      final memory = await store.read(VfsPath.parse('/MEMORY.md'));
      expect(memory.content, contains('Noklyr Memory'));
    });

    test('supports write, sliced read, edit diff, glob, grep, and delete', () async {
      await store.ensureInitialized();
      await store.write(
        VfsPath.parse('/projects/alpha/notes.md'),
        'line 1\nalpha token\nline 3\nalpha second\nline 5\n',
      );

      final full = await store.read(VfsPath.parse('/projects/alpha/notes.md'));
      expect(full.totalLines, 5);
      expect(full.truncated, isFalse);

      final sliced = await store.read(
        VfsPath.parse('/projects/alpha/notes.md'),
        startLine: 2,
        endLine: 4,
      );
      expect(sliced.startLine, 2);
      expect(sliced.endLine, 4);
      expect(sliced.content, 'alpha token\nline 3\nalpha second');

      final truncated = await store.read(
        VfsPath.parse('/projects/alpha/notes.md'),
        maxChars: 12,
      );
      expect(truncated.truncated, isTrue);

      final edit = await store.edit(
        VfsPath.parse('/projects/alpha/notes.md'),
        oldText: 'alpha second',
        newText: 'beta updated',
      );
      expect(edit.replacements, 1);
      expect(edit.diff, contains('-alpha second'));
      expect(edit.diff, contains('+beta updated'));

      final globbed = await store.glob('**/*.md', basePath: VfsPath.parse('/projects'));
      expect(globbed.map((e) => e.path), contains('/projects/alpha/notes.md'));

      final grepped = await store.grep('beta updated');
      expect(grepped, hasLength(1));
      expect(grepped.first.path, '/projects/alpha/notes.md');
      expect(grepped.first.lineNumber, 4);

      expect(await store.delete(VfsPath.parse('/projects/alpha/notes.md')), isTrue);
      expect(
        () => store.read(VfsPath.parse('/projects/alpha/notes.md')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.notFound),
        ),
      );
    });

    test('rejects symlink escape outside workspace root', () async {
      await store.ensureInitialized();
      final outsideDir =
          await Directory.systemTemp.createTemp('noklyr_vfs_outside_');
      addTearDown(() async {
        if (await outsideDir.exists()) {
          await outsideDir.delete(recursive: true);
        }
      });
      await File('${outsideDir.path}/secret.txt').writeAsString('top-secret');

      final linkPath = '${tempRoot.path}/projects/escape';
      await Link(linkPath).create(outsideDir.path);

      await expectLater(
        () => store.read(VfsPath.parse('/projects/escape/secret.txt')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.pathTraversal),
        ),
      );
    });

    test('migrateFromDriftOnce exports memory, artifacts, and mini-games idempotently', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final agentRepo = AgentRepository(database: db);
      final artifactsRepo = ArtifactsRepository(db);
      final gamesRepo = MiniGamesRepository(db, artifactsRepository: artifactsRepo);

      await agentRepo.setMemory('cluster_region', 'eu-west-3');
      await artifactsRepo.upsertArtifact(
        name: 'deploy.yaml',
        content: 'replicas: 3\n',
      );
      await gamesRepo.createGame(
        title: 'Space Dash',
        description: 'Arcade runner',
        htmlCode: '<html><body><h1>Play</h1></body></html>',
      );

      await store.migrateFromDriftOnce(
        agentRepository: agentRepo,
        artifactsRepository: artifactsRepo,
        miniGamesRepository: gamesRepo,
      );

      final mem1 = await store.read(VfsPath.parse('/MEMORY.md'));
      expect(mem1.content, contains('**cluster_region**: eu-west-3'));
      final art = await store.read(VfsPath.parse('/artifacts/global/deploy.yaml'));
      expect(art.content, contains('replicas: 3'));
      final games = await store.glob('**/index.html', basePath: VfsPath.parse('/minigames'));
      expect(games, isNotEmpty);

      // Mutate /MEMORY.md slightly to confirm second call is a no-op via marker.
      await store.write(VfsPath.parse('/MEMORY.md'), '# Edited\n');
      await store.migrateFromDriftOnce(
        agentRepository: agentRepo,
        artifactsRepository: artifactsRepo,
        miniGamesRepository: gamesRepo,
      );
      final mem2 = await store.read(VfsPath.parse('/MEMORY.md'));
      expect(mem2.content, '# Edited');
    });
  });

  group('S3VfsMount', () {
    late NoklyrDatabase db;
    late StorageRepository storageRepo;

    setUp(() {
      db = NoklyrDatabase.memory();
      storageRepo = StorageRepository(database: db);
    });

    tearDown(() => db.close());

    test('discovers buckets, reads/writes/edits/deletes objects, and maps policies', () async {
      await storageRepo.createProfile(
        label: 'Cloudflare R2',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://r2.example.com',
        region: 'auto',
        bucket: '', // discovery mode
        accessKeyId: 'AKIA1',
        secretAccessKey: 'SECRET1',
      );
      final pinned = await storageRepo.createProfile(
        label: 'Pinned MinIO',
        provider: S3ProviderPreset.minio,
        endpoint: 'https://minio.example.com',
        region: 'us-east-1',
        bucket: 'pinned-bkt',
        accessKeyId: 'AKIA2',
        secretAccessKey: 'SECRET2',
      );
      await storageRepo.updateProfile(
        pinned.copyWith(
          mcpListPolicy: ToolPolicy.auto,
          mcpGetPolicy: ToolPolicy.confirm,
          mcpPutPolicy: ToolPolicy.deny,
          mcpDeletePolicy: ToolPolicy.confirm,
        ),
      );

      final objects = <String, String>{'configs/app.env': 'PORT=8080\nENV=dev\n'};
      final client = MockClient((req) async {
        final path = req.url.path;
        if (req.method == 'GET' && path == '/') {
          return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<ListAllMyBucketsResult>
  <Buckets>
    <Bucket><Name>backups</Name></Bucket>
    <Bucket><Name>logs</Name></Bucket>
  </Buckets>
</ListAllMyBucketsResult>''', 200);
        }
        if (req.method == 'GET' &&
            req.url.queryParameters['list-type'] == '2' &&
            path == '/backups') {
          return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <IsTruncated>false</IsTruncated>
  <Contents><Key>configs/app.env</Key><Size>${objects['configs/app.env']?.length ?? 0}</Size></Contents>
</ListBucketResult>''', 200);
        }
        if (req.method == 'GET' && path == '/backups/configs/app.env') {
          final body = objects['configs/app.env'];
          if (body == null) return http.Response('<Error><Code>NoSuchKey</Code></Error>', 404);
          return http.Response(body, 200);
        }
        if (req.method == 'PUT' && path.startsWith('/backups/')) {
          final key = path.substring('/backups/'.length);
          objects[key] = utf8.decode(req.bodyBytes);
          return http.Response('', 200);
        }
        if (req.method == 'DELETE' && path.startsWith('/backups/')) {
          final key = path.substring('/backups/'.length);
          objects.remove(key);
          return http.Response('', 204);
        }
        return http.Response('Unhandled ${req.method} $path', 400);
      });

      final mount = S3VfsMount(
        storageRepository: storageRepo,
        s3Service: S3Service(httpClient: client),
      );

      // Level 1: list profiles
      final profiles = await mount.list(VfsPath.parse('/s3'));
      expect(profiles.map((e) => e.name), containsAll(['Cloudflare R2', 'Pinned MinIO']));

      // Level 2: discovery vs pinned
      final discoveredBuckets = await mount.list(VfsPath.parse('/s3/Cloudflare R2'));
      expect(discoveredBuckets.map((e) => e.name), ['backups', 'logs']);
      final pinnedBuckets = await mount.list(VfsPath.parse('/s3/Pinned MinIO'));
      expect(pinnedBuckets.map((e) => e.name), ['pinned-bkt']);

      // Level 3+: read -> edit -> write -> delete
      final readRes = await mount.read(VfsPath.parse('/s3/Cloudflare R2/backups/configs/app.env'));
      expect(readRes.content, contains('PORT=8080'));

      final editRes = await mount.edit(
        VfsPath.parse('/s3/Cloudflare R2/backups/configs/app.env'),
        oldText: 'ENV=dev',
        newText: 'ENV=prod',
      );
      expect(editRes.replacements, 1);
      expect(objects['configs/app.env'], contains('ENV=prod'));

      await mount.write(VfsPath.parse('/s3/Cloudflare R2/backups/new.txt'), 'hello s3');
      expect(objects['new.txt'], 'hello s3');

      expect(await mount.delete(VfsPath.parse('/s3/Cloudflare R2/backups/new.txt')), isTrue);
      expect(objects.containsKey('new.txt'), isFalse);

      // Policies map to S3Profile granular settings
      expect(
        await mount.resolvePolicy(VfsPath.parse('/s3/Pinned MinIO/pinned-bkt'), VfsOperation.list),
        ToolPolicy.auto,
      );
      expect(
        await mount.resolvePolicy(VfsPath.parse('/s3/Pinned MinIO/pinned-bkt/a'), VfsOperation.read),
        ToolPolicy.confirm,
      );
      expect(
        await mount.resolvePolicy(VfsPath.parse('/s3/Pinned MinIO/pinned-bkt/a'), VfsOperation.write),
        ToolPolicy.deny,
      );
      expect(
        await mount.resolvePolicy(VfsPath.parse('/s3/Pinned MinIO/pinned-bkt/a'), VfsOperation.delete),
        ToolPolicy.confirm,
      );
    });
  });

  group('FileDrivenToolHost', () {
    late Directory wsDir;
    late NoklyrVfs vfs;
    late _FakeInnerHost rawInner;
    late CodeModeToolHost codeInner;
    late FileDrivenToolHost host;

    final sampleInnerTools = <HarnessToolDefinition>[
      const HarnessToolDefinition(
        name: 'noklyr_ssh_exec_readonly',
        description: 'Readonly SSH.',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.localSsh,
      ),
      const HarnessToolDefinition(
        name: 'noklyr_list_buckets',
        description: 'Legacy S3 list tool (replaced by /s3 VFS).',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.localS3,
      ),
      const HarnessToolDefinition(
        name: 'invoke_script',
        description: 'Run script.',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.dynamicScript,
      ),
      const HarnessToolDefinition(
        name: 'mcp__gh__issues',
        description: 'External MCP.',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.externalMcp,
        mcpServerId: 'm1',
        remoteToolName: 'issues',
      ),
    ];

    AgentEndpoint makeEndpoint(ToolCallingMode mode) => AgentEndpoint(
          id: 'ep1',
          label: 'Claude',
          baseUrl: 'https://api.anthropic.com',
          kind: AgentBackendKind.anthropic,
          model: 'claude-sonnet-4-6',
          executionMode: AgentExecutionMode.policy,
          toolCallingMode: mode,
          createdAt: DateTime.utc(2026, 12, 6),
        );

    setUp(() async {
      wsDir = await Directory.systemTemp.createTemp('noklyr_fd_host_');
      final store = WorkspaceStore(rootDir: wsDir);
      await store.ensureInitialized();
      vfs = NoklyrVfs(workspace: store);
      rawInner = _FakeInnerHost(sampleInnerTools);
      codeInner = CodeModeToolHost(inner: rawInner, sandbox: _NoopSandbox());
      host = FileDrivenToolHost(vfs: vfs, inner: codeInner);
    });

    tearDown(() async {
      if (await wsDir.exists()) {
        await wsDir.delete(recursive: true);
      }
    });

    test('exposes sorted fs_* + essential + MCP tools and deterministic suffix', () async {
      final ep = makeEndpoint(ToolCallingMode.fileDriven);
      final catalog = await host.catalog(ep);
      final names = [for (final t in catalog) t.name];

      expect(names, [
        'fs_delete',
        'fs_edit',
        'fs_glob',
        'fs_grep',
        'fs_ls',
        'fs_read',
        'fs_write',
        'invoke_script',
        'mcp__gh__issues',
        'noklyr_ssh_exec_readonly',
      ]);
      // Legacy S3 tool is dropped in File-Driven mode in favor of /s3 VFS.
      expect(names, isNot(contains('noklyr_list_buckets')));

      final suffix = await host.systemPromptSuffix(ep);
      expect(suffix, contains('## File-Driven Workspace'));
      expect(suffix, contains('/SOUL.md'));
      expect(suffix, contains('/s3/'));
    });

    test('enforces CONFIRM on /SOUL.md, /projects/*/SOUL.md, and /skills/** under policy mode', () async {
      final ep = makeEndpoint(ToolCallingMode.fileDriven);
      const fsWrite = HarnessToolDefinition(
        name: 'fs_write',
        description: 'write',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.localVfs,
      );

      expect(
        await host.decide(ep, fsWrite, {'path': '/SOUL.md', 'content': 'x'}),
        EffectiveToolDecision.confirm,
      );
      expect(
        await host.decide(ep, fsWrite, {'path': '/projects/app/SOUL.md', 'content': 'x'}),
        EffectiveToolDecision.confirm,
      );
      expect(
        await host.decide(ep, fsWrite, {'path': '/skills/deploy/SKILL.md', 'content': 'x'}),
        EffectiveToolDecision.confirm,
      );
      expect(
        await host.decide(ep, fsWrite, {'path': '/artifacts/note.md', 'content': 'ok'}),
        EffectiveToolDecision.allow,
      );
      expect(
        await host.decide(ep, fsWrite, {'path': '/../escape', 'content': 'x'}),
        EffectiveToolDecision.deny,
      );
    });

    test('executes fs_write -> fs_edit -> fs_grep -> fs_read end-to-end', () async {
      final ep = makeEndpoint(ToolCallingMode.fileDriven);
      final ctx = _noopContext();
      HarnessToolDefinition def(String name) => HarnessToolDefinition(
            name: name,
            description: name,
            inputSchema: const {'type': 'object', 'properties': <String, dynamic>{}},
            source: HarnessToolSource.localVfs,
          );

      final wRes = jsonDecode(
        await host.executeWithContext(
          ep,
          def('fs_write'),
          {'path': '/plans/rollout.md', 'content': '# Plan\n- status: draft\n'},
          ctx,
        ),
      ) as Map<String, dynamic>;
      expect(wRes['written'], isTrue);

      final eRes = jsonDecode(
        await host.executeWithContext(
          ep,
          def('fs_edit'),
          {
            'path': '/plans/rollout.md',
            'old_text': 'status: draft',
            'new_text': 'status: approved',
          },
          ctx,
        ),
      ) as Map<String, dynamic>;
      expect(eRes['replacements'], 1);
      expect(eRes['diff'], contains('+- status: approved'));

      final gRes = jsonDecode(
        await host.executeWithContext(
          ep,
          def('fs_grep'),
          {'pattern': 'approved', 'base_path': '/plans'},
          ctx,
        ),
      ) as Map<String, dynamic>;
      expect(gRes['count'], 1);

      final rRes = jsonDecode(
        await host.executeWithContext(
          ep,
          def('fs_read'),
          {'path': '/plans/rollout.md'},
          ctx,
        ),
      ) as Map<String, dynamic>;
      expect(rRes['content'], contains('status: approved'));
    });

    test('Code and Classic modes delegate transparently to inner host', () async {
      // Depuis l'unification, les primitives `fs_*` sont présentes dans TOUS
      // les modes : Code et Classic gardent leurs outils métier et gagnent
      // l'API fichiers unique (tri alphabétique).
      const fsTools = [
        'fs_delete',
        'fs_edit',
        'fs_glob',
        'fs_grep',
        'fs_ls',
        'fs_read',
        'fs_write',
      ];
      final codeEp = makeEndpoint(ToolCallingMode.code);
      final codeCat = await host.catalog(codeEp);
      // Code Mode : catalogue externe figé (les `fs_*` passent par le SDK JS).
      expect(codeCat.map((t) => t.name), ['execute_code', 'search_tools']);

      final classicEp = makeEndpoint(ToolCallingMode.classic);
      final classicCat = await host.catalog(classicEp);
      final classicNames = classicCat.map((t) => t.name).toList();
      expect(classicNames, containsAll(fsTools));
      expect(
        classicNames,
        containsAll(sampleInnerTools.map((t) => t.name)),
      );

      final out = await host.executeWithContext(
        classicEp,
        sampleInnerTools.first,
        const {},
        _noopContext(),
      );
      expect(out, 'inner:noklyr_ssh_exec_readonly');
      expect(rawInner.executedTools, ['noklyr_ssh_exec_readonly']);
    });
  });

  group('Area 1 & 4 VFS Stabilization', () {
    test('blocks percent-encoded, double-encoded, backslash, and control-char traversals', () {
      const badPaths = [
        '/projects/%2e%2e/SOUL.md',
        '/projects/%2E%2E/%2E%2E/etc/passwd',
        '/projects/%252e%252e/SOUL.md',
        '/projects/foo%2fbar.txt',
        '/projects/foo%5cbar.txt',
        '/projects/%252f..%252fSOUL.md',
      ];
      for (final p in badPaths) {
        expect(
          () => VfsPath.parse(p),
          throwsA(
            isA<VfsException>()
                .having((e) => e.code, 'code', VfsErrorCode.pathTraversal),
          ),
          reason: 'Expected pathTraversal for $p',
        );
      }

      const invalidCtrlPaths = [
        '/MEMORY.md%00.txt',
        '/MEMORY.md\r\n.txt',
        '/MEMORY.md%0a',
      ];
      for (final p in invalidCtrlPaths) {
        expect(
          () => VfsPath.parse(p),
          throwsA(
            isA<VfsException>()
                .having((e) => e.code, 'code', VfsErrorCode.invalidPath),
          ),
          reason: 'Expected invalidPath for $p',
        );
      }

      // Literal non-hex '%' in filenames (e.g. "50%off.md") remains valid.
      expect(VfsPath.parse('/artifacts/50%off.md').normalized, '/artifacts/50%off.md');
    });

    test('enforces maxReadBytes and reports explicit omitted lines & bytes on truncation', () async {
      final tempDir = await Directory.systemTemp.createTemp('noklyr_vfs_cap_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final store = WorkspaceStore(rootDir: tempDir, maxReadBytes: 128);
      await store.ensureInitialized();

      await store.write(
        VfsPath.parse('/artifacts/big.txt'),
        List.filled(200, 'A').join(),
      );
      await expectLater(
        () => store.read(VfsPath.parse('/artifacts/big.txt')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
        ),
      );
      await expectLater(
        () => store.edit(
          VfsPath.parse('/artifacts/big.txt'),
          oldText: 'AAA',
          newText: 'BBB',
        ),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
        ),
      );

      await store.write(
        VfsPath.parse('/artifacts/multiline.txt'),
        'line 1 abcdef\nline 2 abcdef\nline 3 abcdef\nline 4 abcdef\n',
      );
      final sliced = await store.read(
        VfsPath.parse('/artifacts/multiline.txt'),
        maxChars: 20,
      );
      expect(sliced.truncated, isTrue);
      expect(sliced.omittedLines, greaterThan(0));
      expect(sliced.omittedBytes, greaterThan(0));
      expect(
        sliced.content,
        contains('[truncated: ${sliced.omittedLines} lines, ${sliced.omittedBytes} bytes omitted'),
      );

      await store.write(
        VfsPath.parse('/artifacts/longline.txt'),
        'needle ${List.filled(450, 'x').join()}\n'
        'needle second line\n'
        'needle third line\n',
      );
      final grepRes = await store.grepDetailed(
        'needle',
        basePath: VfsPath.parse('/artifacts'),
        maxMatches: 2,
      );
      expect(grepRes.matches, hasLength(2));
      expect(grepRes.truncated, isTrue);
      expect(grepRes.omittedMatches, 1);
      expect(grepRes.omittedBytes, greaterThan(0));
      expect(grepRes.matches.first.line, contains('bytes omitted]'));
    });

    test('caps remote S3 pagination & grep scan, enforces streaming size cap, and maps disconnect/tooLarge', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final storageRepo = StorageRepository(database: db);
      await storageRepo.createProfile(
        label: 'Prod S3',
        provider: S3ProviderPreset.minio,
        endpoint: 'https://s3.example.com',
        region: 'us-east-1',
        bucket: 'logs',
        accessKeyId: 'AKIA',
        secretAccessKey: 'SECRET',
      );

      var pageCalls = 0;
      var getCalls = 0;
      final client = MockClient((req) async {
        if (req.url.queryParameters['list-type'] == '2') {
          pageCalls++;
          final contents = StringBuffer();
          for (var i = 0; i < 6; i++) {
            final key = 'f_${pageCalls}_$i.log';
            contents.write('<Contents><Key>$key</Key><Size>32</Size></Contents>');
          }
          return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <IsTruncated>true</IsTruncated>
  <NextContinuationToken>tok_$pageCalls</NextContinuationToken>
  $contents
</ListBucketResult>''', 200);
        }
        if (req.url.path.endsWith('/huge.bin')) {
          return http.Response(List.filled(2048, 'Z').join(), 200);
        }
        getCalls++;
        return http.Response('hello match in ${req.url.path}', 200);
      });

      final wsDir = await Directory.systemTemp.createTemp('noklyr_s3_guard_');
      addTearDown(() => wsDir.delete(recursive: true));
      final store = WorkspaceStore(rootDir: wsDir);
      final mount = S3VfsMount(
        storageRepository: storageRepo,
        s3Service: S3Service(httpClient: client),
        maxReadBytes: 256,
        maxListPages: 2,
        maxListEntries: 100,
      );
      final vfs = NoklyrVfs(
        workspace: store,
        s3Mount: mount,
        maxRemoteGrepFiles: 3,
      );

      final listed = await vfs.listDetailed('/s3/Prod S3/logs');
      expect(pageCalls, 2); // Capped at maxListPages = 2
      expect(listed.truncated, isTrue);
      expect(listed.entries, hasLength(12));

      final grepRes = await vfs.grepDetailed('match', basePath: '/s3/Prod S3/logs');
      expect(getCalls, 3); // Capped at maxRemoteGrepFiles = 3
      expect(grepRes.scanCapped, isTrue);
      expect(grepRes.truncated, isTrue);
      expect(grepRes.matches, hasLength(3));

      await expectLater(
        () => vfs.read('/s3/Prod S3/logs/huge.bin'),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
        ),
      );

      final offlineVfs = NoklyrVfs(
        workspace: store,
        s3Mount: S3VfsMount(
          storageRepository: storageRepo,
          s3Service: S3Service(
            httpClient: MockClient((_) async => throw const SocketException('offline')),
          ),
        ),
      );
      await expectLater(
        () => offlineVfs.read('/s3/Prod S3/logs/app.env'),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.mountDisconnected),
        ),
      );
    });

    test('NodesVfsMount & CompanionVfsMount map timeouts/disconnects and enforce size/call limits', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final nodesRepo = NodesRepository(database: db);
      await nodesRepo.createNode(
        label: 'vps',
        host: '10.0.0.10',
        username: 'ops',
        authKind: SshAuthKind.password,
        password: 'pw',
      );

      var sshCalls = 0;
      final bigSsh = _FakeSshService((cmd) async {
        sshCalls++;
        if (cmd.contains('head -c')) {
          return SnippetExecutionResult(
            command: cmd,
            stdout: List.filled(200, 'X').join(),
            stderr: '',
            exitCode: 0,
            durationMs: 5,
          );
        }
        return SnippetExecutionResult(
          command: cmd,
          stdout: 'dir1/\ndir2/\ndir3/\n',
          stderr: '',
          exitCode: 0,
          durationMs: 5,
        );
      });
      final wsDir = await Directory.systemTemp.createTemp('noklyr_node_guard_');
      addTearDown(() => wsDir.delete(recursive: true));
      final store = WorkspaceStore(rootDir: wsDir);
      final nodesMount = NodesVfsMount(
        nodesRepository: nodesRepo,
        sshService: bigSsh,
        maxReadBytes: 100,
        maxSshListCalls: 2,
      );

      await expectLater(
        () => nodesMount.read(VfsPath.parse('/nodes/vps/var/log/huge.log')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
        ),
      );
      await expectLater(
        () => nodesMount.edit(
          VfsPath.parse('/nodes/vps/var/log/huge.log'),
          oldText: 'X',
          newText: 'Y',
        ),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
        ),
      );

      sshCalls = 0;
      final nodeList = await nodesMount.listDetailed(VfsPath.parse('/nodes/vps/etc'), depth: 3);
      expect(sshCalls, 2);
      expect(nodeList.truncated, isTrue);

      final timeoutMount = NodesVfsMount(
        nodesRepository: nodesRepo,
        sshService: _FakeSshService((cmd) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return SnippetExecutionResult(
            command: cmd,
            stdout: '',
            stderr: '',
            exitCode: 0,
            durationMs: 200,
          );
        }),
        timeout: const Duration(milliseconds: 30),
      );
      await expectLater(
        () => timeoutMount.read(VfsPath.parse('/nodes/vps/etc/hosts')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.mountDisconnected),
        ),
      );

      // Companion mount: unpaired -> mountDisconnected; 413 too_large -> fileTooLarge.
      final unpairedMount = CompanionVfsMount();
      await expectLater(
        () => unpairedMount.read(VfsPath.parse('/companion/pc/proj/file.txt')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.mountDisconnected),
        ),
      );

      final largeCompanionClient = MockClient((req) async {
        if (req.url.path.endsWith('/projects')) {
          return http.Response(
            jsonEncode({
              'projects': [
                {'id': 'p1', 'name': 'repo', 'path': '/repo', 'read': true, 'write': true},
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'error': {'code': 'too_large', 'message': 'File too large'},
          }),
          413,
        );
      });
      final companionMount = CompanionVfsMount(
        companionsProvider: () async => [
          MountedCompanion(
            id: 'pc1',
            label: 'desktop',
            service: CompanionService(
              base: Uri.parse('http://127.0.0.1:8765'),
              token: 'tok',
              httpClient: largeCompanionClient,
            ),
          ),
        ],
      );
      await expectLater(
        () => companionMount.read(VfsPath.parse('/companion/desktop/repo/huge.iso')),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
        ),
      );

      // Uniform structured LLM error payload from FileDrivenToolHost.
      final host = FileDrivenToolHost(
        vfs: NoklyrVfs(workspace: store),
        inner: _FakeInnerHost(const []),
      );
      const fsRead = HarnessToolDefinition(
        name: 'fs_read',
        description: 'read',
        inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
        source: HarnessToolSource.localVfs,
      );
      final s3Err = jsonDecode(
        await host.execute(fsRead, {'path': '/s3/unmounted/b/k'}),
      ) as Map<String, dynamic>;
      expect(s3Err['ok'], isFalse);
      expect(s3Err['error_code'], 'mountDisconnected');
      expect(s3Err['retryable'], isTrue);
    });

    test('migrateFromDriftOnce handles concurrent calls and colliding game slugs idempotently', () async {
      final wsDir = await Directory.systemTemp.createTemp('noklyr_mig_conc_');
      addTearDown(() => wsDir.delete(recursive: true));
      final store = WorkspaceStore(rootDir: wsDir);

      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final agentRepo = AgentRepository(database: db);
      final artifactsRepo = ArtifactsRepository(db);
      final gamesRepo = MiniGamesRepository(db, artifactsRepository: artifactsRepo);

      await agentRepo.setMemory('k1', 'v1');
      await gamesRepo.createGame(
        title: 'Space',
        description: 'v1',
        htmlCode: '<h1>One</h1>',
      );
      await gamesRepo.createGame(
        title: 'Space',
        description: 'v2',
        htmlCode: '<h1>Two</h1>',
      );

      await Future.wait([
        store.migrateFromDriftOnce(
          agentRepository: agentRepo,
          artifactsRepository: artifactsRepo,
          miniGamesRepository: gamesRepo,
        ),
        store.migrateFromDriftOnce(
          agentRepository: agentRepo,
          artifactsRepository: artifactsRepo,
          miniGamesRepository: gamesRepo,
        ),
      ]);

      final mem = await store.read(VfsPath.parse('/MEMORY.md'));
      expect('**k1**'.allMatches(mem.content).length, 1);
      final games = await store.glob('**/index.html', basePath: VfsPath.parse('/minigames'));
      expect(games, hasLength(2));
    });
  });
}

class _FakeSshService extends SshService {
  const _FakeSshService(this._onExec);
  final Future<SnippetExecutionResult> Function(String command) _onExec;

  @override
  Future<SnippetExecutionResult> execOneShot(
    SshNode node,
    String command, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) =>
      _onExec(command);
}