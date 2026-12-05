import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Result returned by [MiniGameGeneratorService] containing validated,
/// mobile-repaired HTML5 source and validation diagnostics.
class MiniGameGenerationOutcome {
  const MiniGameGenerationOutcome({
    required this.htmlCode,
    required this.report,
    this.repairedTopScore = false,
  });

  final String htmlCode;
  final MiniGameValidationReport report;
  final bool repairedTopScore;
}

/// Decoupled HTML5 mini-game & mini-app generation/remix orchestrator enforcing
/// mobile-first touch ergonomics, Editorial Dark/Light CSS tokens, embedded
/// `window.GameAI`, and guaranteed persistent Top Score wiring.
class MiniGameGeneratorService {
  MiniGameGeneratorService({
    MiniGameModelInvoker? invoker,
  }) : _invoker = invoker ?? _defaultStreamInvoker;

  final MiniGameModelInvoker _invoker;

  static const String _systemPrompt =
      'You are an expert mobile HTML5 game and micro-app engineer for Noklyr Mobile. '
      'Every output must be a complete, single-file offline HTML5 document starting with '
      '<!doctype html>, optimized for portrait phone touchscreens with zero external CDNs.';

  /// Builds the strict generation prompt enforcing mobile-first layout,
  /// Editorial CSS tokens, optional `window.GameAI`, and guaranteed Top Score.
  static String buildGeneratePrompt({
    required String title,
    required String description,
    required String category,
  }) {
    final isApp = category == 'app';
    return '''
Create a complete, polished, single-file HTML5 ${isApp ? 'mobile mini-app' : 'mobile mini-game'} for Noklyr Mobile.

MANDATORY MOBILE-FIRST & THEME RULES:
- Portrait mobile viewport first (`<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">`), height `100dvh`, responsive flex/grid layout (`max-width: 100vw`).
- Large ergonomic touch controls (buttons >= 48px height, swipe/tap gestures on `<canvas>` with `touch-action: none`). Never rely on keyboard arrows or mouse hover.
- Use Noklyr Editorial CSS tokens with Dark/Light theme fallbacks so both themes look crisp:
  `var(--noklyr-bg, #0A0B0E)`, `var(--noklyr-surface, #12141A)`, `var(--noklyr-surface-elevated, #1A1D26)`,
  `var(--noklyr-border, #262A36)`, `var(--noklyr-text, #F3F4F6)`, `var(--noklyr-text-muted, #9499A8)`,
  `var(--noklyr-accent, #6384FF)`, `var(--noklyr-success, #34D399)`, `var(--noklyr-danger, #F87171)`.
- Zero external script or stylesheet CDNs (100% offline self-contained).

${isApp ? 'SCORE / CONFIG / MULTI-MATCH API:' : 'PERSISTENCE, CONFIGS, MULTIPLE MATCHES & TOP SCORE:'}
- Config & saved matches ("plusieurs parties"):
  - Game config JSON: `window.NOKLYR_GAME_CONFIG || {}`, `window.NoklyrGame?.getConfig()`, `await window.NoklyrGame?.saveConfig(cfg)`.
  - Multiple matches: `window.NOKLYR_ACTIVE_MATCH`, `window.NoklyrGame?.matches?.{list(), listSync(), current(), create({name, config, state, summary, score}), load(id), save(patch), delete(id)}`, and event `noklyr:match`.
  - Scoped state: `window.NoklyrGame?.saveState(obj)` / `window.NoklyrGame?.loadState()` (stored per active match when one is active).
- Score (for score-based games): initialize from `let bestScore = Number(window.NOKLYR_HIGH_SCORE || 0);`, call `window.NoklyrGame?.reportScore(score)` on updates, `window.NoklyrGame?.saveScore(bestScore)` on new best/game over, and listen to `window.addEventListener('noklyr:highscore', ...)`.
- Always use `window.NoklyrGame?.haptic()` on key impacts.

REAL-TIME MULTIPLAYER API (`window.NoklyrMultiplayer`, optional — always support solo fallback when `!window.NoklyrMultiplayer?.available`):
- Hosts run in-app; guests join via browser or app (LAN / Hotspot / Wi-Fi Direct / Relay).
- `window.NoklyrMultiplayer.isHost`, `.selfName`, `.players` (`[{id, name}]` excluding self)
- `window.NoklyrMultiplayer.send(payloadObj)`, `.onMessage((payload, fromId) => ...)`, `.onPeers((players, selfName) => ...)`, `.onClose((reason) => ...)`

EMBEDDED GAME AI API (`window.GameAI`, optional when gameplay/app benefits from AI):
- `await window.GameAI.ask(prompt, { system, fallback })` -> resolves `{ ok, engine, text, remaining, error }`
- `await window.GameAI.askJson(prompt, { system, fallback })` -> resolves `{ ok, engine, data, text, remaining, error }`
- `window.GameAI.onLoadingChange((busy) => ...)` -> show a clear loading badge while AI thinks, and always provide an offline `fallback` so the game stays playable even offline.

Output ONLY the raw HTML document starting with `<!doctype html>`, no prose or explanation.

TITLE: ${title.trim().isEmpty ? (isApp ? 'Custom Mini-App' : 'Custom Mini-Game') : title.trim()}
DESCRIPTION: ${description.trim()}
''';
  }

  /// Builds the remix/update prompt preserving mobile ergonomics, theme tokens,
  /// `window.GameAI`, and persistent Top Score.
  static String buildRemixPrompt({
    required String currentHtml,
    required String instruction,
    required String category,
  }) {
    final isApp = category == 'app';
    return '''
Modify this self-contained HTML5 mobile ${isApp ? 'mini-app' : 'mini-game'} according to the user request.

PRESERVE ALL NOKLYR REQUIREMENTS:
- Mobile portrait touch controls (>= 48px targets, `100dvh`, `touch-action: none` on canvas, no keyboard/hover dependency).
- Editorial theme variables `var(--noklyr-bg)`, `var(--noklyr-surface)`, `var(--noklyr-text)`, `var(--noklyr-accent)` with fallbacks, zero external CDNs.
- Preserve any existing attached or global artifact references (`artifact:<name>`, `artifact:@global/<name>`, `window.NoklyrAssets.*`) unless replacing them.
- ${isApp ? 'Preserve `window.NoklyrGame` config/state/matches/score hooks if present.' : 'Preserve persistence (`window.NoklyrGame.getConfig/saveConfig`, `window.NoklyrGame.matches.*`, `saveState`, `reportScore`, `saveScore`, `noklyr:highscore`) and `window.NoklyrMultiplayer` hooks if present.'}
- If using AI features, call `window.GameAI.ask(...)` / `window.GameAI.askJson(...)` with loading indicator & offline `fallback`.
Output ONLY the complete updated HTML document starting with `<!doctype html>`, no markdown explanation.

USER REQUEST: ${instruction.trim()}

CURRENT HTML:
$currentHtml
''';
  }

  /// Generates a validated, mobile-repaired HTML5 mini-game/app with
  /// automatic 1-pass Top Score repair if the LLM omits `saveScore(...)`.
  Future<MiniGameGenerationOutcome> generateGame({
    required AgentEndpoint endpoint,
    required String title,
    required String description,
    String category = 'game',
  }) {
    final prompt = buildGeneratePrompt(
      title: title,
      description: description,
      category: category,
    );
    return _runPipeline(
      endpoint: endpoint,
      prompt: prompt,
      category: category,
    );
  }

  /// Remixes an existing HTML5 mini-game/app with automatic validation and
  /// 1-pass Top Score repair if missing.
  Future<MiniGameGenerationOutcome> remixGame({
    required AgentEndpoint endpoint,
    required String currentHtml,
    required String instruction,
    String category = 'game',
  }) {
    final prompt = buildRemixPrompt(
      currentHtml: currentHtml,
      instruction: instruction,
      category: category,
    );
    return _runPipeline(
      endpoint: endpoint,
      prompt: prompt,
      category: category,
    );
  }

  Future<MiniGameGenerationOutcome> _runPipeline({
    required AgentEndpoint endpoint,
    required String prompt,
    required String category,
  }) async {
    final raw = await _invoker(endpoint, _systemPrompt, prompt, 16384);
    final extracted = MiniGameValidator.extractHtml(raw);
    if (extracted == null) {
      throw const FormatException(
        'AI response did not contain a valid HTML5 document.',
      );
    }

    var report = MiniGameValidator.validateAndRepair(
      extracted,
      category: category,
    );
    var repairedTopScore = false;

    if (category != 'app' &&
        report.missingItems.contains('top_score_persistence')) {
      final repairPrompt = '''
Fix the HTML5 mobile game below so it guarantees persistent Top Score tracking:
1. Initialize `let bestScore = Number(window.NOKLYR_HIGH_SCORE || 0);` and show both current SCORE and TOP SCORE clearly on screen.
2. Call `window.NoklyrGame?.reportScore(score)` on score updates and `window.NoklyrGame?.saveScore(bestScore)` whenever `score > bestScore` and on game over.
3. Listen to `window.addEventListener('noklyr:highscore', (e) => { bestScore = Number(e.detail?.highScore || 0); ... })` to refresh the display on reset.
Preserve all gameplay mechanics and mobile touch controls. Output ONLY the complete HTML document starting with `<!doctype html>`.

HTML TO FIX:
${report.repairedHtml}
''';
      final repairedRaw = await _invoker(
        endpoint,
        _systemPrompt,
        repairPrompt,
        16384,
      );
      final repairedExtracted = MiniGameValidator.extractHtml(repairedRaw);
      if (repairedExtracted != null) {
        report = MiniGameValidator.validateAndRepair(
          repairedExtracted,
          category: category,
        );
        repairedTopScore = true;
      }
    }

    return MiniGameGenerationOutcome(
      htmlCode: report.repairedHtml,
      report: report,
      repairedTopScore: repairedTopScore,
    );
  }

  static Future<String> _defaultStreamInvoker(
    AgentEndpoint endpoint,
    String systemPrompt,
    String userPrompt,
    int maxTokens,
  ) async {
    final client = AgentClientService();
    final epWithSystem = (endpoint.systemPrompt == null ||
            endpoint.systemPrompt!.trim().isEmpty)
        ? endpoint.copyWith(systemPrompt: systemPrompt)
        : endpoint;
    final msg = AgentMessage(
      id: 'mg_${DateTime.now().microsecondsSinceEpoch}',
      endpointId: endpoint.id,
      conversationId: 'minigame_gen',
      role: AgentMessageRole.user,
      content: userPrompt,
      createdAt: DateTime.now(),
    );

    final stream = switch (endpoint.kind) {
      AgentBackendKind.anthropic => client.streamAnthropic(
        endpoint: epWithSystem,
        history: [msg],
        maxTokens: maxTokens,
      ),
      AgentBackendKind.localOnDevice =>
        client.streamLocalOnDevice(endpoint: epWithSystem, history: [msg]),
      _ =>
        client.streamOpenAiCompatible(endpoint: epWithSystem, history: [msg]),
    };

    final buf = StringBuffer();
    await for (final ev in stream) {
      if (ev is AgentTextDeltaEvent) buf.write(ev.delta);
      if (ev is AgentErrorEvent) throw Exception(ev.message);
    }
    return buf.toString();
  }
}
