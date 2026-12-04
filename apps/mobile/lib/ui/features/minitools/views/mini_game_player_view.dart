import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Sandboxed HTML5 / Canvas / JS player with the `window.NoklyrGame` native bridge:
/// - `window.NoklyrGame.saveScore(score)` -> persists high score in Vault
/// - `window.NoklyrGame.saveState(obj)` -> persists JSON state in Vault
/// - `window.NoklyrGame.haptic()` -> triggers haptic feedback
/// - Live AI `Remix` button to patch/evolve the game with your active Assistant
class MiniGamePlayerView extends StatefulWidget {
  const MiniGamePlayerView({
    super.key,
    required this.game,
    required this.repository,
    required this.agentViewModel,
  });

  final MiniGame game;
  final MiniGamesRepository repository;
  final AgentViewModel agentViewModel;

  static String? extractHtmlFromLlmOutput(String raw) {
    final fenced =
        RegExp(r'```(?:html)?\s*([\s\S]*?)```', caseSensitive: false)
            .firstMatch(raw);
    final candidate = (fenced?.group(1) ?? raw).trim();
    if (candidate.toLowerCase().contains('<html') ||
        candidate.toLowerCase().contains('<!doctype')) {
      return candidate;
    }
    return null;
  }

  @override
  State<MiniGamePlayerView> createState() => _MiniGamePlayerViewState();
}

class _MiniGamePlayerViewState extends State<MiniGamePlayerView> {
  late MiniGame _game;
  late final WebViewController _webCtrl;
  bool _remixing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _game = widget.game;
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0D))
      ..addJavaScriptChannel(
        'NoklyrGameBridge',
        onMessageReceived: (msg) async {
          try {
            final data = jsonDecode(msg.message) as Map<String, dynamic>;
            final action = data['action']?.toString();
            if (action == 'saveScore') {
              final score = (data['score'] as num?)?.toInt() ?? 0;
              if (score > _game.highScore) {
                await widget.repository.updateHighScore(_game.id, score);
                if (mounted) {
                  setState(() => _game = _game.copyWith(highScore: score));
                }
              }
            } else if (action == 'saveState') {
              final stateJson = jsonEncode(data['state'] ?? {});
              await widget.repository.updateState(_game.id, stateJson);
              if (mounted) {
                _game = _game.copyWith(stateJson: stateJson);
              }
            } else if (action == 'haptic') {
              await HapticFeedback.lightImpact();
            }
          } catch (_) {}
        },
      );
    _loadHtml();
  }

  void _loadHtml() {
    final injected = injectNoklyrBridge(_game);
    _webCtrl.loadHtmlString(injected);
  }

  static String injectNoklyrBridge(MiniGame game) {
    final safeState = game.stateJson.trim().isEmpty ? '{}' : game.stateJson;
    final bridgeScript = '''
<script>
window.NOKLYR_HIGH_SCORE = ${game.highScore};
window.NOKLYR_INITIAL_STATE = $safeState;
window.NoklyrGame = {
  saveScore: (score) => NoklyrGameBridge.postMessage(JSON.stringify({ action: 'saveScore', score: Number(score) || 0 })),
  saveState: (state) => NoklyrGameBridge.postMessage(JSON.stringify({ action: 'saveState', state })),
  loadState: () => window.NOKLYR_INITIAL_STATE || {},
  haptic: () => NoklyrGameBridge.postMessage(JSON.stringify({ action: 'haptic' }))
};
</script>
''';
    final html = game.htmlCode;
    final headIdx = html.toLowerCase().indexOf('<head>');
    if (headIdx != -1) {
      return '${html.substring(0, headIdx + 6)}\n$bridgeScript\n${html.substring(headIdx + 6)}';
    }
    return '$bridgeScript\n$html';
  }

  Future<void> _showRemixDialog() async {
    final ep = widget.agentViewModel.selectedEndpoint;
    if (ep == null) {
      setState(
        () => _error = 'Configure an AI assistant in Agent tab to remix games.',
      );
      return;
    }

    final promptCtrl = TextEditingController();
    final instruction = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remix · ${_game.title}'),
        content: TextField(
          controller: promptCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'What should AI change or fix?',
            hintText: 'Add speed power-ups, sound effects, or fix touch controls',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(promptCtrl.text.trim()),
            child: const Text('Remix'),
          ),
        ],
      ),
    );
    promptCtrl.dispose();
    if (instruction == null || instruction.isEmpty) return;

    setState(() {
      _remixing = true;
      _error = null;
    });

    try {
      final client = AgentClientService();
      final msg = AgentMessage(
        id: 'remix_${DateTime.now().microsecondsSinceEpoch}',
        endpointId: ep.id,
        conversationId: 'minigame_remix',
        role: AgentMessageRole.user,
        content:
            'Modify this self-contained HTML5 mobile mini-game/app according to the user request.\n'
            'Keep the obsidian dark monochrome palette (#0B0B0D bg, #121215 surface, #F4F4F6 text, #4ADE80 accent), '
            'mobile touch controls, and `window.NoklyrGame.saveScore(n)` / `window.NoklyrGame.haptic()` calls.\n'
            'Output ONLY the complete updated HTML document (starting with <!doctype html>), no markdown explanation.\n\n'
            'USER REQUEST: $instruction\n\n'
            'CURRENT HTML:\n${_game.htmlCode}',
        createdAt: DateTime.now(),
      );

      final stream = switch (ep.kind) {
        AgentBackendKind.anthropic =>
          client.streamAnthropic(endpoint: ep, history: [msg]),
        AgentBackendKind.localOnDevice =>
          client.streamLocalOnDevice(endpoint: ep, history: [msg]),
        _ => client.streamOpenAiCompatible(endpoint: ep, history: [msg]),
      };

      final buf = StringBuffer();
      await for (final ev in stream) {
        if (ev is AgentTextDeltaEvent) buf.write(ev.delta);
        if (ev is AgentErrorEvent) throw Exception(ev.message);
      }

      final extracted =
          MiniGamePlayerView.extractHtmlFromLlmOutput(buf.toString());
      if (extracted == null) {
        throw Exception('AI did not return a valid HTML document.');
      }

      final updated = await widget.repository.updateGame(
        _game.copyWith(htmlCode: extracted),
      );
      if (!mounted) return;
      setState(() {
        _game = updated;
        _remixing = false;
      });
      _loadHtml();
    } catch (e) {
      if (mounted) {
        setState(() {
          _remixing = false;
          _error = e.toString();
        });
      }
    }
  }

  void _showCodeSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${_game.title} · HTML5 Source',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _game.htmlCode));
                        Navigator.of(ctx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied HTML source')),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _game.htmlCode,
                      style: NoklyrTheme.monoStyle(ctx, fontSize: 10.5)
                          .copyWith(color: Theme.of(ctx).colorScheme.onSurface),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _game.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            Text(
              'BEST ${_game.highScore} · ${_game.createdBy}',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Remix with AI',
            onPressed: _remixing ? null : _showRemixDialog,
            icon: _remixing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.auto_awesome_outlined,
                    size: 19,
                    color: cs.onSurface,
                  ),
          ),
          IconButton(
            tooltip: 'View HTML code',
            onPressed: _showCodeSheet,
            icon: const Icon(Icons.code, size: 19),
          ),
          IconButton(
            tooltip: 'Restart',
            onPressed: _loadHtml,
            icon: const Icon(Icons.refresh, size: 19),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: NoklyrErrorBanner(
                  message: _error!,
                  onDismiss: () => setState(() => _error = null),
                ),
              ),
            Expanded(
              child: WebViewWidget(controller: _webCtrl),
            ),
          ],
        ),
      ),
    );
  }
}
