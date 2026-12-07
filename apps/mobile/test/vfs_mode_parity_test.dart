import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// Sandbox inerte : ce test ne vérifie que le routage, jamais l'exécution JS.
class _NoopSandbox implements CodeSandbox {
  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async => const CodeSandboxResult(ok: true, result: 'noop');
}

/// L'unique API fichiers, disponible dans les trois modes.
const _fsToolNames = <String>[
  'fs_delete',
  'fs_edit',
  'fs_glob',
  'fs_grep',
  'fs_ls',
  'fs_read',
  'fs_write',
];

/// Doublons S3 supprimés : `fs_*` les couvre sur `/s3` (une seule API fichiers).
const _removedS3Tools = <String>[
  'noklyr_list_buckets',
  'noklyr_s3_delete',
  'noklyr_s3_list',
  'noklyr_s3_patch_text',
  'noklyr_s3_read_text',
  'noklyr_s3_write_text',
];

const _modes = <ToolCallingMode>[
  ToolCallingMode.fileDriven,
  ToolCallingMode.code,
  ToolCallingMode.classic,
];

AgentEndpoint _endpoint(ToolCallingMode mode) => AgentEndpoint(
  id: 'ep-${mode.name}',
  label: mode.label,
  baseUrl: 'https://example.test',
  kind: AgentBackendKind.anthropic,
  model: 'claude-sonnet-4-6',
  executionMode: AgentExecutionMode.policy,
  toolCallingMode: mode,
  createdAt: DateTime.utc(2026, 12, 7),
);

ToolExecutionContext _context() => ToolExecutionContext(
  onProgressUpdate: (_) async {},
  requestApproval:
      ({
        required String toolName,
        required String inputJson,
        String? target,
      }) async => true,
  isCancelled: () => false,
  onCancel: (_) {},
);

HarnessToolDefinition _toolNamed(
  List<HarnessToolDefinition> catalog,
  String name,
) => catalog.firstWhere((t) => t.name == name);

void main() {
  late Directory root;
  late NoklyrDatabase db;
  late NoklyrVfs vfs;
  late CodeModeToolHost codeHost;
  late FileDrivenToolHost host;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('noklyr_parity');
    final store = WorkspaceStore(rootDir: root);
    await store.ensureInitialized();
    vfs = NoklyrVfs(workspace: store);
    db = NoklyrDatabase.memory();
    final registry = LocalToolsRegistry(
      nodesRepository: NodesRepository(database: db),
      storageRepository: StorageRepository(database: db),
      agentRepository: AgentRepository(database: db),
      cockpitRepository: CockpitRepository(database: db),
    );
    codeHost = CodeModeToolHost(
      inner: LocalToolsHost(registry),
      sandbox: _NoopSandbox(),
    );
    host = FileDrivenToolHost(vfs: vfs, inner: codeHost);
  });

  tearDown(() async {
    await db.close();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('Une seule API fichiers dans les trois modes', () {
    test('File et Classic listent les 7 fs_*, Code les expose via le SDK', () async {
      for (final mode in [
        ToolCallingMode.fileDriven,
        ToolCallingMode.classic,
      ]) {
        final names = (await host.catalog(
          _endpoint(mode),
        )).map((t) => t.name).toList();
        expect(names, containsAll(_fsToolNames), reason: 'mode ${mode.label}');
      }
      // Code Mode garde son catalogue externe figé (prompt caching) : les
      // primitives passent par `noklyr.fs.*` dans le préambule JS.
      final codeNames = (await host.catalog(
        _endpoint(ToolCallingMode.code),
      )).map((t) => t.name).toList();
      expect(
        codeNames,
        [CodeModeCatalog.executeToolName, CodeModeCatalog.searchToolName],
      );
    });

    test('le catalogue Code reste trié et garde son duo figé', () async {
      final codeEp = _endpoint(ToolCallingMode.code);
      final names = (await host.catalog(codeEp)).map((t) => t.name).toList();
      expect(names, [...names]..sort(), reason: 'tri alphabétique stable');
      expect(
        names,
        containsAll([
          CodeModeCatalog.executeToolName,
          CodeModeCatalog.searchToolName,
        ]),
      );
      // L'hôte Code interne n'expose toujours que le duo (prompt caching).
      expect(
        (await codeHost.catalog(codeEp)).map((t) => t.name).toList(),
        [CodeModeCatalog.executeToolName, CodeModeCatalog.searchToolName],
      );
    });

    test('Classic ne liste plus les doublons S3', () async {
      final names = (await host.catalog(
        _endpoint(ToolCallingMode.classic),
      )).map((t) => t.name).toSet();
      for (final removed in _removedS3Tools) {
        expect(names, isNot(contains(removed)), reason: removed);
      }
      // Ce que le VFS ne sait pas exprimer reste exposé.
      // Outils métier non représentables en VFS : toujours là.
      expect(names, contains('noklyr_s3_presign_url'));
      expect(names, contains('noklyr_list_nodes'));
      // `device_files_*` n'a pas d'équivalent VFS (stockage du téléphone) : il
      // reste dans le catalogue interne, filtré par les permissions d'accès.
      expect(names, containsAll(_fsToolNames));
    });

    test('web_search et web_scrape sont exposés en File, Classic et Plan', () async {
      for (final mode in [
        ToolCallingMode.fileDriven,
        ToolCallingMode.classic,
      ]) {
        final names = (await host.catalog(
          _endpoint(mode),
        )).map((t) => t.name).toSet();
        expect(names, containsAll(['web_search', 'web_scrape']), reason: mode.label);
      }

      await vfs.runWithAccessLock(AgentViewModel.planAccessLock(), () async {
        final planEp = _endpoint(ToolCallingMode.plan);
        final planNames = (await host.catalog(planEp)).map((t) => t.name).toSet();
        expect(planNames, containsAll(['web_search', 'web_scrape']));
      });
    });

    test('le SDK Code Mode expose noklyr.fs.* dans le prelude JS', () async {
      final codeEp = _endpoint(ToolCallingMode.code);
      final bindings = await codeHost.sdkBindings(codeEp);
      expect(
        bindings.map((b) => b.sdkPath),
        containsAll([
          'noklyr.fs.ls',
          'noklyr.fs.glob',
          'noklyr.fs.read',
          'noklyr.fs.write',
          'noklyr.fs.edit',
          'noklyr.fs.grep',
          'noklyr.fs.delete',
        ]),
      );

      final prelude = CodeModeCatalog.buildSdkPreludeJs(bindings);
      for (final method in [
        'ls',
        'glob',
        'read',
        'write',
        'edit',
        'grep',
        'delete',
      ]) {
        expect(
          prelude,
          contains('globalThis.noklyr.fs.$method ='),
          reason: 'noklyr.fs.$method',
        );
      }
      expect(
        await host.systemPromptSuffix(codeEp),
        contains('- noklyr.fs (7 tools)'),
      );
    });
  });

  group('Verrou Plan Mode identique dans les trois modes', () {
    test('fs_write hors /plans est refusé, /plans/x.md accepté', () async {
      for (final mode in _modes) {
        await vfs.runWithAccessLock(AgentViewModel.planAccessLock(), () async {
          final label = 'mode ${mode.label}';
          final ep = _endpoint(mode);
          final catalog = await host.catalog(ep);
          final fsWrite = _toolNamed(catalog, 'fs_write');

          expect(
            await host.decide(ep, fsWrite, {
              'path': '/workspace/x.md',
              'content': 'interdit',
            }),
            EffectiveToolDecision.deny,
            reason: label,
          );
          final refused = await host.executeWithContext(ep, fsWrite, {
            'path': '/workspace/x.md',
            'content': 'interdit',
          }, _context());
          expect(refused, contains('"ok":false'), reason: label);
          expect(refused, contains('policyBlocked'), reason: label);

          expect(
            await host.decide(ep, fsWrite, {
              'path': '/plans/x.md',
              'content': '# Plan',
            }),
            isNot(EffectiveToolDecision.deny),
            reason: label,
          );
          final allowed = await host.executeWithContext(ep, fsWrite, {
            'path': '/plans/x.md',
            'content': '# Plan\n\n1. Étape',
          }, _context());
          expect(allowed, contains('"written":true'), reason: label);
          expect(
            (await vfs.read('/plans/x.md')).content,
            contains('1. Étape'),
            reason: label,
          );
        });
      }
    });
  });
}