import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/services/game_net/game_net_mdns_binding.dart';
import 'package:noklyr/data/services/game_net/game_net_session.dart';
import 'package:noklyr/data/services/game_net/game_net_shim.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/game_web_host.dart';
import 'package:noklyr/data/minigames/mini_game_generator_service.dart';
import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/minitools/views/game_net_sheet.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Sandboxed mobile-first HTML5 / Canvas / JS player with:
/// - `window.NoklyrGame`: persistent Top Score, live score, state & haptics
/// - `window.GameAI`: Local-first embedded AI bridge with Remote fallback
/// - Native persistent Top Score HUD bar (with controlled reset)
/// - Live AI Remix via [MiniGameGeneratorService]
class MiniGamePlayerView extends StatefulWidget {
  const MiniGamePlayerView({
    super.key,
    required this.game,
    required this.repository,
    required this.agentViewModel,
    this.nodesRepository,
  });

  final MiniGame game;
  final MiniGamesRepository repository;
  final AgentViewModel agentViewModel;
  final NodesRepository? nodesRepository;

  static String? extractHtmlFromLlmOutput(String raw) =>
      MiniGameValidator.extractHtml(raw);

  @override
  State<MiniGamePlayerView> createState() => _MiniGamePlayerViewState();
}

class _MiniGamePlayerViewState extends State<MiniGamePlayerView> {
  final _generatorService = MiniGameGeneratorService();

  late MiniGame _game;
  late final WebViewController _webCtrl;
  late final MiniGameAiBridge _aiBridge;
  late final GameNetSession _net;
  StreamSubscription<GameNetMessageReceived>? _netSub;
  GameNetRole? _netRole;
  String? _lastNetError;

  /// Nom publié aux autres joueurs : pas encore de profil utilisateur, et
  /// « Vous » s'affichait tel quel chez les invités (illisible).
  static const _netPlayerName = 'Hôte';

  bool _initialized = false;
  bool _disposed = false;
  bool _lastBridgeBusy = false;
  int _currentScore = 0;
  bool _remixing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _game = widget.game;
    _aiBridge = MiniGameAiBridge(
      endpointsProvider: () => widget.agentViewModel.endpoints,
      selectedEndpointProvider: () => widget.agentViewModel.selectedEndpoint,
    )..addListener(_onAiBridgeChanged);

    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'NoklyrGameBridge',
        onMessageReceived: (msg) async {
          await _handleGameBridgeMessage(msg.message);
        },
      )
      ..addJavaScriptChannel(
        'NoklyrGameAiBridge',
        onMessageReceived: (msg) async {
          await _handleAiBridgeMessage(msg.message);
        },
      )
      ..addJavaScriptChannel(
        'NoklyrNetBridge',
        onMessageReceived: (msg) async {
          await _handleNetBridgeMessage(msg.message);
        },
      );

    // Le shim statique n'a pas accès au contrôleur : on lui en donne un.
    GameNetShim.runner = (session, script) => _webCtrl.runJavaScript(script);
    _net = GameNetSession(
      webPageBuilder: (token) => GameWebHost(
        game: _game,
        token: token,
        brightness: WidgetsBinding.instance.platformDispatcher.platformBrightness,
      ).handle,
      relayPageBuilder: (roomId, guestToken) => GameWebHost(
        game: _game,
        token: guestToken,
        brightness: WidgetsBinding.instance.platformDispatcher.platformBrightness,
        wsPath: '/v1/rooms/$roomId/ws?t={t}',
      ).buildPage(),
      // Best effort : sans mDNS la partie démarre en IP (voir GameNetSession).
      mdnsFactory: (port, token) async {
        final binding = GameNetMdnsBinding();
        await binding.start(port: port, token: token);
        return binding;
      },
    )..addListener(_onNetChanged);
    _netSub = _net.messages.listen((m) {
      if (_disposed) return;
      GameNetShim.pushMessage(_netSessionId, m.payload, m.fromPeerId);
    });
  }

  String get _netSessionId => 'game-${identityHashCode(_webCtrl)}';

  Future<void> _handleNetBridgeMessage(String raw) async {
    if (_disposed) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['t'] == 'send' && data['payload'] is Map) {
        await _net.send(
          Map<String, dynamic>.from(data['payload'] as Map),
        );
      }
    } catch (failure) {
      debugPrint('[game_net] message de jeu illisible: $failure');
    }
  }

  void _onNetChanged() {
    if (_disposed) return;
    final role = _net.role;
    if (role != _netRole) {
      _netRole = role;
      // Activée ou terminée : on recharge pour injecter (ou retirer) le shim.
      if (mounted) _loadHtml();
    }
    if (_net.isActive) {
      GameNetShim.pushPlayers(_netSessionId, _net.players, _netPlayerName);
    }
    final failure = _net.error;
    if (failure != null && failure != _lastNetError) {
      _lastNetError = failure;
      GameNetShim.pushClosed(_netSessionId, failure);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure)),
        );
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _webCtrl.setBackgroundColor(Theme.of(context).scaffoldBackgroundColor);
    if (!_initialized) {
      _initialized = true;
      _loadHtml();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _netSub?.cancel();
    _net.removeListener(_onNetChanged);
    _net.dispose();
    _aiBridge.removeListener(_onAiBridgeChanged);
    _aiBridge.dispose();
    super.dispose();
  }

  void _onAiBridgeChanged() {
    if (_disposed) return;
    if (_aiBridge.isLoading != _lastBridgeBusy) {
      _lastBridgeBusy = _aiBridge.isLoading;
      _webCtrl
          .runJavaScript('window.__noklyrAiLoading(${_aiBridge.isLoading});')
          .catchError((_) {});
    }
    if (mounted) setState(() {});
  }

  Future<void> _handleGameBridgeMessage(String raw) async {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final action = data['action']?.toString();
      switch (action) {
        case 'reportScore':
          final score = (data['score'] as num?)?.toInt() ?? 0;
          if (mounted && score != _currentScore) {
            setState(() => _currentScore = score);
          }
          await _persistHighScoreIfBeaten(score);
        case 'saveScore':
          final score = (data['score'] as num?)?.toInt() ?? 0;
          await _persistHighScoreIfBeaten(score);
        case 'resetHighScore':
          await _performResetHighScore();
        case 'saveState':
          final stateJson = jsonEncode(data['state'] ?? {});
          await widget.repository.updateState(_game.id, stateJson);
          if (mounted) {
            _game = _game.copyWith(stateJson: stateJson);
          }
        case 'haptic':
          await HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }

  Future<void> _persistHighScoreIfBeaten(int score) async {
    if (score <= _game.highScore) return;
    await widget.repository.updateHighScore(_game.id, score);
    if (_disposed) return;
    if (mounted) {
      setState(() => _game = _game.copyWith(highScore: score));
    }
    _webCtrl
        .runJavaScript('window.__noklyrSyncHighScore($score);')
        .catchError((_) {});
  }

  Future<void> _handleAiBridgeMessage(String raw) async {
    String reqId = '';
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      reqId = data['id']?.toString() ?? '';
      final result = await _aiBridge.handleRequest(data);
      if (_disposed || reqId.isEmpty) return;
      await _webCtrl.runJavaScript(
        'window.__noklyrAiResolve(${jsonEncode(reqId)}, ${jsonEncode(result)});',
      );
    } catch (_) {
      if (_disposed || reqId.isEmpty) return;
      final fallback = {'ok': false, 'engine': 'fallback', 'text': '', 'data': null};
      _webCtrl
          .runJavaScript(
            'window.__noklyrAiResolve(${jsonEncode(reqId)}, ${jsonEncode(fallback)});',
          )
          .catchError((_) {});
    }
  }

  void _loadHtml() {
    if (mounted && _currentScore != 0) {
      setState(() => _currentScore = 0);
    }
    final injected = MiniGameBridgeInjector.inject(
      _game,
      brightness: Theme.of(context).brightness,
      aiBridge: _aiBridge,
    );
    final shim = _net.isActive
        ? GameNetShim.injection(
            isHost: _net.role == GameNetRole.host,
            playerName: _netPlayerName,
          )
        : '';
    _webCtrl.loadHtmlString(_injectNetShim(injected, shim));
  }

  /// Insère le shim AVANT le script du jeu (dans `head`), pour que
  /// `window.NoklyrMultiplayer` existe quand le jeu s'initialise.
  static String _injectNetShim(String html, String script) {
    if (script.isEmpty) return html;
    final head = html.toLowerCase().indexOf('<head>');
    if (head >= 0) {
      final cut = head + '<head>'.length;
      return html.substring(0, cut) + script + html.substring(cut);
    }
    return script + html;
  }

  Future<void> _confirmResetHighScore() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Réinitialiser le Top Score ?'),
        content: Text(
          'Le record actuel (${_game.highScore}) pour « ${_game.title} » sera remis à zéro.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remettre à 0'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await _performResetHighScore();
    }
  }

  Future<void> _performResetHighScore() async {
    await widget.repository.resetHighScore(_game.id);
    if (_disposed || !mounted) return;
    setState(() => _game = _game.copyWith(highScore: 0));
    _webCtrl
        .runJavaScript('window.__noklyrSyncHighScore(0);')
        .catchError((_) {});
  }

  Future<void> _openAiEngineSheet() async {
    await showNoklyrSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final candidates = _aiBridge.resolveCandidates();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NoklyrSectionHeader(title: 'Moteur GameAI intégré'),
              const SizedBox(height: 6),
              Text(
                'Appels utilisés : ${_aiBridge.callsUsedThisSession}/${_aiBridge.maxPerSession} · Max ${_aiBridge.maxPerMinute}/min',
                style: NoklyrTheme.monoStyle(ctx, fontSize: 11),
              ),
              if (_aiBridge.activeEngineLabel != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Dernier moteur : ${_aiBridge.activeEngineLabel}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
              if (_aiBridge.lastError != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Dernière erreur : ${_aiBridge.lastError}',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: NoklyrTheme.semantic(ctx).warning,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              RadioGroup<MiniGameAiPreference>(
                groupValue: _aiBridge.preference,
                onChanged: (v) {
                  if (v == null) return;
                  _aiBridge.setPreference(v);
                  setSheetState(() {});
                },
                child: Column(
                  children: [
                    for (final pref in MiniGameAiPreference.values)
                      RadioListTile<MiniGameAiPreference>(
                        value: pref,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(pref.label),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                candidates.isEmpty
                    ? 'Aucun modèle compatible configuré (repli hors-ligne actif).'
                    : 'Chaîne active : ${candidates.map((e) => e.label).join(' → ')}',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showRemixDialog() async {
    final ep = widget.agentViewModel.selectedEndpoint;
    if (ep == null) {
      setState(
        () => _error =
            'Configurez un assistant IA dans l’onglet Agent pour remixer ce jeu.',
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
            labelText: 'Que doit modifier ou ajouter l’IA ?',
            hintText: 'Boss IA, bonus tactiles, vitesse adaptative...',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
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
      final outcome = await _generatorService.remixGame(
        endpoint: ep,
        currentHtml: _game.htmlCode,
        instruction: instruction,
        category: _game.category,
      );

      final updated = await widget.repository.updateGame(
        _game.copyWith(htmlCode: outcome.htmlCode),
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
    showNoklyrSheet<void>(
      context: context,
      builder: (ctx) => SizedBox(
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_game.title} · Source HTML5',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(ctx)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _game.htmlCode));
                    Navigator.of(ctx).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Source HTML copiée')),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final candidates = _aiBridge.resolveCandidates();
    final primaryIsLocal = candidates.isNotEmpty &&
        candidates.first.kind == AgentBackendKind.localOnDevice;
    final aiPillLabel = _aiBridge.isLoading
        ? 'IA active...'
        : candidates.isEmpty
            ? 'IA off'
            : '${primaryIsLocal ? 'IA Local' : 'IA Distant'} · ${_aiBridge.remainingInSession}';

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
              _game.createdBy,
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Multijoueur',
            onPressed: () => GameNetSheet.show(
              context,
              session: _net,
              game: _game,
              playerName: _netPlayerName,
              nodesRepository: widget.nodesRepository,
            ).then((_) {
              if (!_disposed && mounted) setState(() {});
            }),
            icon: Icon(
              _net.isActive ? Icons.groups : Icons.groups_outlined,
              size: 19,
              color: cs.onSurface,
            ),
          ),
          IconButton(
            tooltip: 'Remix IA',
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
            tooltip: 'Code HTML',
            onPressed: _showCodeSheet,
            icon: const Icon(Icons.code, size: 19),
          ),
          IconButton(
            tooltip: 'Relancer',
            onPressed: _loadHtml,
            icon: const Icon(Icons.refresh, size: 19),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(bottom: BorderSide(color: sem.borderSubtle)),
              ),
              child: Row(
                children: [
                  NoklyrStatusPill(
                    label: 'SCORE $_currentScore',
                    tone: NoklyrTone.neutral,
                  ),
                  const SizedBox(width: 6),
                  NoklyrStatusPill(
                    label: 'TOP ${_game.highScore}',
                    tone: _game.highScore > 0
                        ? NoklyrTone.success
                        : NoklyrTone.accent,
                    icon: Icons.emoji_events_outlined,
                  ),
                  if (_game.highScore > 0)
                    IconButton(
                      tooltip: 'Réinitialiser le Top Score',
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.restart_alt,
                        size: 17,
                        color: cs.onSurfaceVariant,
                      ),
                      onPressed: _confirmResetHighScore,
                    ),
                  const Spacer(),
                  NoklyrStatusPill(
                    label: aiPillLabel,
                    tone: _aiBridge.isLoading
                        ? NoklyrTone.accent
                        : (candidates.isEmpty
                            ? NoklyrTone.warning
                            : NoklyrTone.info),
                    showDot: _aiBridge.isLoading,
                    icon: _aiBridge.isLoading ? null : Icons.memory,
                    onTap: _openAiEngineSheet,
                  ),
                ],
              ),
            ),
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
