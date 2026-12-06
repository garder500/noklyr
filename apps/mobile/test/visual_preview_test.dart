import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/app_docs.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/visual_preview_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

// 1x1 PNG transparent base64.
const _tinyPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

void main() {
  group('VisualPreviewService.resolveVisionReviewer', () {
    final now = DateTime(2026);
    final deepSeek = AgentEndpoint(
      id: 'ep-coder',
      label: 'DeepSeek Coder',
      baseUrl: 'https://api.deepseek.com/v1',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-chat',
      visionEndpointId: 'ep-vision',
      visionModel: 'gpt-4o-mini',
      createdAt: now,
    );
    final visionEp = AgentEndpoint(
      id: 'ep-vision',
      label: 'OpenAI Vision',
      baseUrl: 'https://api.openai.com/v1',
      kind: AgentBackendKind.openAiCompatible,
      model: 'gpt-4o',
      createdAt: now,
    );
    final localEp = AgentEndpoint(
      id: 'ep-local',
      label: 'OnDevice',
      baseUrl: '/data/local/gemma.litertlm',
      kind: AgentBackendKind.localOnDevice,
      createdAt: now,
    );

    test('prefers dedicated visionEndpointId + optional visionModel override', () {
      final reviewer = VisualPreviewService.resolveVisionReviewer(
        callerEndpoint: deepSeek,
        allEndpoints: [deepSeek, visionEp],
      );
      expect(reviewer, isNotNull);
      expect(reviewer!.isDedicated, isTrue);
      expect(reviewer.endpoint.id, 'ep-vision');
      expect(reviewer.model, 'gpt-4o-mini');
      expect(reviewer.endpoint.model, 'gpt-4o-mini');
    });

    test('falls back to dedicated assistant default model when visionModel is omitted', () {
      final reviewer = VisualPreviewService.resolveVisionReviewer(
        callerEndpoint: deepSeek.copyWith(clearVisionModel: true),
        allEndpoints: [deepSeek, visionEp],
      );
      expect(reviewer, isNotNull);
      expect(reviewer!.isDedicated, isTrue);
      expect(reviewer.endpoint.id, 'ep-vision');
      expect(reviewer.model, 'gpt-4o');
    });

    test('uses same assistant + visionModel override when visionEndpointId is null', () {
      final reviewer = VisualPreviewService.resolveVisionReviewer(
        callerEndpoint: deepSeek.copyWith(clearVisionEndpointId: true),
        allEndpoints: [deepSeek, visionEp],
      );
      expect(reviewer, isNotNull);
      expect(reviewer!.isDedicated, isTrue);
      expect(reviewer.endpoint.id, 'ep-coder');
      expect(reviewer.model, 'gpt-4o-mini');
    });

    test('falls back to same remote endpoint cleanly when unconfigured', () {
      final bare = deepSeek.copyWith(
        clearVisionEndpointId: true,
        clearVisionModel: true,
      );
      final reviewer = VisualPreviewService.resolveVisionReviewer(
        callerEndpoint: bare,
        allEndpoints: [bare],
      );
      expect(reviewer, isNotNull);
      expect(reviewer!.isDedicated, isFalse);
      expect(reviewer.endpoint.id, 'ep-coder');
      expect(reviewer.model, 'deepseek-chat');
    });

    test('returns null for localOnDevice without dedicated vision assistant', () {
      final reviewer = VisualPreviewService.resolveVisionReviewer(
        callerEndpoint: localEp,
        allEndpoints: [localEp, visionEp],
      );
      expect(reviewer, isNull);
    });

    test('allows localOnDevice when linked to a dedicated remote vision assistant', () {
      final linkedLocal = localEp.copyWith(visionEndpointId: 'ep-vision');
      final reviewer = VisualPreviewService.resolveVisionReviewer(
        callerEndpoint: linkedLocal,
        allEndpoints: [linkedLocal, visionEp],
      );
      expect(reviewer, isNotNull);
      expect(reviewer!.endpoint.id, 'ep-vision');
    });
  });

  group('noklyr_preview_render & ephemeral Vision sub-conversation', () {
    test('renders minigame with artifacts, calls dedicated Vision assistant without persisting messages, and saves screenshot', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);

      final agentRepo = AgentRepository(database: db);
      final artifactsRepo = ArtifactsRepository(db);
      final miniRepo = MiniGamesRepository(
        db,
        artifactsRepository: artifactsRepo,
      );

      final visionEp = await agentRepo.createEndpoint(
        label: 'Claude Vision',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-5',
      );
      final coderEp = await agentRepo.createEndpoint(
        label: 'DeepSeek Coder',
        baseUrl: 'https://api.deepseek.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
        visionEndpointId: visionEp.id,
        visionModel: 'claude-sonnet-4-5',
      );

      await artifactsRepo.upsertArtifact(
        scope: ArtifactScope.global,
        name: 'icons/star.svg',
        content: '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="6"/></svg>',
      );
      final game = await miniRepo.createGame(
        title: 'Neon Pong',
        description: 'Canvas Pong',
        htmlCode: '''<!doctype html><html><head></head><body>
<canvas id="c"></canvas>
<img src="artifact:@global/icons/star.svg">
<img src="artifact:sprites/pad.svg">
<script>window.NoklyrGame?.saveScore(0);</script>
</body></html>''',
      );
      await miniRepo.upsertArtifact(
        gameId: game.id,
        name: 'sprites/pad.svg',
        content: '<svg viewBox="0 0 20 6"><rect width="20" height="6"/></svg>',
      );

      String? capturedHtml;
      AgentEndpoint? invokedVisionEp;
      List<AgentAttachment>? invokedAttachments;

      final previewService = VisualPreviewService(
        captureOverride: ({
          required String html,
          required int cssWidth,
          required int cssHeight,
          required int waitMs,
          String? evalJs,
          String? workspaceDir,
          String? allowedSubfolder,
          String? basePath,
          required int backgroundColor,
        }) async {
          capturedHtml = html;
          return WebViewCaptureResult(
            pngBase64: _tinyPngBase64,
            width: 390,
            height: 844,
            cssWidth: cssWidth,
            cssHeight: cssHeight,
            nonBlankPercent: 48,
            consoleErrors: const [],
            consoleWarnings: const ['Deprecated API'],
            domMetrics: const {
              'horizontalOverflowPx': 0,
              'canvasCount': 1,
              'svgCount': 0,
              'imgCount': 2,
              'brokenImages': 0,
              'visibleTextExcerpt': 'SCORE 0',
            },
            evalResult: evalJs == null ? null : 'tick-ok',
          );
        },
        visionCompleteOverride: ({
          required AgentEndpoint endpoint,
          required String system,
          required String user,
          required List<AgentAttachment> attachments,
        }) async {
          invokedVisionEp = endpoint;
          invokedAttachments = attachments;
          return '1. Visual summary: Canvas arena centered, score crisp.\n2. Issues detected: None.';
        },
      );

      final registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        miniGamesRepository: miniRepo,
        artifactsRepository: artifactsRepo,
        visualPreviewService: previewService,
      );

      final tools = await registry.buildToolCatalog(coderEp);
      expect(tools.map((t) => t.name), contains('noklyr_preview_render'));

      final bindings = CodeModeCatalog.buildBindings(tools);
      expect(bindings.map((b) => b.sdkPath), contains('noklyr.preview.render'));

      // Execute through CodeModeToolHost -> verifies callerEndpoint propagation!
      final host = CodeModeToolHost(
        inner: LocalToolsHost(registry),
        sandbox: WebViewCodeSandbox(),
      );
      final previewTool = tools.firstWhere((t) => t.name == 'noklyr_preview_render');
      final nonCodeCoder = coderEp.copyWith(toolCallingMode: ToolCallingMode.classic);
      final rawOut = await host.executeWithContext(
        nonCodeCoder,
        previewTool,
        {
          'game': 'Neon Pong',
          'viewport': 'mobile_portrait',
          'focus': 'Check paddle spacing',
          'save_screenshot': true,
        },
        ToolExecutionContext(
          onProgressUpdate: (_) async {},
          requestApproval: ({required toolName, required inputJson, target}) async => true,
          isCancelled: () => false,
          onCancel: (_) {},
        ),
      );

      final out = jsonDecode(rawOut) as Map<String, dynamic>;
      expect(out['ok'], isTrue);
      expect(out['vision_status'], 'ok');
      expect(out['vision_reviewer']['assistant_id'], visionEp.id);
      expect(out['vision_reviewer']['model'], 'claude-sonnet-4-5');
      expect(out['vision_reviewer']['is_dedicated'], isTrue);
      expect(out['visual_review'], contains('Canvas arena centered'));
      expect(out['render_telemetry']['non_blank_percent'], 48);
      expect(out['render_telemetry']['canvas_count'], 1);
      expect(out['saved_screenshot_artifact']['name'], 'previews/neon_pong.png');
      expect(capturedHtml, contains('@global/icons/star.svg'));
      expect(capturedHtml, contains('sprites/pad.svg'));
      expect(capturedHtml, contains('__noklyrPreviewErrors'));
      expect(invokedVisionEp?.id, visionEp.id);
      expect(invokedAttachments?.single.mimeType, 'image/png');
      expect(invokedAttachments?.single.base64Data, _tinyPngBase64);

      // Ephemeral sub-conversation must NOT pollute AgentConversationsTable or AgentMessagesTable.
      expect(await db.select(db.agentConversationsTable).get(), isEmpty);
      expect(await db.select(db.agentMessagesTable).get(), isEmpty);

      // Saved screenshot persisted cleanly in game scope.
      final savedShot = await miniRepo.getArtifact(game.id, 'previews/neon_pong.png');
      expect(savedShot, isNotNull);
      expect(savedShot!.isBase64, isTrue);

      // Tool is omitted when enableVisualPreview is disabled.
      final disabledEp = coderEp.copyWith(enableVisualPreview: false);
      final disabledTools = await registry.buildToolCatalog(disabledEp);
      expect(disabledTools.map((t) => t.name), isNot(contains('noklyr_preview_render')));

      // Deleting dedicated vision endpoint clears visionEndpointId on DeepSeek coder.
      await agentRepo.deleteEndpoint(visionEp.id);
      final reloadedCoder = (await agentRepo.listEndpoints()).single;
      expect(reloadedCoder.visionEndpointId, isNull);

      final docs = AppDocs.search('vision screenshot');
      expect(docs, contains('noklyr_preview_render'));
    });

    test('returns vision_status=error with telemetry when Vision call fails', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final agentRepo = AgentRepository(database: db);
      final artifactsRepo = ArtifactsRepository(db);
      final coderEp = await agentRepo.createEndpoint(
        label: 'TextOnly',
        baseUrl: 'https://api.deepseek.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
      );
      await artifactsRepo.upsertArtifact(
        name: 'icons/badge.svg',
        content: '<svg viewBox="0 0 24 24"><rect width="20" height="20"/></svg>',
      );

      final previewService = VisualPreviewService(
        captureOverride: ({
          required String html,
          required int cssWidth,
          required int cssHeight,
          required int waitMs,
          String? evalJs,
          String? workspaceDir,
          String? allowedSubfolder,
          String? basePath,
          required int backgroundColor,
        }) async =>
            WebViewCaptureResult(
              pngBase64: _tinyPngBase64,
              width: 512,
              height: 512,
              cssWidth: cssWidth,
              cssHeight: cssHeight,
              nonBlankPercent: 32,
              domMetrics: const {'svgCount': 1, 'horizontalOverflowPx': 0},
            ),
        visionCompleteOverride: ({
          required AgentEndpoint endpoint,
          required String system,
          required String user,
          required List<AgentAttachment> attachments,
        }) async =>
            throw Exception('image_url is not supported by this model'),
      );

      final registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        artifactsRepository: artifactsRepo,
        visualPreviewService: previewService,
      );
      final tools = await registry.buildToolCatalog(coderEp);
      final tool = tools.firstWhere((t) => t.name == 'noklyr_preview_render');
      final res = jsonDecode(
        await registry.executeTool(
          tool,
          {
            'target_type': 'artifact',
            'artifact_name': 'icons/badge.svg',
            'viewport': 'square',
          },
          callerEndpoint: coderEp,
        ),
      ) as Map<String, dynamic>;

      expect(res['ok'], isTrue);
      expect(res['vision_status'], 'error');
      expect(res['vision_error'], contains('image_url is not supported'));
      expect(res['render_telemetry']['svg_count'], 1);
      expect(res['viewport']['preset'], 'square');
    });

    test('buildOpenAiRequestBody & buildAnthropicRequestBody attach PNG for one-shot prompt', () {
      final now = DateTime(2026);
      final att = AgentAttachment(
        name: 'render.png',
        mimeType: 'image/png',
        base64Data: _tinyPngBase64,
        isImage: true,
      );
      final msg = AgentMessage(
        id: 'm1',
        endpointId: 'ep',
        conversationId: 'once',
        role: AgentMessageRole.user,
        content: 'Inspect render',
        createdAt: now,
      );

      final openAiEp = AgentEndpoint(
        id: 'ep-oai',
        label: 'OAI',
        baseUrl: 'https://api.openai.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'gpt-4o',
        createdAt: now,
      );
      final oaiBody = AgentClientService.buildOpenAiRequestBody(
        endpoint: openAiEp,
        history: [msg],
        latestAttachments: [att],
      );
      final oaiUser = (oaiBody['messages'] as List).last as Map<String, dynamic>;
      expect((oaiUser['content'] as List).first['type'], 'image_url');

      final antEp = AgentEndpoint(
        id: 'ep-ant',
        label: 'Ant',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-5',
        createdAt: now,
      );
      final antBody = AgentClientService.buildAnthropicRequestBody(
        endpoint: antEp,
        history: [msg],
        latestAttachments: [att],
      );
      final antUser = (antBody['messages'] as List).last as Map<String, dynamic>;
      expect((antUser['content'] as List).first['type'], 'image');
    });
  });
}
