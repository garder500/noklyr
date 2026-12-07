import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show Brightness;
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/companion_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/visual_preview_service.dart';
import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/data/vfs/mounts/companion_vfs_mount.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Structured result of an offscreen UI / Mini-Game / VFS HTML scenario test.
class SandboxUiTestResult {
  const SandboxUiTestResult({
    required this.report,
    this.screenshotVfsPath,
    this.imageAttachment,
  });

  final VisualPreviewReport report;
  final String? screenshotVfsPath;
  final AgentAttachment? imageAttachment;

  Map<String, dynamic> toJson() => {
        ...report.toJson(),
        'status': report.ok ? 'ok' : 'error',
        if (screenshotVfsPath != null || report.savedArtifact != null)
          'screenshot_path': screenshotVfsPath ?? report.savedArtifact!.refUri,
        'screenshot_vfs_path': ?screenshotVfsPath,
        'screenshot_attached': imageAttachment != null,
      };
}

/// Unified workspace sandbox facade backing `sandbox_exec` and `sandbox_test_ui`.
class SandboxService {
  SandboxService({
    required this.workspace,
    required this.scriptRunner,
    required this.visualPreview,
    this.runtimeManager,
    this.companionsProvider,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.agentRepository,
  });

  final WorkspaceStore workspace;
  final ScriptRunnerService scriptRunner;
  final VisualPreviewService visualPreview;
  final SandboxRuntimeManager? runtimeManager;
  final Future<List<MountedCompanion>> Function()? companionsProvider;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final AgentRepository? agentRepository;

  /// Resolves strict WebView subfolder confinement (`/minigames/<slug>`,
  /// `/projects/<slug>`, `/extensions/<slug>`, or `/artifacts`) for a VFS preview
  /// file, blocking `/SOUL.md`, `/MEMORY.md`, `/skills/`, `/plans/`, and virtual mounts.
  static ({String allowedSubfolder, String basePath}) resolvePreviewConfinement(
    VfsPath filePath,
  ) {
    if (filePath.mountKind != VfsMountKind.workspace) {
      throw VfsException(
        VfsErrorCode.permissionDenied,
        'WebView preview confinement only permits local /minigames/<slug>/, /projects/<slug>/, /extensions/<slug>/, or /artifacts/ files.',
        path: filePath.normalized,
      );
    }
    final segs = filePath.segments;
    final String allowedSubfolder;
    if (segs.length >= 3 &&
        (segs[0] == 'minigames' ||
            segs[0] == 'projects' ||
            segs[0] == 'extensions')) {
      allowedSubfolder = '/${segs[0]}/${segs[1]}';
    } else if (segs.length >= 2 && segs[0] == 'artifacts') {
      allowedSubfolder = '/artifacts';
    } else {
      throw VfsException(
        VfsErrorCode.permissionDenied,
        'WebView preview access denied for "${filePath.normalized}". Only /minigames/<slug>/, /projects/<slug>/, /extensions/<slug>/, and /artifacts/ may be previewed.',
        path: filePath.normalized,
      );
    }

    final basePath = segs.length <= 1
        ? '/'
        : '/${segs.sublist(0, segs.length - 1).join('/')}';
    return (allowedSubfolder: allowedSubfolder, basePath: basePath);
  }

  /// Mirrors the native Android WebView `serveConfinedSubfolder` access check.
  static bool isPreviewRequestAllowed(
    String rawRequestPath, {
    required String? allowedSubfolder,
  }) {
    if (allowedSubfolder == null || allowedSubfolder.trim().isEmpty) {
      return false;
    }
    final VfsPath sub;
    final VfsPath req;
    try {
      sub = VfsPath.parse(allowedSubfolder);
      final pathOnly = rawRequestPath.split('?').first.split('#').first;
      req = VfsPath.parse(pathOnly);
    } on VfsException {
      return false;
    }

    final subSegs = sub.segments;
    final validRoot = (subSegs.length >= 2 &&
            (subSegs[0] == 'minigames' ||
                subSegs[0] == 'projects' ||
                subSegs[0] == 'extensions')) ||
        (subSegs.isNotEmpty && subSegs[0] == 'artifacts');
    if (!validRoot) return false;

    return req.normalized == sub.normalized ||
        req.normalized.startsWith('${sub.normalized}/');
  }

  /// Executes code or shell commands across `js`, `python`, `sh`, `ssh`, or `companion`.
  Future<Map<String, dynamic>> exec({
    required String runtime,
    required String script,
    String? cwd,
    Map<String, dynamic> args = const {},
    String? node,
    String? companion,
    String? project,
    int timeoutSeconds = 15,
    CodeSandboxCancellationToken? cancellationToken,
    bool readOnlyWorkspace = false,
  }) async {
    final normalized = runtime.trim().toLowerCase();
    if (normalized == 'companion') {
      return _execCompanion(
        script: script,
        args: args,
        companionRef: companion,
        projectRef: project,
        timeoutSeconds: timeoutSeconds,
        cancellationToken: cancellationToken,
      );
    }

    final rt = DynamicToolRuntime.fromName(normalized);
    return scriptRunner.run(
      runtime: rt,
      script: script,
      args: args,
      nodeIdOrLabel: node,
      cwd: cwd,
      timeoutSeconds: timeoutSeconds,
      cancellationToken: cancellationToken,
      readOnlyWorkspace: readOnlyWorkspace,
    );
  }

  /// Renders HTML/Mini-Game/SVG or a VFS workspace page in headless WebView,
  /// runs optional interactive async steps & assertions, captures console logs
  /// and PNG screenshot, and returns a multimodal attachment when appropriate.
  Future<SandboxUiTestResult> testUi({
    String? path,
    String? game,
    String? artifactName,
    String? html,
    List<Map<String, dynamic>> steps = const [],
    String? evalJs,
    PreviewViewportPreset viewport = PreviewViewportPreset.mobilePortrait,
    Brightness brightness = Brightness.dark,
    int waitMs = 700,
    bool returnScreenshot = true,
    bool saveScreenshot = true,
    String? screenshotName,
    String? focus,
    AgentEndpoint? callerEndpoint,
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    await workspace.ensureInitialized();

    MiniGame? resolvedGame;
    AppArtifact? resolvedArtifact;
    List<AppArtifact> localArtifacts = const [];
    final globalArtifacts =
        await artifactsRepository?.listGlobal() ?? const <AppArtifact>[];
    String? rawHtml = html;
    String basePath = '/';
    String? allowedSubfolder;
    String? confinedWorkspaceDir;
    String targetLabel = 'html:inline';

    final trimmedPath = path?.trim() ?? '';
    final trimmedGame = game?.trim() ?? '';
    final trimmedArtifact = artifactName?.trim() ?? '';

    if (trimmedPath.isNotEmpty) {
      final parsed = VfsPath.parse(trimmedPath);
      final confinement = resolvePreviewConfinement(parsed);
      final readRes = await workspace.read(parsed, maxChars: 1024 * 1024);
      if (readRes.isBinary) {
        throw VfsException(
          VfsErrorCode.invalidPath,
          'Cannot preview binary file ${parsed.normalized}.',
          path: parsed.normalized,
        );
      }
      basePath = confinement.basePath;
      allowedSubfolder = confinement.allowedSubfolder;
      confinedWorkspaceDir = workspace.rootDir.path;
      targetLabel = 'vfs:${parsed.normalized}';
      if (parsed.normalized.toLowerCase().endsWith('.svg')) {
        resolvedArtifact = AppArtifact(
          id: 'vfs_svg',
          scope: ArtifactScope.global,
          name: parsed.segments.isEmpty ? 'preview.svg' : parsed.segments.last,
          mimeType: 'image/svg+xml',
          content: readRes.content,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
      } else {
        rawHtml = readRes.content;
      }
    } else if (trimmedGame.isNotEmpty) {
      if (miniGamesRepository == null) {
        throw StateError('MiniGamesRepository unavailable.');
      }
      resolvedGame = await miniGamesRepository!.findByIdOrTitle(trimmedGame);
      if (resolvedGame == null) {
        throw ArgumentError('Mini-game "$trimmedGame" not found.');
      }
      localArtifacts = await miniGamesRepository!.listArtifacts(resolvedGame.id);
      targetLabel = 'minigame:${resolvedGame.title}';
    } else if (trimmedArtifact.isNotEmpty) {
      if (artifactsRepository == null) {
        throw StateError('ArtifactsRepository unavailable.');
      }
      resolvedArtifact = await artifactsRepository!.getArtifact(
        scope: ArtifactScope.global,
        name: trimmedArtifact,
      );
      if (resolvedArtifact == null) {
        throw ArgumentError('Artifact "$trimmedArtifact" not found.');
      }
      targetLabel = 'artifact:${resolvedArtifact.refUri}';
    } else if (rawHtml == null || rawHtml.trim().isEmpty) {
      throw ArgumentError('Provide path, game, artifact_name, or html.');
    }

    final scenarioParts = <String>[
      if (steps.isNotEmpty) VisualPreviewService.compileUiStepsToJs(steps),
      if (evalJs != null && evalJs.trim().isNotEmpty) evalJs.trim(),
    ];
    final combinedEval = scenarioParts.isEmpty ? null : scenarioParts.join('\n');

    final hasDedicatedVision =
        callerEndpoint?.visionEndpointId?.trim().isNotEmpty == true ||
        callerEndpoint?.visionModel?.trim().isNotEmpty == true;
    final skipVisionReview =
        returnScreenshot && !hasDedicatedVision && (focus == null || focus.trim().isEmpty);

    final allEndpoints =
        await agentRepository?.listEndpoints() ?? const <AgentEndpoint>[];

    final report = await visualPreview.inspect(
      targetLabel: targetLabel,
      game: resolvedGame,
      artifact: resolvedArtifact,
      rawHtml: rawHtml,
      localArtifacts: localArtifacts,
      globalArtifacts: globalArtifacts,
      viewport: viewport,
      brightness: brightness,
      waitMs: waitMs,
      evalJs: combinedEval,
      workspaceDir: confinedWorkspaceDir,
      jsPackagesDir: runtimeManager?.jsPackagesDirectory.path,
      allowedSubfolder: allowedSubfolder,
      basePath: basePath,
      focus: focus,
      skipVisionReview: skipVisionReview,
      saveScreenshotArtifact: false,
      callerEndpoint: callerEndpoint,
      allEndpoints: allEndpoints,
      cancellationToken: cancellationToken,
    );

    String? screenshotVfsPath;
    if (saveScreenshot && report.capture.pngBase64.isNotEmpty) {
      final pngBytes = base64Decode(
        report.capture.pngBase64.replaceAll(RegExp(r'\s+'), ''),
      );
      final rawName = screenshotName?.trim() ?? '';
      final slug = (rawName.isNotEmpty ? rawName : targetLabel)
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9._\-]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final baseFile = slug.isEmpty ? 'ui_test' : slug;
      final fileName = baseFile.endsWith('.png') ? baseFile : '$baseFile.png';
      screenshotVfsPath = '/artifacts/previews/$fileName';
      await workspace.writeBytes(VfsPath.parse(screenshotVfsPath), pngBytes);
    }

    final AgentAttachment? attachment =
        (returnScreenshot && report.capture.pngBase64.isNotEmpty)
        ? AgentAttachment(
            name: 'ui_test.png',
            mimeType: 'image/png',
            base64Data: report.capture.pngBase64,
            isImage: true,
          )
        : null;

    return SandboxUiTestResult(
      report: report,
      screenshotVfsPath: screenshotVfsPath,
      imageAttachment: attachment,
    );
  }

  Future<Map<String, dynamic>> _execCompanion({
    required String script,
    required Map<String, dynamic> args,
    String? companionRef,
    String? projectRef,
    required int timeoutSeconds,
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    final watch = Stopwatch()..start();
    if (cancellationToken?.isCancelled == true) {
      return {
        'runtime': 'companion',
        'ok': false,
        'status': 'cancelled',
        'cancelled': true,
        'error': 'Cancelled by the user.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }

    final provider = companionsProvider;
    if (provider == null) {
      return {
        'runtime': 'companion',
        'ok': false,
        'status': 'error',
        'error_code': VfsErrorCode.mountDisconnected.name,
        'error': 'Aucun compagnon bureau appairé.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }
    final companions = await provider();
    if (companions.isEmpty) {
      return {
        'runtime': 'companion',
        'ok': false,
        'status': 'error',
        'error_code': VfsErrorCode.mountDisconnected.name,
        'error': 'Aucun compagnon bureau connecté.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }

    final pc = (companionRef == null || companionRef.trim().isEmpty)
        ? companions.first
        : companions.firstWhere(
            (c) =>
                c.id == companionRef ||
                c.label.toLowerCase() == companionRef.trim().toLowerCase(),
            orElse: () => throw VfsException(
              VfsErrorCode.notFound,
              'Companion not found: $companionRef',
              path: '/companion/$companionRef',
            ),
          );

    final projects = await pc.service.listProjects();
    if (projects.isEmpty) {
      return {
        'runtime': 'companion',
        'ok': false,
        'status': 'error',
        'error_code': VfsErrorCode.unavailable.name,
        'error': 'Aucun projet exposé par ${pc.label}.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }

    final proj = (projectRef == null || projectRef.trim().isEmpty)
        ? projects.first
        : projects.firstWhere(
            (p) =>
                p.id == projectRef ||
                p.name.toLowerCase() == projectRef.trim().toLowerCase(),
            orElse: () => throw VfsException(
              VfsErrorCode.notFound,
              'Companion project not found: $projectRef',
              path: '/companion/${pc.label}/$projectRef',
            ),
          );

    if (!proj.exec) {
      return {
        'runtime': 'companion',
        'ok': false,
        'status': 'error',
        'error_code': VfsErrorCode.policyBlocked.name,
        'error': 'Le projet "${proj.name}" sur ${pc.label} n\'autorise pas exec.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }

    final rawArgv = args['argv'];
    final List<String> argv = rawArgv is List
        ? [for (final item in rawArgv) item.toString()]
        : ['/bin/sh', '-c', script];

    final cancelCompleter = Completer<CompanionExecResult?>();
    void onCancel() {
      if (!cancelCompleter.isCompleted) {
        cancelCompleter.complete(null);
      }
    }

    cancellationToken?.addListener(onCancel);
    try {
      final res = await Future.any<CompanionExecResult?>([
        pc.service.exec(
          proj.id,
          argv,
          timeoutMs: (timeoutSeconds * 1000).clamp(1000, 120000),
        ),
        cancelCompleter.future,
      ]);
      if (res == null) {
        watch.stop();
        return {
          'runtime': 'companion',
          'companion': pc.label,
          'project': proj.name,
          'ok': false,
          'status': 'cancelled',
          'cancelled': true,
          'error': 'Cancelled by the user.',
          'duration_ms': watch.elapsedMilliseconds,
        };
      }
      watch.stop();
      final outTrunc = ContextTruncation.truncateText(
        res.stdout,
        maxChars: ScriptRunnerService.maxOutputChars,
      );
      final errTrunc = ContextTruncation.truncateText(
        res.stderr,
        maxChars: ScriptRunnerService.maxOutputChars,
      );
      final truncated =
          res.truncated || outTrunc.truncated || errTrunc.truncated;
      final timedOut = res.timedOut;
      final ok = res.ok;
      final status = timedOut ? 'timeout' : (ok ? 'ok' : 'error');
      return {
        'runtime': 'companion',
        'companion': pc.label,
        'project': proj.name,
        'exitCode': res.code,
        'ok': ok,
        'status': status,
        'duration_ms': watch.elapsedMilliseconds,
        'stdout': outTrunc.text,
        'stderr': errTrunc.text,
        'truncated': truncated,
        if (outTrunc.truncated) 'omitted_stdout_bytes': outTrunc.omittedBytes,
        if (outTrunc.truncated) 'omitted_stdout_lines': outTrunc.omittedLines,
        if (errTrunc.truncated) 'omitted_stderr_bytes': errTrunc.omittedBytes,
        if (errTrunc.truncated) 'omitted_stderr_lines': errTrunc.omittedLines,
        'timedOut': timedOut,
      };
    } finally {
      cancellationToken?.removeListener(onCancel);
    }
  }
}
