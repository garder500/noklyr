import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/skills/zip_extractor.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/sandbox/views/sandbox_runtimes_view.dart';
import 'package:path/path.dart' as p;

class _NoopSandbox implements CodeSandbox {
  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async =>
      const CodeSandboxResult(ok: true, result: 'noop');
}

String _sha(List<int> bytes) => sha256.convert(bytes).toString();

Uint8List _purePyWheel(String pkg, {Map<String, List<int>> extra = const {}}) {
  return ZipExtractor.buildZip({
    '$pkg/__init__.py': utf8.encode('VALUE = 42\n'),
    '$pkg-1.0.0.dist-info/METADATA': utf8.encode('Name: $pkg\nVersion: 1.0.0\n'),
    ...extra,
  });
}

void main() {
  late Directory tempDir;
  late Directory runtimesDir;
  late SandboxRuntimeManager runtimeMgr;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('noklyr_pm_test_');
    runtimesDir = Directory(p.join(tempDir.path, 'runtimes'));
    await runtimesDir.create(recursive: true);
    runtimeMgr = SandboxRuntimeManager(runtimesRoot: runtimesDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('PackageManagerService — Python', () {
    test('installs from pyodide-lock.json with transitive dependency and strict SHA-256', () async {
      final depBytes = _purePyWheel('base_helper');
      final rootBytes = _purePyWheel('smart_lib');
      final depSha = _sha(depBytes);
      final rootSha = _sha(rootBytes);

      await runtimeMgr.pyodideDirectory.create(recursive: true);
      final lockFile = File(
        p.join(runtimeMgr.pyodideDirectory.path, 'pyodide-lock.json'),
      );
      await lockFile.writeAsString(
        jsonEncode({
          'packages': {
            'base-helper': {
              'name': 'base-helper',
              'version': '0.2.0',
              'file_name': 'base_helper-0.2.0-py3-none-any.whl',
              'sha256': depSha,
              'depends': <String>[],
            },
            'smart-lib': {
              'name': 'smart-lib',
              'version': '1.0.0',
              'file_name': 'smart_lib-1.0.0-py3-none-any.whl',
              'sha256': rootSha,
              'depends': ['base-helper'],
            },
          },
        }),
      );

      final client = MockClient((req) async {
        final name = req.url.pathSegments.last;
        if (name == 'base_helper-0.2.0-py3-none-any.whl') {
          return http.Response.bytes(depBytes, 200);
        }
        if (name == 'smart_lib-1.0.0-py3-none-any.whl') {
          return http.Response.bytes(rootBytes, 200);
        }
        return http.Response('Not found', 404);
      });

      final pm = PackageManagerService(
        runtimeManager: runtimeMgr,
        httpClient: client,
      );
      final res = await pm.installPython(packageName: 'smart-lib');
      expect(res.package.name, 'smart-lib');
      expect(res.package.source, PackageSourceKind.pyodideLock);
      expect(res.installedDependencies.map((d) => d.name), contains('base-helper'));
      expect(await pm.isInstalled('smart_lib', PackageEcosystem.python), isTrue);
      expect(await pm.isInstalled('base-helper', PackageEcosystem.python), isTrue);
      expect(
        await File(
          p.join(
            runtimeMgr.pyodideDirectory.path,
            'smart_lib-1.0.0-py3-none-any.whl',
          ),
        ).exists(),
        isTrue,
      );

      // SHA-256 mismatch rejects corrupt payload and cleans .tmp
      final badClient = MockClient((req) async {
        return http.Response.bytes(utf8.encode('corrupted-not-matching'), 200);
      });
      final badPm = PackageManagerService(
        runtimeManager: SandboxRuntimeManager(
          runtimesRoot: Directory(p.join(tempDir.path, 'runtimes_bad')),
        ),
        httpClient: badClient,
      );
      await badPm.runtimeManager.pyodideDirectory.create(recursive: true);
      await lockFile.copy(
        p.join(badPm.runtimeManager.pyodideDirectory.path, 'pyodide-lock.json'),
      );
      await expectLater(
        () => badPm.installPython(packageName: 'smart-lib'),
        throwsFormatException,
      );
      final leftover = badPm.runtimeManager.pyodideDirectory
          .listSync()
          .where((e) => e.path.contains('.tmp.'))
          .toList();
      expect(leftover, isEmpty);
    });

    test('installs pure-Python wheel from PyPI and rejects native-only packages', () async {
      final whlBytes = _purePyWheel('packaging');
      final whlSha = _sha(whlBytes);

      final client = MockClient((req) async {
        if (req.url.toString() == 'https://pypi.org/pypi/packaging/json') {
          return http.Response(
            jsonEncode({
              'info': {
                'name': 'packaging',
                'version': '24.1',
                'requires_dist': ['typing-extensions; extra == "dev"'],
              },
              'urls': [
                {
                  'packagetype': 'sdist',
                  'filename': 'packaging-24.1.tar.gz',
                  'url': 'https://files.pythonhosted.org/packaging-24.1.tar.gz',
                  'digests': {'sha256': 'a' * 64},
                },
                {
                  'packagetype': 'bdist_wheel',
                  'filename': 'packaging-24.1-py3-none-any.whl',
                  'url':
                      'https://files.pythonhosted.org/packaging-24.1-py3-none-any.whl',
                  'digests': {'sha256': whlSha},
                },
              ],
            }),
            200,
          );
        }
        if (req.url.toString() ==
            'https://files.pythonhosted.org/packaging-24.1-py3-none-any.whl') {
          return http.Response.bytes(whlBytes, 200);
        }
        if (req.url.toString() == 'https://pypi.org/pypi/numpy/json') {
          return http.Response(
            jsonEncode({
              'info': {'name': 'numpy', 'version': '2.0.0'},
              'urls': [
                {
                  'packagetype': 'bdist_wheel',
                  'filename': 'numpy-2.0.0-cp312-cp312-manylinux_x86_64.whl',
                  'url':
                      'https://files.pythonhosted.org/numpy-cp312-manylinux.whl',
                  'digests': {'sha256': 'b' * 64},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final pm = PackageManagerService(
        runtimeManager: runtimeMgr,
        httpClient: client,
      );
      final res = await pm.installPython(packageName: 'packaging');
      expect(res.package.source, PackageSourceKind.pypi);
      expect(res.package.version, '24.1');
      expect(res.package.sha256, whlSha);
      expect(
        await File(
          p.join(pm.wheelsDir.path, 'packaging-24.1-py3-none-any.whl'),
        ).exists(),
        isTrue,
      );

      await expectLater(
        () => pm.installPython(packageName: 'numpy', registry: 'pypi'),
        throwsFormatException,
      );
    });

    test('custom HTTPS URL validates ZIP magic bytes, rejects .so/.apk/.dex, enforces HTTPS & optional sha256', () async {
      final goodWhl = _purePyWheel('mytool');
      final goodSha = _sha(goodWhl);
      final soWhl = _purePyWheel(
        'badso',
        extra: {'badso/native.so': [0x7F, 0x45, 0x4C, 0x46]},
      );
      final apkZip = ZipExtractor.buildZip({'payload.apk': [1, 2, 3]});
      final dexZip = ZipExtractor.buildZip({'classes.dex': [1, 2, 3]});

      final client = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/good-1.0-py3-none-any.whl')) {
          return http.Response.bytes(goodWhl, 200);
        }
        if (path.endsWith('/notzip.whl')) {
          return http.Response('<html>not a zip</html>', 200);
        }
        if (path.endsWith('/has_so.whl')) {
          return http.Response.bytes(soWhl, 200);
        }
        if (path.endsWith('/has_apk.zip')) {
          return http.Response.bytes(apkZip, 200);
        }
        if (path.endsWith('/has_dex.zip')) {
          return http.Response.bytes(dexZip, 200);
        }
        return http.Response('404', 404);
      });

      final pm = PackageManagerService(
        runtimeManager: runtimeMgr,
        httpClient: client,
      );

      // Plain HTTP rejected
      await expectLater(
        () => pm.installPython(url: 'http://example.com/good-1.0-py3-none-any.whl'),
        throwsArgumentError,
      );

      // Expected SHA mismatch rejected
      await expectLater(
        () => pm.installPython(
          url: 'https://example.com/good-1.0-py3-none-any.whl',
          expectedSha256: '0' * 64,
        ),
        throwsFormatException,
      );

      // Valid wheel with matching SHA passes
      final ok = await pm.installPython(
        url: 'https://example.com/good-1.0-py3-none-any.whl',
        expectedSha256: goodSha,
      );
      expect(ok.package.source, PackageSourceKind.customUrl);
      expect(ok.package.sha256, goodSha);

      // Bad magic bytes / HTML / Play Store banned extensions rejected
      await expectLater(
        () => pm.installPython(url: 'https://example.com/notzip.whl'),
        throwsFormatException,
      );
      await expectLater(
        () => pm.installPython(url: 'https://example.com/has_so.whl'),
        throwsFormatException,
      );
      await expectLater(
        () => pm.installPython(url: 'https://example.com/has_apk.zip'),
        throwsFormatException,
      );
      await expectLater(
        () => pm.installPython(url: 'https://example.com/has_dex.zip'),
        throwsFormatException,
      );
    });
  });

  group('PackageManagerService — JS/WASM & Guardrails', () {
    test('installs ESM bundle from esm.sh (following re-export stub), jsDelivr, and custom .wasm', () async {
      final wasmBytes = Uint8List.fromList([0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]);
      final client = MockClient((req) async {
        final s = req.url.toString();
        if (s == 'https://esm.sh/dayjs?bundle') {
          return http.Response(
            'export * from "/v135/dayjs@1.11.10/es2022/dayjs.bundle.mjs";\n',
            200,
            headers: {'content-type': 'application/javascript'},
          );
        }
        if (s == 'https://esm.sh/v135/dayjs@1.11.10/es2022/dayjs.bundle.mjs') {
          return http.Response(
            'export default function dayjs() { return { format: () => "ok" }; }\n',
            200,
            headers: {'content-type': 'application/javascript'},
          );
        }
        if (s == 'https://cdn.jsdelivr.net/npm/nanoid@5.0.0/+esm') {
          return http.Response(
            'export function nanoid() { return "id123"; }\n',
            200,
            headers: {'content-type': 'application/javascript'},
          );
        }
        if (s == 'https://cdn.example.com/math.wasm') {
          return http.Response.bytes(
            wasmBytes,
            200,
            headers: {'content-type': 'application/wasm'},
          );
        }
        if (s == 'https://cdn.example.com/html_page.mjs') {
          return http.Response('<!doctype html><html>error</html>', 200);
        }
        if (s == 'https://cdn.example.com/bad.wasm') {
          return http.Response('not wasm binary', 200);
        }
        return http.Response('404', 404);
      });

      final pm = PackageManagerService(
        runtimeManager: runtimeMgr,
        httpClient: client,
      );

      final esmRes = await pm.installJs(packageName: 'dayjs');
      expect(esmRes.package.source, PackageSourceKind.esmSh);
      expect(esmRes.package.entryFile, 'dayjs/index.mjs');

      final jsdRes = await pm.installJs(
        packageName: 'nanoid@5.0.0',
        registry: 'jsdelivr',
      );
      expect(jsdRes.package.source, PackageSourceKind.jsdelivr);

      final wasmRes = await pm.installJs(url: 'https://cdn.example.com/math.wasm');
      expect(wasmRes.package.entryFile, endsWith('/module.wasm'));

      final indexJson = jsonDecode(await pm.jsIndexFile.readAsString()) as Map;
      expect(indexJson['dayjs'], 'dayjs/index.mjs');
      expect(indexJson['nanoid'], 'nanoid/index.mjs');

      await expectLater(
        () => pm.installJs(url: 'https://cdn.example.com/html_page.mjs'),
        throwsFormatException,
      );
      await expectLater(
        () => pm.installJs(url: 'https://cdn.example.com/bad.wasm'),
        throwsFormatException,
      );
    });

    test('enforces 50 MB / size cap, tracks total bytes, and removes cleanly', () async {
      final payload = Uint8List.fromList(utf8.encode('export const x = ${"1" * 2048};'));
      final smallCapPm = PackageManagerService(
        runtimeManager: runtimeMgr,
        maxPackageBytes: 512,
        httpClient: MockClient(
          (_) async => http.Response.bytes(
            payload,
            200,
            headers: {'content-type': 'application/javascript'},
          ),
        ),
      );

      await expectLater(
        () => smallCapPm.installJs(packageName: 'huge-mod'),
        throwsFormatException,
      );
      expect(await smallCapPm.listPackages(), isEmpty);

      final pm = PackageManagerService(
        runtimeManager: runtimeMgr,
        httpClient: MockClient(
          (_) async => http.Response.bytes(
            payload,
            200,
            headers: {'content-type': 'application/javascript'},
          ),
        ),
      );
      final installed = await pm.installJs(packageName: 'tiny-mod');
      expect(await pm.totalSizeBytes(), installed.package.sizeBytes);

      final removed = await pm.removePackage(
        'tiny-mod',
        ecosystem: PackageEcosystem.js,
      );
      expect(removed, isTrue);
      expect(await pm.listPackages(), isEmpty);
      expect(await pm.totalSizeBytes(), 0);
      expect(
        await Directory(p.join(pm.jsPackagesDir.path, 'tiny-mod')).exists(),
        isFalse,
      );
    });
  });

  group('PackageManager tools & UI', () {
    test('LocalToolsRegistry & FileDrivenToolHost expose package tools and enforce confirm/read policies', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final wsDir = Directory(p.join(tempDir.path, 'ws'));
      final store = WorkspaceStore(rootDir: wsDir);
      await store.ensureInitialized();
      final vfs = NoklyrVfs(workspace: store);

      final agentRepo = AgentRepository(database: db);
      final nodesRepo = NodesRepository(database: db);
      final storageRepo = StorageRepository(database: db);
      final cockpitRepo = CockpitRepository(database: db);
      final projectStore = ProjectStore(
        agentRepository: agentRepo,
        cockpitRepository: cockpitRepo,
      );

      final esmClient = MockClient(
        (_) async => http.Response('export const v = 1;\n', 200),
      );
      final pm = PackageManagerService(
        runtimeManager: runtimeMgr,
        httpClient: esmClient,
      );

      final registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        cockpitRepository: cockpitRepo,
        projectStore: projectStore,
        packageManager: pm,
      );
      final host = FileDrivenToolHost(
        vfs: vfs,
        inner: CodeModeToolHost(
          inner: LocalToolsHost(registry),
          sandbox: _NoopSandbox(),
        ),
      );

      final ep = AgentEndpoint(
        id: 'ep1',
        label: 'Test',
        baseUrl: 'https://api.example.com',
        kind: AgentBackendKind.anthropic,
        executionMode: AgentExecutionMode.policy,
        toolCallingMode: ToolCallingMode.fileDriven,
        enableTools: true,
        createdAt: DateTime(2026),
      );

      final listTool = await registry.resolveToolByName('sandbox_list_packages', endpoint: ep);
      final installTool = await registry.resolveToolByName('sandbox_install_package', endpoint: ep);
      final removeTool = await registry.resolveToolByName('sandbox_remove_package', endpoint: ep);

      expect(listTool, isNotNull);
      expect(installTool, isNotNull);
      expect(removeTool, isNotNull);

      expect(
        await host.decide(ep, listTool!, const {}),
        EffectiveToolDecision.allow,
      );
      expect(
        await host.decide(ep, installTool!, {
          'ecosystem': 'js',
          'package': 'dayjs',
        }),
        EffectiveToolDecision.confirm,
      );
      expect(
        await host.decide(ep, removeTool!, {
          'ecosystem': 'js',
          'package': 'dayjs',
        }),
        EffectiveToolDecision.confirm,
      );

      final targetSummary = PackageManagerService.describeInstallTarget(
        ecosystem: PackageEcosystem.js,
        packageName: 'dayjs',
      ).toSummaryString();
      expect(targetSummary, contains('esm.sh'));
      expect(targetSummary, contains('https://esm.sh/dayjs?bundle'));

      final installJson = jsonDecode(
        await registry.executeTool(installTool, {
          'ecosystem': 'js',
          'package': 'dayjs',
        }),
      ) as Map<String, dynamic>;
      expect(installJson['ok'], isTrue);

      final listJson = jsonDecode(
        await registry.executeTool(listTool, const {}),
      ) as Map<String, dynamic>;
      expect((listJson['packages'] as List), hasLength(1));

      // Project disabling NativeToolGroup.sandbox removes package tools from catalog
      final proj = await cockpitRepo.createProject(name: 'NoSandbox');
      await projectStore.saveProject(
        ProjectConfig(
          projectId: proj.id,
          slug: 'no-sandbox',
          name: proj.name,
          disabledNativeToolGroups: const {NativeToolGroup.sandbox},
        ),
      );
      await projectStore.setActiveProject(proj.id);
      await registry.refreshActiveProject();

      final restrictedList = await registry.resolveToolByName(
        'sandbox_list_packages',
        endpoint: ep,
      );
      expect(restrictedList, isNull);
    });

    for (final locale in [const Locale('fr'), const Locale('en')]) {
      testWidgets('SandboxRuntimesView displays installed packages & install sheet at 360x780 (${locale.languageCode})', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final pm = PackageManagerService(
          runtimeManager: runtimeMgr,
          httpClient: MockClient(
            (_) async => http.Response('export const a = 1;\n', 200),
          ),
        );
        await tester.runAsync(() => pm.installJs(packageName: 'zod'));

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: LocaleController.supportedLocales,
            localizationsDelegates: LocaleController.localizationsDelegates,
            theme: NoklyrTheme.dark(),
            home: SandboxRuntimesView(
              runtimeManager: runtimeMgr,
              packageManager: pm,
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
        expect(find.textContaining('zod'), findsWidgets);

        final installBtnText = locale.languageCode == 'fr'
            ? '+ Installer un package'
            : '+ Install package';
        expect(find.text(installBtnText), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text(installBtnText),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, -120));
        await tester.pumpAndSettle();
        await tester.tap(find.text(installBtnText));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'Install package modal sheet clears Android bottom navigation inset (SafeArea)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 48);
        tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 48);
        addTearDown(tester.view.reset);

        final pm = PackageManagerService(runtimeManager: runtimeMgr);

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: LocaleController.supportedLocales,
            localizationsDelegates: LocaleController.localizationsDelegates,
            theme: NoklyrTheme.dark(),
            home: SandboxRuntimesView(
              runtimeManager: runtimeMgr,
              packageManager: pm,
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

        await tester.scrollUntilVisible(
          find.text('+ Installer un package'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, -120));
        await tester.pumpAndSettle();
        await tester.tap(find.text('+ Installer un package'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final submitRect = tester.getRect(
          find.byKey(const Key('sandbox-pkg-submit')),
        );
        expect(submitRect.bottom, lessThanOrEqualTo(844 - 48));
      },
    );
  });
}
