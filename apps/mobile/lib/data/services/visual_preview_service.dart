import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Viewport presets for headless WebView visual preview captures.
enum PreviewViewportPreset {
  mobilePortrait(cssWidth: 390, cssHeight: 844, wireName: 'mobile_portrait'),
  mobileLandscape(cssWidth: 844, cssHeight: 390, wireName: 'mobile_landscape'),
  square(cssWidth: 512, cssHeight: 512, wireName: 'square');

  const PreviewViewportPreset({
    required this.cssWidth,
    required this.cssHeight,
    required this.wireName,
  });

  final int cssWidth;
  final int cssHeight;
  final String wireName;

  static PreviewViewportPreset fromName(String? raw) {
    final key = (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');
    return switch (key) {
      'mobile_landscape' || 'landscape' => PreviewViewportPreset.mobileLandscape,
      'square' || 'icon' || 'svg' => PreviewViewportPreset.square,
      _ => PreviewViewportPreset.mobilePortrait,
    };
  }
}

/// Raw bitmap & DOM telemetry returned by the Android WebView bridge (`captureRender`).
class WebViewCaptureResult {
  const WebViewCaptureResult({
    required this.pngBase64,
    required this.width,
    required this.height,
    required this.cssWidth,
    required this.cssHeight,
    required this.nonBlankPercent,
    this.consoleLogs = const [],
    this.consoleErrors = const [],
    this.consoleWarnings = const [],
    this.omittedConsoleLogs = 0,
    this.omittedConsoleErrors = 0,
    this.omittedConsoleWarnings = 0,
    this.assertions = const [],
    this.domMetrics = const {},
    this.evalResult,
  });

  final String pngBase64;
  final int width;
  final int height;
  final int cssWidth;
  final int cssHeight;
  final int nonBlankPercent;
  final List<String> consoleLogs;
  final List<String> consoleErrors;
  final List<String> consoleWarnings;
  final int omittedConsoleLogs;
  final int omittedConsoleErrors;
  final int omittedConsoleWarnings;
  final List<Map<String, dynamic>> assertions;
  final Map<String, dynamic> domMetrics;
  final String? evalResult;

  factory WebViewCaptureResult.fromChannelMap(Map<Object?, Object?> raw) {
    final domRaw = raw['domMetricsJson']?.toString() ?? '{}';
    var domMap = const <String, dynamic>{};
    try {
      final decoded = jsonDecode(domRaw);
      if (decoded is Map) {
        domMap = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}

    List<String> stringList(Object? value) => value is List
        ? [for (final item in value) if (item != null) item.toString()]
        : const [];

    List<Map<String, dynamic>> mapList(Object? value) => value is List
        ? [
            for (final item in value)
              if (item is Map) Map<String, dynamic>.from(item),
          ]
        : const [];

    return WebViewCaptureResult(
      pngBase64: raw['pngBase64']?.toString() ?? '',
      width: (raw['width'] as num?)?.toInt() ?? 0,
      height: (raw['height'] as num?)?.toInt() ?? 0,
      cssWidth: (raw['cssWidth'] as num?)?.toInt() ?? 390,
      cssHeight: (raw['cssHeight'] as num?)?.toInt() ?? 844,
      nonBlankPercent: (raw['nonBlankPercent'] as num?)?.toInt() ?? 0,
      consoleLogs: stringList(raw['consoleLogs']),
      consoleErrors: stringList(raw['consoleErrors']),
      consoleWarnings: stringList(raw['consoleWarnings']),
      omittedConsoleLogs: (raw['omittedConsoleLogs'] as num?)?.toInt() ?? 0,
      omittedConsoleErrors: (raw['omittedConsoleErrors'] as num?)?.toInt() ?? 0,
      omittedConsoleWarnings:
          (raw['omittedConsoleWarnings'] as num?)?.toInt() ?? 0,
      assertions: mapList(raw['assertions']),
      domMetrics: domMap,
      evalResult: raw['evalResult']?.toString(),
    );
  }
}

/// Resolved endpoint/model pair used for an ephemeral Vision QA pass.
class ResolvedVisionReviewer {
  const ResolvedVisionReviewer({
    required this.endpoint,
    required this.model,
    required this.isDedicated,
  });

  final AgentEndpoint endpoint;
  final String model;
  final bool isDedicated;

  Map<String, dynamic> toJson() => {
        'assistant_id': endpoint.id,
        'assistant_label': endpoint.label,
        'kind': endpoint.kind.name,
        'model': model,
        'is_dedicated': isDedicated,
      };
}

/// Structured output returned to the coding agent by `noklyr_preview_render`.
class VisualPreviewReport {
  const VisualPreviewReport({
    required this.ok,
    required this.target,
    required this.theme,
    required this.viewport,
    required this.capture,
    required this.visionStatus,
    this.visionReviewer,
    this.visualReview,
    this.visionError,
    this.bundleHash,
    this.missingArtifactRefs = const [],
    this.savedArtifact,
    required this.durationMs,
  });

  final bool ok;
  final String target;
  final String theme;
  final PreviewViewportPreset viewport;
  final WebViewCaptureResult capture;

  /// `ok`, `not_configured`, or `error`.
  final String visionStatus;
  final ResolvedVisionReviewer? visionReviewer;
  final String? visualReview;
  final String? visionError;
  final String? bundleHash;
  final List<String> missingArtifactRefs;
  final AppArtifact? savedArtifact;
  final int durationMs;

  static const int maxConsoleLineChars = 500;
  static const int maxConsoleBudgetChars = 12000;

  Map<String, dynamic> toJson() {
    var budget = maxConsoleBudgetChars;
    var extraOmittedErrors = 0;
    var extraOmittedWarnings = 0;
    var extraOmittedLogs = 0;
    var omittedBytes = 0;
    var lineClipped = false;

    List<String> capBucket(List<String> items, void Function(int bytes) onDrop) {
      final out = <String>[];
      for (final raw in items) {
        final clipped = ContextTruncation.truncateSingleLine(
          raw,
          maxChars: maxConsoleLineChars,
        );
        if (clipped != raw) {
          lineClipped = true;
          omittedBytes +=
              utf8.encode(raw).length - utf8.encode(raw.substring(0, maxConsoleLineChars)).length;
        }
        if (budget - clipped.length < 0 && out.isNotEmpty) {
          final b = utf8.encode(raw).length;
          omittedBytes += b;
          onDrop(b);
          continue;
        }
        budget -= clipped.length;
        out.add(clipped);
      }
      return out;
    }

    final boundedErrors = capBucket(
      capture.consoleErrors,
      (_) => extraOmittedErrors++,
    );
    final boundedWarnings = capBucket(
      capture.consoleWarnings,
      (_) => extraOmittedWarnings++,
    );
    final boundedLogs = capBucket(
      capture.consoleLogs,
      (_) => extraOmittedLogs++,
    );

    final totalOmittedErrors = capture.omittedConsoleErrors + extraOmittedErrors;
    final totalOmittedWarnings =
        capture.omittedConsoleWarnings + extraOmittedWarnings;
    final totalOmittedLogs = capture.omittedConsoleLogs + extraOmittedLogs;
    final anyOmitted = totalOmittedErrors > 0 ||
        totalOmittedWarnings > 0 ||
        totalOmittedLogs > 0 ||
        lineClipped;

    return {
      'ok': ok,
      'status': ok ? 'ok' : 'error',
      'target': target,
      'theme': theme,
      'viewport': {
        'preset': viewport.wireName,
        'css_width': capture.cssWidth,
        'css_height': capture.cssHeight,
        'image_width': capture.width,
        'image_height': capture.height,
      },
      'render_telemetry': {
        'non_blank_percent': capture.nonBlankPercent,
        'horizontal_overflow_px':
            capture.domMetrics['horizontalOverflowPx'] ?? 0,
        'scroll_width': capture.domMetrics['scrollWidth'],
        'client_width': capture.domMetrics['clientWidth'],
        'scroll_height': capture.domMetrics['scrollHeight'],
        'client_height': capture.domMetrics['clientHeight'],
        'canvas_count': capture.domMetrics['canvasCount'] ?? 0,
        'svg_count': capture.domMetrics['svgCount'] ?? 0,
        'img_count': capture.domMetrics['imgCount'] ?? 0,
        'broken_images': capture.domMetrics['brokenImages'] ?? 0,
        'console_logs': boundedLogs,
        'console_errors': boundedErrors,
        'console_warnings': boundedWarnings,
        if (anyOmitted) 'console_truncated': true,
        if (totalOmittedLogs > 0) 'omitted_console_logs': totalOmittedLogs,
        if (totalOmittedErrors > 0)
          'omitted_console_errors': totalOmittedErrors,
        if (totalOmittedWarnings > 0)
          'omitted_console_warnings': totalOmittedWarnings,
        if (anyOmitted)
          'console_truncation_notice':
              '... [console truncated: ${totalOmittedLogs + totalOmittedWarnings + totalOmittedErrors} lines, $omittedBytes bytes omitted]',
        if (capture.assertions.isNotEmpty) 'assertions': capture.assertions,
        if (capture.domMetrics['bootErrors'] is List &&
            (capture.domMetrics['bootErrors'] as List).isNotEmpty)
          'boot_errors': capture.domMetrics['bootErrors'],
        if (capture.domMetrics['visibleTextExcerpt'] != null)
          'visible_text_excerpt': capture.domMetrics['visibleTextExcerpt'],
        'eval_result': ?capture.evalResult,
      },
      'vision_status': visionStatus,
      if (visionReviewer != null) 'vision_reviewer': visionReviewer!.toJson(),
      'visual_review': ?visualReview,
      'vision_error': ?visionError,
      'bundle_hash': ?bundleHash,
      if (missingArtifactRefs.isNotEmpty)
        'missing_artifact_refs': missingArtifactRefs,
      if (savedArtifact != null) ...{
        'saved_screenshot_artifact': savedArtifact!.toMetaMap(),
        'screenshot_path': savedArtifact!.refUri,
      },
      'duration_ms': durationMs,
    };
  }
}

typedef PreviewCaptureInvoker = Future<WebViewCaptureResult> Function({
  required String html,
  required int cssWidth,
  required int cssHeight,
  required int waitMs,
  String? evalJs,
  String? workspaceDir,
  String? allowedSubfolder,
  String? basePath,
  required int backgroundColor,
});

typedef VisionCompleteInvoker = Future<String> Function({
  required AgentEndpoint endpoint,
  required String system,
  required String user,
  required List<AgentAttachment> attachments,
});

/// Renders HTML/Mini-Games/SVG offscreen in Android's WebView, extracts layout &
/// console telemetry, and summarizes the screenshot via an ephemeral isolated
/// Vision sub-conversation so even text-only coding agents see what they built.
class VisualPreviewService {
  VisualPreviewService({
    MethodChannel? webViewChannel,
    AgentClientService? agentClient,
    this.captureOverride,
    this.visionCompleteOverride,
    Uuid? uuid,
  }) : _webViewChannel =
           webViewChannel ?? const MethodChannel('com.noklyr.app/webview'),
       _agentClient = agentClient ?? AgentClientService(),
       _uuid = uuid ?? const Uuid();

  final MethodChannel _webViewChannel;
  final AgentClientService _agentClient;
  final PreviewCaptureInvoker? captureOverride;
  final VisionCompleteInvoker? visionCompleteOverride;
  final Uuid _uuid;

  static const String kVisionReviewerSystemPrompt =
      'You are an objective UI & visual QA reviewer inspecting a real WebView screenshot rendered on a phone.\n'
      'Describe strictly what you actually observe in the attached screenshot. Do NOT invent elements you cannot see.\n'
      'Report concisely in this structure:\n'
      '1. **Visual summary**: layout, visual hierarchy, colors/contrast, rendered elements (canvas/SVG/buttons/text).\n'
      '2. **Issues detected**: clipped text, overlapping controls, unreadable low-contrast text, blank/black screen, horizontal overflow, broken sprites/icons, or misaligned blocks (or "None" if crisp).\n'
      '3. **Concrete fixes**: 2-4 specific CSS/HTML/SVG/JS changes if any issue exists.';

  /// Selects which endpoint & model analyze the rendered screenshot.
  /// Returns `null` when neither a dedicated Vision endpoint nor a remote
  /// multimodal fallback is available.
  static ResolvedVisionReviewer? resolveVisionReviewer({
    required AgentEndpoint? callerEndpoint,
    required List<AgentEndpoint> allEndpoints,
  }) {
    if (callerEndpoint == null) return null;

    final dedicatedId = callerEndpoint.visionEndpointId?.trim() ?? '';
    final overrideModel = callerEndpoint.visionModel?.trim() ?? '';

    if (dedicatedId.isNotEmpty) {
      final target = allEndpoints
          .where(
            (e) =>
                e.id == dedicatedId &&
                e.kind != AgentBackendKind.remoteGateway &&
                e.kind != AgentBackendKind.localOnDevice,
          )
          .firstOrNull;
      if (target != null) {
        final effectiveModel = overrideModel.isNotEmpty
            ? overrideModel
            : (target.model?.trim() ?? '');
        final effectiveEp = overrideModel.isNotEmpty
            ? target.copyWith(model: overrideModel)
            : target;
        return ResolvedVisionReviewer(
          endpoint: effectiveEp,
          model: effectiveModel.isEmpty ? 'default' : effectiveModel,
          isDedicated: true,
        );
      }
    }

    if (callerEndpoint.kind == AgentBackendKind.remoteGateway ||
        callerEndpoint.kind == AgentBackendKind.localOnDevice) {
      return null;
    }

    if (overrideModel.isNotEmpty) {
      return ResolvedVisionReviewer(
        endpoint: callerEndpoint.copyWith(model: overrideModel),
        model: overrideModel,
        isDedicated: true,
      );
    }

    final currentModel = callerEndpoint.model?.trim() ?? '';
    return ResolvedVisionReviewer(
      endpoint: callerEndpoint,
      model: currentModel.isEmpty ? 'default' : currentModel,
      isDedicated: false,
    );
  }

  /// Prepares self-contained HTML for WebView rendering with theme tokens,
  /// artifact bundling, and synchronous boot error capture.
  static ({
    String html,
    String? bundleHash,
    List<String> missingRefs,
    int backgroundColor,
  }) prepareHtmlForCapture({
    MiniGame? game,
    AppArtifact? artifact,
    String? rawHtml,
    List<AppArtifact> localArtifacts = const [],
    List<AppArtifact> globalArtifacts = const [],
    Brightness brightness = Brightness.dark,
  }) {
    final isDark = brightness == Brightness.dark;
    final bgColor = isDark ? 0xFF0A0A0A : 0xFFFAFAFA;
    final bgHex = isDark ? '#0a0a0a' : '#fafafa';
    final surfaceHex = isDark ? '#141414' : '#ffffff';
    final textHex = isDark ? '#fafafa' : '#111111';
    final accentHex = isDark ? '#ffffff' : '#111111';

    final themeVars = '''
<style data-noklyr-preview-theme>
:root {
  color-scheme: ${isDark ? 'dark' : 'light'};
  --noklyr-bg: $bgHex;
  --noklyr-surface: $surfaceHex;
  --noklyr-text: $textHex;
  --noklyr-accent: $accentHex;
}
</style>''';

    String doc;
    String? bundleHash;
    var missing = const <String>[];

    if (game != null) {
      final dummyBridge = MiniGameAiBridge(
        endpointsProvider: () => const [],
        selectedEndpointProvider: () => null,
      );
      try {
        final bundle = MiniGameArtifactBundler.bundle(
          game.htmlCode,
          localArtifacts,
          globalArtifacts: globalArtifacts,
        );
        bundleHash = bundle.bundleHash;
        missing = bundle.missingReferences;
        doc = MiniGameBridgeInjector.inject(
          game,
          brightness: brightness,
          aiBridge: dummyBridge,
          artifacts: localArtifacts,
          globalArtifacts: globalArtifacts,
          neutralizeSafeAreaInsets: true,
        );
      } finally {
        dummyBridge.dispose();
      }
    } else if (artifact != null && artifact.isSvg) {
      doc = '''
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
$themeVars
<style>
  html, body {
    margin: 0; padding: 16px; width: 100%; height: 100%; box-sizing: border-box;
    background: $bgHex; color: $textHex;
    display: flex; align-items: center; justify-content: center;
  }
  svg { max-width: 100%; max-height: 100%; width: auto; height: auto; }
</style>
</head>
<body>${artifact.content}</body>
</html>''';
    } else {
      final sourceHtml = artifact?.content ?? rawHtml ?? '';
      final localList = (artifact != null && !artifact.isGlobal)
          ? [artifact]
          : localArtifacts;
      final bundle = MiniGameArtifactBundler.bundle(
        sourceHtml,
        localList,
        globalArtifacts: globalArtifacts,
      );
      bundleHash = bundle.bundleHash;
      missing = bundle.missingReferences;
      doc = _injectIntoHead(bundle.html, themeVars);
    }

    const errorShim = '''
<script data-noklyr-preview-errors>
(function() {
  window.__noklyrPreviewErrors = [];
  window.addEventListener('error', function(e) {
    try { window.__noklyrPreviewErrors.push(String((e && (e.message || e.error)) || 'error')); } catch(_) {}
  });
  window.addEventListener('unhandledrejection', function(e) {
    try { window.__noklyrPreviewErrors.push('UnhandledRejection: ' + String((e && e.reason) || 'unknown')); } catch(_) {}
  });
})();
</script>''';

    return (
      html: _injectIntoHead(doc, errorShim),
      bundleHash: bundleHash,
      missingRefs: missing,
      backgroundColor: bgColor,
    );
  }

  static String _injectIntoHead(String html, String snippet) {
    final head = RegExp(r'<head\b[^>]*>', caseSensitive: false).firstMatch(html);
    if (head != null) {
      return '${html.substring(0, head.end)}\n$snippet\n${html.substring(head.end)}';
    }
    return '<!doctype html><html><head>'
        '<meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '$snippet</head><body>$html</body></html>';
  }

  /// Compiles declarative UI test steps (`click`, `type`, `wait`, `wait_for`,
  /// `assert_exists`, `assert_text`, `eval`) into async JS for `window.__test`.
  static String compileUiStepsToJs(List<Map<String, dynamic>> steps) {
    final buf = StringBuffer();
    for (final step in steps) {
      final action = step['action']?.toString().trim().toLowerCase() ?? '';
      final sel = jsonEncode(step['selector']?.toString() ?? '');
      switch (action) {
        case 'wait':
          final ms = (step['ms'] as num?)?.toInt() ?? 300;
          buf.writeln('await window.__test.wait(${ms.clamp(0, 10000)});');
        case 'wait_for':
          final ms = (step['ms'] as num?)?.toInt() ?? 4000;
          buf.writeln('await window.__test.waitFor($sel, ${ms.clamp(50, 10000)});');
        case 'click':
          buf.writeln('window.__test.click($sel);');
        case 'type':
          final val = jsonEncode(step['value']?.toString() ?? '');
          buf.writeln('window.__test.type($sel, $val);');
        case 'assert_exists':
          final msg = jsonEncode(
            step['message']?.toString() ?? 'Element exists: ${step['selector']}',
          );
          buf.writeln('window.__test.assert(document.querySelector($sel) !== null, $msg);');
        case 'assert_text':
          final expected = jsonEncode(step['contains']?.toString() ?? step['value']?.toString() ?? '');
          final msg = jsonEncode(
            step['message']?.toString() ?? 'Text mismatch on ${step['selector']}',
          );
          buf.writeln('window.__test.assert((window.__test.text($sel) || "").includes($expected), $msg);');
        case 'eval':
          final code = step['code']?.toString() ?? '';
          if (code.trim().isNotEmpty) buf.writeln(code);
      }
    }
    return buf.toString();
  }

  /// Captures a WebView screenshot + DOM metrics and runs an ephemeral Vision
  /// sub-conversation using [callerEndpoint]'s configured Vision reviewer.
  Future<VisualPreviewReport> inspect({
    required String targetLabel,
    MiniGame? game,
    AppArtifact? artifact,
    String? rawHtml,
    List<AppArtifact> localArtifacts = const [],
    List<AppArtifact> globalArtifacts = const [],
    PreviewViewportPreset viewport = PreviewViewportPreset.mobilePortrait,
    Brightness brightness = Brightness.dark,
    int waitMs = 700,
    String? evalJs,
    String? workspaceDir,
    String? jsPackagesDir,
    String? allowedSubfolder,
    String? basePath,
    String? focus,
    bool skipVisionReview = false,
    bool saveScreenshotArtifact = false,
    Future<AppArtifact> Function(String pngBase64)? onSaveScreenshot,
    AgentEndpoint? callerEndpoint,
    List<AgentEndpoint> allEndpoints = const [],
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    final watch = Stopwatch()..start();
    final clampedWait = waitMs.clamp(100, 5000);
    final prepared = prepareHtmlForCapture(
      game: game,
      artifact: artifact,
      rawHtml: rawHtml,
      localArtifacts: localArtifacts,
      globalArtifacts: globalArtifacts,
      brightness: brightness,
    );

    final capture = await _capture(
      html: prepared.html,
      cssWidth: viewport.cssWidth,
      cssHeight: viewport.cssHeight,
      waitMs: clampedWait,
      evalJs: evalJs,
      workspaceDir: workspaceDir,
      jsPackagesDir: jsPackagesDir,
      allowedSubfolder: allowedSubfolder,
      basePath: basePath,
      backgroundColor: prepared.backgroundColor,
      cancellationToken: cancellationToken,
    );

    AppArtifact? savedArtifact;
    if (saveScreenshotArtifact &&
        onSaveScreenshot != null &&
        capture.pngBase64.isNotEmpty) {
      savedArtifact = await onSaveScreenshot(capture.pngBase64);
    }

    final reviewer = skipVisionReview
        ? null
        : resolveVisionReviewer(
            callerEndpoint: callerEndpoint,
            allEndpoints: allEndpoints,
          );

    String visionStatus;
    String? visualReview;
    String? visionError;

    if (skipVisionReview) {
      visionStatus = 'skipped_direct_image';
    } else if (reviewer == null) {
      visionStatus = 'not_configured';
      visionError =
          'No Vision assistant configured (on-device/gateway models cannot inspect images directly). Set a dedicated Vision Assistant/Model in Assistant Settings.';
    } else if (capture.pngBase64.isEmpty) {
      visionStatus = 'error';
      visionError = 'WebView returned an empty screenshot.';
    } else {
      final prompt = _buildVisionUserPrompt(
        targetLabel: targetLabel,
        theme: brightness == Brightness.dark ? 'dark' : 'light',
        viewport: viewport,
        capture: capture,
        missingRefs: prepared.missingRefs,
        focus: focus,
      );
      try {
        final attachment = AgentAttachment(
          name: 'render.png',
          mimeType: 'image/png',
          base64Data: capture.pngBase64,
          isImage: true,
        );
        final reply = visionCompleteOverride != null
            ? await visionCompleteOverride!(
                endpoint: reviewer.endpoint,
                system: kVisionReviewerSystemPrompt,
                user: prompt,
                attachments: [attachment],
              )
            : await _agentClient.completeOnce(
                endpoint: reviewer.endpoint,
                system: kVisionReviewerSystemPrompt,
                user: prompt,
                attachments: [attachment],
              );
        final trimmed = reply.trim();
        if (trimmed.isEmpty) {
          visionStatus = 'error';
          visionError = 'Vision model "${reviewer.model}" returned an empty response.';
        } else {
          visionStatus = 'ok';
          visualReview = trimmed;
        }
      } catch (e) {
        visionStatus = 'error';
        visionError =
            'Vision call on "${reviewer.endpoint.label}" (${reviewer.model}) failed: $e. '
            'If this model is text-only, configure a multimodal Vision Assistant/Model in Assistant Settings.';
      }
    }

    watch.stop();
    return VisualPreviewReport(
      ok: capture.pngBase64.isNotEmpty,
      target: targetLabel,
      theme: brightness == Brightness.dark ? 'dark' : 'light',
      viewport: viewport,
      capture: capture,
      visionStatus: visionStatus,
      visionReviewer: reviewer,
      visualReview: visualReview,
      visionError: visionError,
      bundleHash: prepared.bundleHash,
      missingArtifactRefs: prepared.missingRefs,
      savedArtifact: savedArtifact,
      durationMs: watch.elapsedMilliseconds,
    );
  }

  Future<WebViewCaptureResult> _capture({
    required String html,
    required int cssWidth,
    required int cssHeight,
    required int waitMs,
    String? evalJs,
    String? workspaceDir,
    String? jsPackagesDir,
    String? allowedSubfolder,
    String? basePath,
    required int backgroundColor,
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    if (cancellationToken?.isCancelled == true) {
      throw StateError('WebView capture cancelled by the user.');
    }
    if (captureOverride != null) {
      return captureOverride!(
        html: html,
        cssWidth: cssWidth,
        cssHeight: cssHeight,
        waitMs: waitMs,
        evalJs: evalJs,
        workspaceDir: workspaceDir,
        allowedSubfolder: allowedSubfolder,
        basePath: basePath,
        backgroundColor: backgroundColor,
      );
    }
    final sessionId = _uuid.v4();
    void onCancel() {
      _webViewChannel
          .invokeMethod<bool>('cancelSandboxSession', {'sessionId': sessionId})
          .catchError((_) => false);
    }

    cancellationToken?.addListener(onCancel);
    try {
      final raw = await _webViewChannel
          .invokeMethod<Map<Object?, Object?>>(
            'captureRender',
            <String, dynamic>{
              'sessionId': sessionId,
              'html': html,
              'cssWidth': cssWidth,
              'cssHeight': cssHeight,
              'waitMs': waitMs,
              if (evalJs != null && evalJs.trim().isNotEmpty) 'evalJs': evalJs,
              if (workspaceDir != null && workspaceDir.trim().isNotEmpty)
                'workspaceDir': workspaceDir,
              if (jsPackagesDir != null && jsPackagesDir.trim().isNotEmpty)
                'jsPackagesDir': jsPackagesDir,
              if (allowedSubfolder != null &&
                  allowedSubfolder.trim().isNotEmpty)
                'allowedSubfolder': allowedSubfolder,
              if (basePath != null && basePath.trim().isNotEmpty)
                'basePath': basePath,
              'backgroundColor': backgroundColor,
            },
          )
          .timeout(const Duration(seconds: 20));
      if (raw == null) {
        throw StateError('WebView captureRender returned null');
      }
      return WebViewCaptureResult.fromChannelMap(raw);
    } on TimeoutException {
      onCancel();
      rethrow;
    } finally {
      cancellationToken?.removeListener(onCancel);
    }
  }

  static String _buildVisionUserPrompt({
    required String targetLabel,
    required String theme,
    required PreviewViewportPreset viewport,
    required WebViewCaptureResult capture,
    required List<String> missingRefs,
    String? focus,
  }) {
    final buf = StringBuffer()
      ..writeln('Target: $targetLabel')
      ..writeln(
        'Theme: $theme | Viewport: ${viewport.wireName} (${capture.cssWidth}x${capture.cssHeight}px)',
      )
      ..writeln(
        'Non-blank coverage: ${capture.nonBlankPercent}% | '
        'Horizontal overflow: ${capture.domMetrics['horizontalOverflowPx'] ?? 0}px | '
        'Console errors: ${capture.consoleErrors.length}',
      );
    if (capture.consoleErrors.isNotEmpty) {
      buf.writeln('Console error sample: ${capture.consoleErrors.take(3).join(' | ')}');
    }
    if (missingRefs.isNotEmpty) {
      buf.writeln('Missing artifact refs: ${missingRefs.join(', ')}');
    }
    if (focus != null && focus.trim().isNotEmpty) {
      buf.writeln('Specific focus requested by the developer: ${focus.trim()}');
    }
    buf.writeln('Inspect the attached screenshot carefully and report what you see.');
    return buf.toString();
  }
}
