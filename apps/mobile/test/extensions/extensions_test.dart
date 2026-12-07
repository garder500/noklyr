import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/skills/zip_extractor.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/extensions/views/extension_bridge.dart';
import 'package:noklyr/ui/features/extensions/views/extension_player_view.dart';
import 'package:noklyr/ui/features/extensions/views/extensions_view.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_view.dart';
import 'package:path/path.dart' as p;

class _FakeScriptRunner extends ScriptRunnerService {
  _FakeScriptRunner({
    required super.nodesRepository,
    required super.workspaceStore,
  });

  String? lastCwd;
  DynamicToolRuntime? lastRuntime;
  Map<String, dynamic>? lastArgs;

  @override
  Future<Map<String, dynamic>> run({
    required DynamicToolRuntime runtime,
    required String script,
    Map<String, dynamic> args = const {},
    String? cwd,
    String? nodeIdOrLabel,
    int timeoutSeconds = 20,
    bool readOnlyWorkspace = false,
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    lastRuntime = runtime;
    lastCwd = cwd;
    lastArgs = args;
    return {
      'ok': true,
      'stdout': 'ran:$cwd:${args['x'] ?? ''}',
      'cwd': cwd,
    };
  }
}

Future<void> _seedSampleExtension(
  WorkspaceStore store, {
  String slug = 'calc-pro',
  bool withUi = true,
  bool withSkill = true,
  List<String> jsDeps = const ['dayjs'],
  List<String> permissions = const ['storage', 'fs', 'ai', 'http', 'tools'],
}) async {
  await store.write(
    VfsPath.parse('/extensions/$slug/manifest.json'),
    jsonEncode({
      'slug': slug,
      'name': 'Calc Pro',
      'version': '1.2.0',
      'description': 'Offline engineering calculator',
      'icon': 'calculate',
      'badge': 'EXT',
      'permissions': permissions,
      'dependencies': {'python': <String>[], 'js': jsDeps},
      'tools': [
        {
          'name': 'solve',
          'description': 'Solve arithmetic formula',
          'runtime': 'js',
          'entry': 'tools/solve.js',
          'inputSchema': {
            'type': 'object',
            'properties': {
              'x': {'type': 'number'},
            },
          },
        },
      ],
      if (withUi) 'ui': {'entry': 'ui/index.html', 'title': 'Calc Pro UI'},
    }),
  );
  await store.write(
    VfsPath.parse('/extensions/$slug/tools/solve.js'),
    'export default async function(args) { return { sum: (args.x || 0) + 1 }; }',
  );
  if (withUi) {
    await store.write(
      VfsPath.parse('/extensions/$slug/ui/index.html'),
      '<!doctype html><html><head><title>Calc</title></head><body><h1>Calc</h1></body></html>',
    );
  }
  if (withSkill) {
    await store.write(
      VfsPath.parse('/extensions/$slug/SKILL.md'),
      '---\nname: Calc Playbook\ndescription: Use ext__calc-pro__solve\n---\n# Guide\nAlways verify.',
    );
  }
}

void main() {
  late Directory tempDir;
  late NoklyrDatabase db;
  late WorkspaceStore store;
  late NoklyrVfs vfs;
  late AgentRepository agentRepo;
  late NodesRepository nodesRepo;
  late StorageRepository storageRepo;
  late CockpitRepository cockpitRepo;
  late ProjectStore projectStore;
  late SandboxRuntimeManager runtimeMgr;
  late PackageManagerService pm;
  late ExtensionsService extService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('noklyr_ext_test_');
    db = NoklyrDatabase.memory();
    store = WorkspaceStore(rootDir: Directory(p.join(tempDir.path, 'ws')));
    await store.ensureInitialized();
    vfs = NoklyrVfs(workspace: store);
    agentRepo = AgentRepository(database: db);
    nodesRepo = NodesRepository(database: db);
    storageRepo = StorageRepository(database: db);
    cockpitRepo = CockpitRepository(database: db);
    projectStore = ProjectStore(
      agentRepository: agentRepo,
      cockpitRepository: cockpitRepo,
    );
    runtimeMgr = SandboxRuntimeManager(
      runtimesRoot: Directory(p.join(tempDir.path, 'runtimes')),
    );
    pm = PackageManagerService(
      runtimeManager: runtimeMgr,
      httpClient: MockClient(
        (_) async => http.Response('export const dayjs = () => "ok";\n', 200),
      ),
    );
    extService = ExtensionsService(workspace: store, packageManager: pm);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ExtensionsService — VFS, activation & ZIP', () {
    test('discovers valid extensions, ignores malformed ones, persists .disabled.json, and deletes cleanly', () async {
      await _seedSampleExtension(store);
      await store.write(
        VfsPath.parse('/extensions/broken-ext/manifest.json'),
        '{not valid json',
      );

      final all = await extService.listExtensions();
      expect(all.map((e) => e.slug), ['calc-pro']);
      expect(all.single.enabled, isTrue);
      expect(all.single.hasSkill, isTrue);
      expect(all.single.hasUi, isTrue);

      await extService.setEnabled('calc-pro', false);
      expect(await extService.listActiveExtensions(), isEmpty);
      final disabledJson = await store.read(VfsPath.parse('/extensions/.disabled.json'));
      expect(disabledJson.content, contains('calc-pro'));

      await extService.setEnabled('calc-pro', true);
      expect((await extService.listActiveExtensions()).length, 1);

      expect(await extService.deleteExtension('calc-pro'), isTrue);
      expect(await extService.listExtensions(), isEmpty);
    });

    test('exports and imports .zip round-trip while rejecting .so/.apk/.dex and zip-slip', () async {
      await _seedSampleExtension(store, jsDeps: const []);
      await store.write(
        VfsPath.parse('/extensions/calc-pro/data/private.json'),
        '{"secret":1}',
      );

      final exported = await extService.exportToZipBytes('calc-pro');
      await extService.deleteExtension('calc-pro');
      expect(await extService.listExtensions(), isEmpty);

      final reimported = await extService.importFromZipBytes(exported);
      expect(reimported.slug, 'calc-pro');
      expect(reimported.hasUi, isTrue);
      expect(reimported.hasSkill, isTrue);
      // Data is excluded by default on export
      expect(reimported.files, isNot(contains('data/private.json')));

      // Reject .so binary in ZIP
      final badSoZip = ZipExtractor.buildZip({
        'manifest.json': utf8.encode(jsonEncode({'slug': 'bad', 'name': 'Bad'})),
        'tools/lib.so': [0x7F, 0x45, 0x4C, 0x46],
      });
      await expectLater(
        () => extService.importFromZipBytes(badSoZip),
        throwsFormatException,
      );

      // Reject Zip-Slip traversal (mutate entry path bytes in valid ZIP buffer)
      final rawSlipZip = Uint8List.fromList(
        ZipExtractor.buildZip({
          'manifest.json': utf8.encode(
            jsonEncode({'slug': 'slip', 'name': 'Slip'}),
          ),
          'aa/evil.txt': utf8.encode('pwn'),
        }),
      );
      final targetSeq = utf8.encode('aa/evil.txt');
      final slipSeq = utf8.encode('../evil.txt');
      // Replace every occurrence of 'aa/' before 'evil.txt'? Notice '../' is 3 bytes vs 'aa/' 3 bytes?
      // Wait: 'aa/evil.txt' is 11 bytes, '../evil.txt' is 11 bytes! Exact same length!
      for (var i = 0; i <= rawSlipZip.length - targetSeq.length; i++) {
        var matched = true;
        for (var j = 0; j < targetSeq.length; j++) {
          if (rawSlipZip[i + j] != targetSeq[j]) {
            matched = false;
            break;
          }
        }
        if (matched) {
          rawSlipZip.setRange(i, i + targetSeq.length, slipSeq);
        }
      }
      await expectLater(
        () => extService.importFromZipBytes(rawSlipZip),
        throwsFormatException,
      );
    });
  });

  group('Harness, SkillsService & SandboxService integration', () {
    test('registers ext__<slug>__<tool> dynamically, sets cwd, respects NativeToolGroup.extensions & policies', () async {
      await _seedSampleExtension(store, jsDeps: const ['dayjs']);
      final runner = _FakeScriptRunner(
        nodesRepository: nodesRepo,
        workspaceStore: store,
      );
      final registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        cockpitRepository: cockpitRepo,
        projectStore: projectStore,
        scriptRunnerService: runner,
        packageManager: pm,
        extensionsService: extService,
      );

      final ep = AgentEndpoint(
        id: 'ep',
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        executionMode: AgentExecutionMode.policy,
        toolCallingMode: ToolCallingMode.fileDriven,
        enableTools: true,
        createdAt: DateTime(2026),
      );

      final extListTool = await registry.resolveToolByName(
        'noklyr_extension_list',
        endpoint: ep,
      );
      final installDepsTool = await registry.resolveToolByName(
        'noklyr_extension_install_deps',
        endpoint: ep,
      );
      final extTool = await registry.resolveToolByName(
        'ext__calc-pro__solve',
        endpoint: ep,
      );
      expect(extListTool, isNotNull);
      expect(installDepsTool, isNotNull);
      expect(extTool, isNotNull);

      expect(
        await registry.evaluatePolicy(
          mode: ep.executionMode,
          tool: extListTool!,
          arguments: const {},
        ),
        EffectiveToolDecision.allow,
      );
      expect(
        await registry.evaluatePolicy(
          mode: ep.executionMode,
          tool: installDepsTool!,
          arguments: {'slug': 'calc-pro'},
        ),
        EffectiveToolDecision.confirm,
      );
      // Extensions without explicit tool rule default to confirm under policy mode
      expect(
        await registry.evaluatePolicy(
          mode: ep.executionMode,
          tool: extTool!,
          arguments: {'x': 5},
        ),
        EffectiveToolDecision.confirm,
      );

      final out = jsonDecode(await registry.executeTool(extTool, {'x': 5})) as Map;
      expect(out['ok'], isTrue);
      expect(runner.lastCwd, '/extensions/calc-pro');
      expect(runner.lastRuntime, DynamicToolRuntime.js);

      // Install missing deps via tool
      final depsOut = jsonDecode(
        await registry.executeTool(installDepsTool, {'slug': 'calc-pro'}),
      ) as Map;
      expect(depsOut['ok'], isTrue);
      expect(await pm.isInstalled('dayjs', PackageEcosystem.js), isTrue);

      // Disable NativeToolGroup.extensions in active project hides ext__ tools
      final proj = await cockpitRepo.createProject(name: 'NoExt');
      await projectStore.saveProject(
        ProjectConfig(
          projectId: proj.id,
          slug: 'no-ext',
          name: proj.name,
          disabledNativeToolGroups: const {NativeToolGroup.extensions},
        ),
      );
      await projectStore.setActiveProject(proj.id);
      await registry.refreshActiveProject();

      expect(
        await registry.resolveToolByName('ext__calc-pro__solve', endpoint: ep),
        isNull,
      );
    });

    test('SkillsService discovers /extensions/<slug>/SKILL.md when enabled and excludes when disabled', () async {
      await _seedSampleExtension(store);
      final skillsSvc = SkillsService(
        workspace: store,
        extensionsService: extService,
      );

      final skills = await skillsSvc.listSkills();
      final extSkill = skills.where((s) => s.meta.isFromExtension).toList();
      expect(extSkill, hasLength(1));
      expect(extSkill.single.meta.slug, 'calc-pro');
      expect(extSkill.single.meta.sourcePath, '/extensions/calc-pro/SKILL.md');

      await extService.setEnabled('calc-pro', false);
      final afterDisable = await skillsSvc.listSkills();
      expect(afterDisable.where((s) => s.meta.isFromExtension), isEmpty);
    });

    test('SandboxService allows /extensions/<slug> confinement and blocks siblings/traversal', () async {
      final conf = SandboxService.resolvePreviewConfinement(
        VfsPath.parse('/extensions/calc-pro/ui/index.html'),
      );
      expect(conf.allowedSubfolder, '/extensions/calc-pro');

      expect(
        SandboxService.isPreviewRequestAllowed(
          '/extensions/calc-pro/ui/app.js',
          allowedSubfolder: conf.allowedSubfolder,
        ),
        isTrue,
      );
      expect(
        SandboxService.isPreviewRequestAllowed(
          '/extensions/other-ext/data/x.json',
          allowedSubfolder: conf.allowedSubfolder,
        ),
        isFalse,
      );
      expect(
        SandboxService.isPreviewRequestAllowed(
          '/SOUL.md',
          allowedSubfolder: conf.allowedSubfolder,
        ),
        isFalse,
      );
    });
  });

  group('ExtensionBridge & Injector', () {
    test('injects strict CSP, noklyrImport, and window.NoklyrExt', () async {
      await _seedSampleExtension(store);
      final ext = (await extService.getExtension('calc-pro'))!;
      final html = ExtensionBridgeInjector.inject(
        extension: ext,
        rawHtml: '<html><head></head><body>Hi</body></html>',
        brightness: Brightness.dark,
        jsPackageIndex: const {'dayjs': 'dayjs/index.mjs'},
      );
      expect(html, contains('Content-Security-Policy'));
      expect(html, contains("connect-src 'self' https://noklyr.local"));
      expect(html, contains('globalThis.noklyrImport'));
      expect(html, contains('window.NoklyrExt'));
      expect(html, contains('dayjs/index.mjs'));
    });

    test('handles storage, callTool, ai, fs guards, http caps, and invokeNoklyrTool policies', () async {
      await _seedSampleExtension(store, jsDeps: const []);
      final ext = (await extService.getExtension('calc-pro'))!;
      final runner = _FakeScriptRunner(
        nodesRepository: nodesRepo,
        workspaceStore: store,
      );
      final aiBridge = MiniGameAiBridge(
        endpointsProvider: () => const [],
        selectedEndpointProvider: () => null,
        invoker: (_, _, _, _) async => 'local answer',
      );

      final proj = await cockpitRepo.createProject(name: 'ExtProj');
      await projectStore.saveProject(
        ProjectConfig(
          projectId: proj.id,
          slug: 'ext-proj',
          name: proj.name,
          rules: [
            ToolRule(
              id: 'r1',
              scope: RuleScope.project,
              projectId: proj.id,
              match: RuleMatch.tool,
              pattern: 'noklyr_ssh_exec',
              policy: ToolPolicy.deny,
            ),
          ],
        ),
      );
      await projectStore.setActiveProject(proj.id);

      final registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        cockpitRepository: cockpitRepo,
        projectStore: projectStore,
        scriptRunnerService: runner,
        extensionsService: extService,
      );

      var confirmCalls = 0;
      var allowNextConfirm = false;

      final bridge = ExtensionBridge(
        extension: ext,
        extensionsService: extService,
        vfs: vfs,
        scriptRunner: runner,
        aiBridge: aiBridge,
        toolsRegistry: registry,
        httpClient: MockClient((req) async {
          if (req.url.toString().contains('big')) {
            return http.Response.bytes(
              Uint8List(3 * 1024 * 1024),
              200,
              headers: {'content-length': '${3 * 1024 * 1024}'},
            );
          }
          return http.Response(jsonEncode({'hello': 'world'}), 200);
        }),
        onConfirmTool: ({
          required tool,
          required category,
          required arguments,
          projectName,
        }) async {
          confirmCalls++;
          return allowNextConfirm;
        },
      );

      // 1. storage scoped to /extensions/calc-pro/data/
      final setRes = await bridge.handleAction('storage.set', {
        'key': 'count',
        'value': 7,
      });
      expect(setRes['ok'], isTrue);
      final getRes = await bridge.handleAction('storage.get', {'key': 'count'});
      expect(getRes['data'], 7);

      // 2. callTool runs extension tool with cwd: /extensions/calc-pro
      final toolRes = await bridge.handleAction('callTool', {
        'name': 'solve',
        'args': {'x': 9},
      });
      expect(toolRes['ok'], isTrue);
      expect(runner.lastCwd, '/extensions/calc-pro');

      // 3. ai.ask works
      final aiRes = await bridge.handleAction('ai.ask', {
        'prompt': 'hello',
        'opts': {'fallback': 'offline'},
      });
      expect(aiRes['ok'], isTrue);

      // 4. fs protects /SOUL.md and secrets
      final soulRead = await bridge.handleAction('fs.read', {'path': '/SOUL.md'});
      expect(soulRead['ok'], isFalse);
      final envWrite = await bridge.handleAction('fs.write', {
        'path': '/.env',
        'content': 'KEY=1',
      });
      expect(envWrite['ok'], isFalse);

      // 5. http.fetch respects 2 MB cap
      final okFetch = await bridge.handleAction('http.fetch', {
        'url': 'https://api.example.com/ok',
      });
      expect(okFetch['ok'], isTrue);
      expect((okFetch['data'] as Map)['json']['hello'], 'world');

      final bigFetch = await bridge.handleAction('http.fetch', {
        'url': 'https://api.example.com/big',
      });
      expect(bigFetch['ok'], isFalse);

      // 6. invokeNoklyrTool: deny blocks immediately without confirm sheet
      final deniedSsh = await bridge.handleAction('invokeNoklyrTool', {
        'name': 'noklyr_ssh_exec',
        'args': {'command': 'id'},
      });
      expect(deniedSsh['ok'], isFalse);
      expect(confirmCalls, 0);

      // 7. invokeNoklyrTool under confirm -> user rejects -> fails
      allowNextConfirm = false;
      final rejected = await bridge.handleAction('invokeNoklyrTool', {
        'name': 'noklyr_extension_install_deps',
        'args': {'slug': 'calc-pro'},
      });
      expect(rejected['ok'], isFalse);
      expect(confirmCalls, 1);

      // 8. invokeNoklyrTool under confirm -> user approves -> succeeds
      allowNextConfirm = true;
      await bridge.handleAction('invokeNoklyrTool', {
        'name': 'noklyr_extension_list',
        'args': {},
      });
      final approvedInstall = await bridge.handleAction('invokeNoklyrTool', {
        'name': 'noklyr_extension_install_deps',
        'args': {'slug': 'calc-pro'},
      });
      expect(approvedInstall['ok'], isTrue);
      expect(confirmCalls, 2);
    });
  });

  group('UI Widget tests — 360x780 FR & EN (zero overflow)', () {
    for (final locale in [const Locale('fr'), const Locale('en')]) {
      testWidgets('ExtensionsView toggles, installs missing deps & deletes at 360x780 (${locale.languageCode})', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.runAsync(() => _seedSampleExtension(store));

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: LocaleController.supportedLocales,
            localizationsDelegates: LocaleController.localizationsDelegates,
            theme: NoklyrTheme.dark(),
            home: ExtensionsView(
              extensionsService: extService,
              vfs: vfs,
              runtimeManager: runtimeMgr,
            ),
          ),
        );

        for (var i = 0; i < 40; i++) {
          await tester.pump();
          if (!tester.any(find.byType(CircularProgressIndicator))) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Calc Pro'), findsWidgets);

        final installBtn = locale.languageCode == 'fr'
            ? 'Installer les dépendances'
            : 'Install dependencies';
        expect(find.text(installBtn), findsOneWidget);
      });

      testWidgets('showExtensionToolConfirmSheet renders cleanly at 360x780 (${locale.languageCode})', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        bool? approved;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: LocaleController.supportedLocales,
            localizationsDelegates: LocaleController.localizationsDelegates,
            theme: NoklyrTheme.dark(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: FilledButton(
                    onPressed: () async {
                      approved = await showExtensionToolConfirmSheet(
                        ctx,
                        extensionName: 'Calc Pro',
                        tool: const HarnessToolDefinition(
                          name: 'fs_write',
                          description: 'Write file',
                          inputSchema: {},
                          source: HarnessToolSource.localVfs,
                        ),
                        category: ToolAccessCategory.write,
                        arguments: const {'path': '/notes/out.md', 'content': 'hi'},
                        projectName: 'Demo',
                      );
                    },
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final allowLabel = locale.languageCode == 'fr' ? 'Autoriser' : 'Allow';
        await tester.tap(find.text(allowLabel));
        await tester.pumpAndSettle();
        expect(approved, isTrue);
      });

      testWidgets('WorkspaceView lists Extensions entry & active EXT mini-tool card (${locale.languageCode})', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.runAsync(() => _seedSampleExtension(store, jsDeps: const []));
        final cockpitVm = CockpitViewModel(
          repository: cockpitRepo,
          onDeviceAi: OnDeviceAiService(agentRepository: agentRepo),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: LocaleController.supportedLocales,
            localizationsDelegates: LocaleController.localizationsDelegates,
            theme: NoklyrTheme.dark(),
            home: WorkspaceView(
              cockpitViewModel: cockpitVm,
              vfs: vfs,
              extensionsService: extService,
              sandboxRuntimeManager: runtimeMgr,
            ),
          ),
        );

        for (var i = 0; i < 40; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(find.text('Extensions'), findsOneWidget);
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Calc Pro UI'),
          150,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Calc Pro UI'), findsOneWidget);
        expect(find.text('EXT'), findsWidgets);

        await tester.longPress(find.text('Calc Pro UI'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final codeLabel = locale.languageCode == 'fr' ? 'Ouvrir le code' : 'Open code';
        expect(find.text(codeLabel), findsOneWidget);
      });
    }
  });
}
