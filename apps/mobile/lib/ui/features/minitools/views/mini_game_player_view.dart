import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/services/game_net/game_net_mdns_binding.dart';
import 'package:noklyr/data/services/game_net/game_net_session.dart';
import 'package:noklyr/data/services/game_net/game_net_shim.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/game_web_host.dart';
import 'package:noklyr/data/services/game_net/relay_preferences.dart';
import 'package:noklyr/data/minigames/mini_game_generator_service.dart';
import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/artifacts/views/artifact_viewer_view.dart';
import 'package:noklyr/ui/features/artifacts/views/artifacts_view.dart';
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
    this.initialMatchId,
  });

  final MiniGame game;
  final MiniGamesRepository repository;
  final AgentViewModel agentViewModel;
  final NodesRepository? nodesRepository;
  final String? initialMatchId;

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
  List<MiniGameMatch> _matches = const [];
  MiniGameMatch? _activeMatch;
  List<AppArtifact> _artifacts = const [];
  List<AppArtifact> _globalArtifacts = const [];

  /// Pseudo par défaut de l'hôte (modifiable et mémorisé dans [RelayPreferences]).
  String _netPlayerName = 'Hôte';

  bool _initialized = false;
  bool _disposed = false;
  bool _lastBridgeBusy = false;
  int _currentScore = 0;
  bool _remixing = false;
  String? _error;

  final GlobalKey _webViewKey = GlobalKey();
  bool _isFullscreen = false;
  double _exitBtnTop = 10.0;

  @override
  void initState() {
    super.initState();
    _game = widget.game;
    unawaited(_loadSavedNetPlayerName());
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
      gameTitle: _game.title,
      webPageBuilder: (token) => GameWebHost(
        game: _game,
        token: token,
        brightness: WidgetsBinding.instance.platformDispatcher.platformBrightness,
        hostName: _netPlayerName,
        artifacts: _artifacts,
        globalArtifacts: _globalArtifacts,
      ).handle,
      relayPageBuilder: (roomId, guestToken) => GameWebHost(
        game: _game,
        token: guestToken,
        brightness: WidgetsBinding.instance.platformDispatcher.platformBrightness,
        wsPath: '/v1/rooms/$roomId/ws?t={t}',
        hostName: _netPlayerName,
        artifacts: _artifacts,
        globalArtifacts: _globalArtifacts,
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

  Future<void> _loadSavedNetPlayerName() async {
    final saved = await RelayPreferences().playerName();
    if (_disposed || !mounted || saved == null) return;
    if (_netPlayerName == 'Hôte') {
      setState(() => _netPlayerName = saved);
    }
  }

  void _updateNetPlayerName(String next) {
    final clean = RelayPreferences.normalizePlayerName(next);
    if (clean == null || clean == _netPlayerName) return;
    setState(() => _netPlayerName = clean);
    if (_net.isActive) {
      GameNetShim.pushPlayers(_netSessionId, _net.players, _netPlayerName);
    }
  }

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
      unawaited(_bootstrapMatchesAndLoad());
    }
  }

  Future<void> _bootstrapMatchesAndLoad() async {
    try {
      final list = await widget.repository.listMatches(_game.id);
      final artifacts = await widget.repository.listArtifacts(_game.id);
      final globalArtifacts = await widget.repository.listGlobalArtifacts();
      if (_disposed || !mounted) return;
      MiniGameMatch? picked;
      if (widget.initialMatchId != null) {
        picked = list.where((m) => m.id == widget.initialMatchId).firstOrNull;
      }
      picked ??= list.where((m) => m.status == 'active').firstOrNull;
      picked ??= list.firstOrNull;
      setState(() {
        _matches = list;
        _activeMatch = picked;
        _artifacts = artifacts;
        _globalArtifacts = globalArtifacts;
        _currentScore = picked?.score ?? 0;
      });
    } catch (_) {}
    if (!_disposed && mounted) _loadHtml();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_isFullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _netSub?.cancel();
    _net.removeListener(_onNetChanged);
    _net.dispose();
    _aiBridge.removeListener(_onAiBridgeChanged);
    _aiBridge.dispose();
    super.dispose();
  }

  Future<void> _setFullscreen(bool enabled) async {
    if (_disposed || !mounted) return;
    setState(() => _isFullscreen = enabled);
    await SystemChrome.setEnabledSystemUIMode(
      enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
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

  static String _encodeObjectArg(Object? raw, {String fallback = '{}'}) {
    if (raw == null) return fallback;
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return fallback;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) return jsonEncode(decoded);
      } catch (_) {}
      return fallback;
    }
    if (raw is Map) return jsonEncode(raw);
    return fallback;
  }

  void _resolveGameBridge(String? reqId, Object? value) {
    if (reqId == null || reqId.isEmpty || _disposed) return;
    _webCtrl
        .runJavaScript(
          'window.__noklyrGameResolve(${jsonEncode(reqId)}, ${jsonEncode(value)});',
        )
        .catchError((_) {});
  }

  void _pushMatchesToWebView() {
    if (_disposed) return;
    final activeMap = _activeMatch?.toBridgeMap();
    final listMaps = [
      for (final m in _matches) m.toBridgeMap(includeState: false),
    ];
    _webCtrl
        .runJavaScript(
          'window.__noklyrSyncMatches(${jsonEncode(activeMap)}, ${jsonEncode(listMaps)});',
        )
        .catchError((_) {});
  }

  void _pushConfigToWebView(String configJson) {
    if (_disposed) return;
    final decoded = jsonDecode(_encodeObjectArg(configJson));
    _webCtrl
        .runJavaScript('window.__noklyrSyncConfig(${jsonEncode(decoded)});')
        .catchError((_) {});
  }

  Future<void> _handleGameBridgeMessage(String raw) async {
    String? reqId;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      reqId = data['reqId']?.toString();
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
          final stateJson = _encodeObjectArg(data['state']);
          final active = _activeMatch;
          if (active != null) {
            final updated = await widget.repository.updateMatch(
              active.copyWith(stateJson: stateJson),
            );
            final list = await widget.repository.listMatches(_game.id);
            if (!_disposed && mounted) {
              setState(() {
                _matches = list;
                _activeMatch = updated;
              });
            }
            _pushMatchesToWebView();
          } else {
            await widget.repository.updateState(_game.id, stateJson);
            if (mounted) {
              _game = _game.copyWith(stateJson: stateJson);
            }
          }
        case 'saveConfig':
          final configJson = _encodeObjectArg(data['config']);
          await widget.repository.updateConfig(_game.id, configJson);
          if (!_disposed && mounted) {
            setState(() => _game = _game.copyWith(configJson: configJson));
          }
          _pushConfigToWebView(configJson);
          _resolveGameBridge(reqId, jsonDecode(configJson));
        case 'listMatches':
          final list = await widget.repository.listMatches(_game.id);
          if (!_disposed && mounted) setState(() => _matches = list);
          _resolveGameBridge(
            reqId,
            [for (final m in list) m.toBridgeMap(includeState: false)],
          );
        case 'createMatch':
          final created = await widget.repository.createMatch(
            gameId: _game.id,
            name: data['name']?.toString().trim().isNotEmpty == true
                ? data['name'].toString().trim()
                : 'Partie ${_matches.length + 1}',
            status: data['status']?.toString() ?? 'active',
            configJson: _encodeObjectArg(
              data['config'],
              fallback: _game.configJson,
            ),
            stateJson: _encodeObjectArg(data['state']),
            summary: data['summary']?.toString() ?? '',
            score: (data['score'] as num?)?.toInt() ?? 0,
          );
          final list = await widget.repository.listMatches(_game.id);
          if (!_disposed && mounted) {
            setState(() {
              _matches = list;
              _activeMatch = created;
              _currentScore = created.score;
            });
          }
          _pushMatchesToWebView();
          _resolveGameBridge(reqId, created.toBridgeMap());
        case 'loadMatch':
          final matchId = data['matchId']?.toString().trim() ?? '';
          final found = matchId.isEmpty
              ? null
              : await widget.repository.getMatch(matchId);
          final list = await widget.repository.listMatches(_game.id);
          if (found == null) {
            _resolveGameBridge(reqId, {'__noklyrError': 'Partie introuvable.'});
            return;
          }
          if (!_disposed && mounted) {
            setState(() {
              _matches = list;
              _activeMatch = found;
              _currentScore = found.score;
            });
          }
          _pushMatchesToWebView();
          _resolveGameBridge(reqId, found.toBridgeMap());
        case 'saveMatch':
          final matchId = data['matchId']?.toString().trim();
          final existing = (matchId != null && matchId.isNotEmpty)
              ? await widget.repository.getMatch(matchId)
              : _activeMatch;
          final MiniGameMatch saved;
          if (existing == null) {
            saved = await widget.repository.createMatch(
              gameId: _game.id,
              name: data['name']?.toString().trim().isNotEmpty == true
                  ? data['name'].toString().trim()
                  : 'Partie ${_matches.length + 1}',
              status: data['status']?.toString() ?? 'active',
              configJson: data['config'] != null
                  ? _encodeObjectArg(data['config'])
                  : _game.configJson,
              stateJson: data['state'] != null
                  ? _encodeObjectArg(data['state'])
                  : '{}',
              summary: data['summary']?.toString() ?? '',
              score: (data['score'] as num?)?.toInt() ?? _currentScore,
            );
          } else {
            saved = await widget.repository.updateMatch(
              existing.copyWith(
                name: data['name']?.toString(),
                status: data['status']?.toString(),
                configJson: data['config'] != null
                    ? _encodeObjectArg(data['config'])
                    : null,
                stateJson: data['state'] != null
                    ? _encodeObjectArg(data['state'])
                    : null,
                summary: data['summary']?.toString(),
                score: (data['score'] as num?)?.toInt(),
              ),
            );
          }
          final list = await widget.repository.listMatches(_game.id);
          if (!_disposed && mounted) {
            setState(() {
              _matches = list;
              if (_activeMatch == null || _activeMatch!.id == saved.id) {
                _activeMatch = saved;
                if (data['score'] != null) _currentScore = saved.score;
              }
            });
          }
          _pushMatchesToWebView();
          _resolveGameBridge(reqId, saved.toBridgeMap());
        case 'deleteMatch':
          final matchId = data['matchId']?.toString().trim() ?? '';
          if (matchId.isNotEmpty) {
            await widget.repository.deleteMatch(matchId);
          }
          final list = await widget.repository.listMatches(_game.id);
          if (!_disposed && mounted) {
            setState(() {
              _matches = list;
              if (_activeMatch?.id == matchId) {
                _activeMatch = list.firstOrNull;
              }
            });
          }
          _pushMatchesToWebView();
          _resolveGameBridge(reqId, true);
        case 'haptic':
          await HapticFeedback.lightImpact();
      }
    } catch (e) {
      if (reqId != null && reqId.isNotEmpty) {
        _resolveGameBridge(reqId, {'__noklyrError': e.toString()});
      }
    }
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
    final targetScore = _activeMatch?.score ?? 0;
    if (mounted && _currentScore != targetScore) {
      setState(() => _currentScore = targetScore);
    }
    final injected = MiniGameBridgeInjector.inject(
      _game,
      brightness: Theme.of(context).brightness,
      aiBridge: _aiBridge,
      activeMatch: _activeMatch,
      matches: _matches,
      artifacts: _artifacts,
      globalArtifacts: _globalArtifacts,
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
        title: Text(
          ctx.tr('Réinitialiser le Top Score ?', 'Reset High Score?'),
        ),
        content: Text(
          ctx.tr(
            'Le record actuel (${_game.highScore}) pour « ${_game.title} » sera remis à zéro.',
            'Current record (${_game.highScore}) for "${_game.title}" will be reset to zero.',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr('Remettre à 0', 'Reset to 0')),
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
              NoklyrSectionHeader(
                title: ctx.tr(
                  'Moteur GameAI intégré',
                  'Built-in GameAI Engine',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                ctx.tr(
                  'Appels utilisés : ${_aiBridge.callsUsedThisSession}/${_aiBridge.maxPerSession} · Max ${_aiBridge.maxPerMinute}/min',
                  'Calls used: ${_aiBridge.callsUsedThisSession}/${_aiBridge.maxPerSession} · Max ${_aiBridge.maxPerMinute}/min',
                ),
                style: NoklyrTheme.monoStyle(ctx, fontSize: 11),
              ),
              if (_aiBridge.activeEngineLabel != null) ...[
                const SizedBox(height: 4),
                Text(
                  ctx.tr(
                    'Dernier moteur : ${_aiBridge.activeEngineLabel}',
                    'Last engine: ${_aiBridge.activeEngineLabel}',
                  ),
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
              if (_aiBridge.lastError != null) ...[
                const SizedBox(height: 4),
                Text(
                  ctx.tr(
                    'Dernière erreur : ${_aiBridge.lastError}',
                    'Last error: ${_aiBridge.lastError}',
                  ),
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
                    ? ctx.tr(
                        'Aucun modèle compatible configuré (repli hors-ligne actif).',
                        'No compatible model configured (offline fallback active).',
                      )
                    : ctx.tr(
                        'Chaîne active : ${candidates.map((e) => e.label).join(' → ')}',
                        'Active chain: ${candidates.map((e) => e.label).join(' → ')}',
                      ),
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
        () => _error = context.tr(
          'Configurez un assistant IA dans l’onglet Agent pour remixer ce jeu.',
          'Configure an AI assistant in the Agent tab to remix this game.',
        ),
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
          decoration: InputDecoration(
            labelText: ctx.tr(
              'Que doit modifier ou ajouter l’IA ?',
              'What should the AI modify or add?',
            ),
            hintText: ctx.tr(
              'Boss IA, bonus tactiles, vitesse adaptative...',
              'AI boss, touch power-ups, adaptive speed...',
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.l10n.actionCancel),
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
                    context.tr(
                      '${_game.title} · Source HTML5',
                      '${_game.title} · HTML5 Source',
                    ),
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
                      SnackBar(
                        content: Text(
                          context.tr(
                            'Source HTML copiée',
                            'HTML source copied',
                          ),
                        ),
                      ),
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

  String _compactMatchLabel(BuildContext context) {
    final active = _activeMatch;
    if (active == null) {
      return context.tr(
        'Parties (${_matches.length})',
        'Matches (${_matches.length})',
      );
    }
    final name = active.name.trim();
    return name.length > 14 ? '${name.substring(0, 13)}…' : name;
  }

  Future<void> _openMatchesSheet() async {
    _matches = await widget.repository.listMatches(_game.id);
    if (!mounted || _disposed) return;

    await showNoklyrSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cs = Theme.of(ctx).colorScheme;
          Future<void> refresh() async {
            final list = await widget.repository.listMatches(_game.id);
            if (_disposed || !mounted) return;
            setState(() {
              _matches = list;
              if (_activeMatch != null) {
                _activeMatch = list
                    .where((m) => m.id == _activeMatch!.id)
                    .firstOrNull;
              }
            });
            if (ctx.mounted) setSheetState(() {});
          }

          Future<void> createNewMatch() async {
            final defaultMatchName = ctx.tr(
              'Partie ${_matches.length + 1}',
              'Match ${_matches.length + 1}',
            );
            final nameCtrl = TextEditingController(text: defaultMatchName);
            final cfgCtrl = TextEditingController(
              text: _game.configJson.trim().isEmpty || _game.configJson.trim() == '{}'
                  ? '{}'
                  : _game.configJson,
            );
            String? jsonError;
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (dCtx) => StatefulBuilder(
                builder: (dCtx, setDlgState) => AlertDialog(
                  title: Text(dCtx.tr('Nouvelle partie', 'New match')),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: InputDecoration(
                          labelText: dCtx.tr('Nom de la partie', 'Match name'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: cfgCtrl,
                        maxLines: 3,
                        style: NoklyrTheme.monoStyle(dCtx, fontSize: 11),
                        decoration: InputDecoration(
                          labelText: dCtx.tr(
                            'Config JSON (optionnel)',
                            'JSON Config (optional)',
                          ),
                          errorText: jsonError,
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    OutlinedButton(
                      onPressed: () => Navigator.of(dCtx).pop(false),
                      child: Text(dCtx.l10n.actionCancel),
                    ),
                    FilledButton(
                      onPressed: () {
                        final rawCfg = cfgCtrl.text.trim();
                        if (rawCfg.isNotEmpty) {
                          try {
                            final dec = jsonDecode(rawCfg);
                            if (dec is! Map) {
                              setDlgState(
                                () => jsonError = dCtx.tr(
                                  'Un objet JSON {...} est attendu.',
                                  'A JSON object {...} is expected.',
                                ),
                              );
                              return;
                            }
                          } catch (_) {
                            setDlgState(
                              () => jsonError = dCtx.tr(
                                'JSON invalide.',
                                'Invalid JSON.',
                              ),
                            );
                            return;
                          }
                        }
                        Navigator.of(dCtx).pop(true);
                      },
                      child: Text(dCtx.tr('Démarrer', 'Start')),
                    ),
                  ],
                ),
              ),
            );
            final matchName = nameCtrl.text.trim();
            final rawCfg = cfgCtrl.text.trim();
            nameCtrl.dispose();
            cfgCtrl.dispose();
            if (ok != true) return;
            final created = await widget.repository.createMatch(
              gameId: _game.id,
              name: matchName.isEmpty ? defaultMatchName : matchName,
              configJson: rawCfg.isEmpty ? '{}' : rawCfg,
            );
            await refresh();
            if (!mounted || _disposed) return;
            setState(() => _activeMatch = created);
            if (ctx.mounted) Navigator.of(ctx).pop();
            _loadHtml();
          }

          Future<void> editGameConfig() async {
            final ctrl = TextEditingController(text: _game.configJson);
            String? jsonError;
            final saved = await showDialog<bool>(
              context: ctx,
              builder: (dCtx) => StatefulBuilder(
                builder: (dCtx, setDlgState) => AlertDialog(
                  title: Text('Config · ${_game.title}'),
                  content: TextField(
                    controller: ctrl,
                    maxLines: 6,
                    style: NoklyrTheme.monoStyle(dCtx, fontSize: 11),
                    decoration: InputDecoration(
                      labelText: dCtx.tr(
                        'Config JSON du jeu',
                        'Game JSON Config',
                      ),
                      errorText: jsonError,
                    ),
                  ),
                  actions: [
                    OutlinedButton(
                      onPressed: () => Navigator.of(dCtx).pop(false),
                      child: Text(dCtx.l10n.actionCancel),
                    ),
                    FilledButton(
                      onPressed: () {
                        try {
                          final dec = jsonDecode(ctrl.text.trim());
                          if (dec is! Map) {
                            setDlgState(
                              () => jsonError = dCtx.tr(
                                'Objet JSON {...} attendu.',
                                'JSON object {...} expected.',
                              ),
                            );
                            return;
                          }
                          Navigator.of(dCtx).pop(true);
                        } catch (_) {
                          setDlgState(
                            () => jsonError = dCtx.tr(
                              'JSON invalide.',
                              'Invalid JSON.',
                            ),
                          );
                        }
                      },
                      child: Text(dCtx.l10n.actionSave),
                    ),
                  ],
                ),
              ),
            );
            final nextCfg = ctrl.text.trim();
            ctrl.dispose();
            if (saved != true || nextCfg.isEmpty) return;
            await widget.repository.updateConfig(_game.id, nextCfg);
            if (!_disposed && mounted) {
              setState(() => _game = _game.copyWith(configJson: nextCfg));
              _pushConfigToWebView(nextCfg);
            }
            if (ctx.mounted) setSheetState(() {});
          }

          return SizedBox(
            height: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoklyrSectionHeader(
                  title: ctx.tr(
                    'Parties (${_matches.length})',
                    'Matches (${_matches.length})',
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _openArtifactsSheet();
                      },
                      icon: const Icon(Icons.extension_outlined, size: 15),
                      label: Text('Assets (${_artifacts.length})'),
                    ),
                    OutlinedButton.icon(
                      onPressed: editGameConfig,
                      icon: const Icon(Icons.tune, size: 15),
                      label: const Text('Config'),
                    ),
                    FilledButton.icon(
                      onPressed: createNewMatch,
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(ctx.tr('Nouvelle', 'New')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _matches.isEmpty
                      ? Center(
                          child: Text(
                            ctx.tr(
                              'Aucune partie enregistrée.\nCréez plusieurs parties indépendantes pour reprendre chacune quand vous voulez.',
                              'No matches recorded.\nCreate multiple independent matches to resume any whenever you want.',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _matches.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final m = _matches[i];
                            final selected = _activeMatch?.id == m.id;
                            return NoklyrSurfaceCard(
                              elevated: selected,
                              onTap: () {
                                setState(() => _activeMatch = m);
                                Navigator.of(ctx).pop();
                                _loadHtml();
                              },
                              child: Row(
                                children: [
                                  Icon(
                                    selected
                                        ? Icons.play_circle_filled
                                        : Icons.sports_esports_outlined,
                                    size: 20,
                                    color: selected
                                        ? cs.primary
                                        : cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                m.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  color: cs.onSurface,
                                                ),
                                              ),
                                            ),
                                            NoklyrStatusPill(
                                              label: m.status == 'finished'
                                                  ? ctx.tr(
                                                      'TERMINÉE',
                                                      'FINISHED',
                                                    )
                                                  : m.status == 'archived'
                                                  ? ctx.tr(
                                                      'ARCHIVÉE',
                                                      'ARCHIVED',
                                                    )
                                                  : ctx.tr(
                                                      'EN COURS',
                                                      'IN PROGRESS',
                                                    ),
                                              tone: m.status == 'active'
                                                  ? NoklyrTone.success
                                                  : NoklyrTone.neutral,
                                            ),
                                          ],
                                        ),
                                        if (m.summary.trim().isNotEmpty ||
                                            m.score > 0) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            [
                                              if (m.score > 0) 'Score ${m.score}',
                                              if (m.summary.trim().isNotEmpty)
                                                m.summary.trim(),
                                            ].join(' · '),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: NoklyrTheme.monoStyle(
                                              ctx,
                                              fontSize: 10.5,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: ctx.tr(
                                      'Supprimer la partie',
                                      'Delete match',
                                    ),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                    ),
                                    onPressed: () async {
                                      await widget.repository.deleteMatch(m.id);
                                      await refresh();
                                      if (!mounted || _disposed) return;
                                      if (_activeMatch?.id == null &&
                                          selected) {
                                        _loadHtml();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _hudBody(
    BuildContext context,
    ColorScheme cs,
    NoklyrSemanticColors sem,
    List<AgentEndpoint> candidates,
    String aiPillLabel,
  ) {
    return SafeArea(
      top: _isFullscreen,
      bottom: !_isFullscreen,
      child: Stack(
        children: [
          Column(
            children: [
              if (!_isFullscreen)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border(bottom: BorderSide(color: sem.borderSubtle)),
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      NoklyrStatusPill(
                        label: 'SCORE $_currentScore',
                        tone: NoklyrTone.neutral,
                      ),
                      NoklyrStatusPill(
                        label: 'TOP ${_game.highScore}',
                        tone: _game.highScore > 0
                            ? NoklyrTone.success
                            : NoklyrTone.accent,
                        icon: Icons.emoji_events_outlined,
                        onTap: _game.highScore > 0
                            ? _confirmResetHighScore
                            : null,
                      ),
                      NoklyrStatusPill(
                        label: _compactMatchLabel(context),
                        tone: _activeMatch != null
                            ? NoklyrTone.accent
                            : NoklyrTone.neutral,
                        icon: Icons.layers_outlined,
                        onTap: _openMatchesSheet,
                      ),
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
              if (!_isFullscreen && _error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: NoklyrErrorBanner(
                    message: _error!,
                    onDismiss: () => setState(() => _error = null),
                  ),
                ),
              Expanded(
                child: WebViewWidget(
                  key: _webViewKey,
                  controller: _webCtrl,
                ),
              ),
            ],
          ),
          if (_isFullscreen)
            Positioned(
              top: _exitBtnTop,
              right: 10,
              child: GestureDetector(
                onVerticalDragUpdate: (d) {
                  setState(() {
                    _exitBtnTop = (_exitBtnTop + d.delta.dy).clamp(8.0, 320.0);
                  });
                },
                child: Tooltip(
                  message: context.tr(
                    'Quitter le plein écran',
                    'Exit fullscreen',
                  ),
                  child: Material(
                    color: cs.surface.withValues(alpha: 0.72),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: cs.outline.withValues(alpha: 0.8),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _setFullscreen(false),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fullscreen_exit,
                              size: 17,
                              color: cs.onSurface,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.tr('Quitter', 'Exit'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final candidates = _aiBridge.resolveCandidates();
    final primaryIsLocal =
        candidates.isNotEmpty &&
        candidates.first.kind == AgentBackendKind.localOnDevice;
    final aiPillLabel = _aiBridge.isLoading
        ? context.tr('IA active...', 'AI active...')
        : candidates.isEmpty
        ? context.tr('IA off', 'AI off')
        : '${primaryIsLocal ? context.tr('IA Local', 'Local AI') : context.tr('IA Distant', 'Remote AI')} · ${_aiBridge.remainingInSession}';

    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) {
          unawaited(_setFullscreen(false));
        }
      },
      // SafeArea-exempt: HUD de jeu superpose au canvas plein ecran
      child: Scaffold(
        appBar: _isFullscreen
            ? null
            : AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _game.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _game.createdBy,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    tooltip: context.tr('Plein écran', 'Fullscreen'),
                    onPressed: () => _setFullscreen(true),
                    icon: const Icon(Icons.fullscreen, size: 21),
                  ),
                  IconButton(
                    tooltip: context.tr('Multijoueur', 'Multiplayer'),
                    onPressed: () => GameNetSheet.show(
                      context,
                      session: _net,
                      game: _game,
                      playerName: _netPlayerName,
                      onPlayerNameChanged: _updateNetPlayerName,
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
                    tooltip: context.tr('Remix IA', 'AI Remix'),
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
                  PopupMenuButton<String>(
                    tooltip: context.tr("Plus d'options", 'More options'),
                    onSelected: (action) {
                      switch (action) {
                        case 'reload':
                          _loadHtml();
                        case 'matches':
                          _openMatchesSheet();
                        case 'assets':
                          _openArtifactsSheet();
                        case 'code':
                          _showCodeSheet();
                        case 'reset_score':
                          _confirmResetHighScore();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'reload',
                        child: Text(context.tr('Relancer', 'Reload')),
                      ),
                      PopupMenuItem(
                        value: 'matches',
                        child: Text(
                          context.tr('Parties & Config', 'Matches & Config'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'assets',
                        child: Text('Assets (${_artifacts.length})'),
                      ),
                      PopupMenuItem(
                        value: 'code',
                        child: Text(context.tr('Code HTML', 'HTML Code')),
                      ),
                      if (_game.highScore > 0)
                        PopupMenuItem(
                          value: 'reset_score',
                          child: Text(
                            context.tr(
                              'Réinitialiser le Top Score',
                              'Reset High Score',
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
        body: _hudBody(context, cs, sem, candidates, aiPillLabel),
      ),
    );
  }

  static String _formatBytes(BuildContext context, int bytes) {
    if (bytes < 1024) return context.tr('$bytes o', '$bytes B');
    if (bytes < 1024 * 1024) {
      return context.tr(
        '${(bytes / 1024).toStringAsFixed(1)} Ko',
        '${(bytes / 1024).toStringAsFixed(1)} KB',
      );
    }
    return context.tr(
      '${(bytes / (1024 * 1024)).toStringAsFixed(2)} Mo',
      '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB',
    );
  }

  Future<void> _openArtifactsSheet() async {
    _artifacts = await widget.repository.listArtifacts(_game.id);
    _globalArtifacts = await widget.repository.listGlobalArtifacts();
    if (!mounted || _disposed) return;

    await showNoklyrSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cs = Theme.of(ctx).colorScheme;
          final bundle = MiniGameArtifactBundler.bundle(
            _game.htmlCode,
            _artifacts,
            globalArtifacts: _globalArtifacts,
          );
          final totalArtifactBytes = _artifacts.fold<int>(
            0,
            (sum, a) => sum + a.sizeBytes,
          );
          final relayLabel = bundle.totalBytes <= 512 * 1024
              ? ctx.tr(
                  'Bundle ${_formatBytes(ctx, bundle.totalBytes)} · OK Relais',
                  'Bundle ${_formatBytes(ctx, bundle.totalBytes)} · Relay OK',
                )
              : (bundle.totalBytes <= 2 * 1024 * 1024
                    ? ctx.tr(
                        'Bundle ${_formatBytes(ctx, bundle.totalBytes)} · Relais v0.2+',
                        'Bundle ${_formatBytes(ctx, bundle.totalBytes)} · Relay v0.2+',
                      )
                    : 'Bundle ${_formatBytes(ctx, bundle.totalBytes)} · LAN/Hotspot');
          final relayTone = bundle.totalBytes <= 512 * 1024
              ? NoklyrTone.success
              : (bundle.totalBytes <= 2 * 1024 * 1024
                    ? NoklyrTone.warning
                    : NoklyrTone.danger);

          return SizedBox(
            height: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: NoklyrSectionHeader(
                        title:
                            'Assets (${_artifacts.length} · ${_formatBytes(ctx, totalArtifactBytes)})',
                      ),
                    ),
                    if (bundle.includedGlobalCount > 0) ...[
                      NoklyrStatusPill(
                        label: '+${bundle.includedGlobalCount} global',
                        tone: NoklyrTone.neutral,
                      ),
                      const SizedBox(width: 6),
                    ],
                    NoklyrStatusPill(label: relayLabel, tone: relayTone),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () async {
                        await Navigator.of(ctx).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => ArtifactsView(
                              repository: widget.repository.artifacts,
                              initialScope: ArtifactScope.global,
                            ),
                          ),
                        );
                        _globalArtifacts =
                            await widget.repository.listGlobalArtifacts();
                        if (!_disposed && mounted) _loadHtml();
                        if (ctx.mounted) setSheetState(() {});
                      },
                      child: Text(
                        ctx.tr('Globaux', 'Global'),
                        style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _artifacts.isEmpty
                      ? Center(
                          child: Text(
                            ctx.tr(
                              'Aucun artifact local pour ce jeu.\n'
                              'Demandez à votre assistant Agent de créer des sprites SVG, '
                              'niveaux JSON ou modules JS via noklyr_minigame_artifacts, '
                              'ou réutilisez un artifact global (artifact:@global/<nom>).',
                              'No local artifacts for this game.\n'
                              'Ask your Agent assistant to create SVG sprites, '
                              'JSON levels, or JS modules via noklyr_minigame_artifacts, '
                              'or reuse a global artifact (artifact:@global/<name>).',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _artifacts.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final a = _artifacts[i];
                            return NoklyrSurfaceCard(
                              onTap: () async {
                                await Navigator.of(ctx).push<bool>(
                                  MaterialPageRoute<bool>(
                                    builder: (_) => ArtifactViewerView(
                                      artifact: a,
                                      repository: widget.repository.artifacts,
                                    ),
                                  ),
                                );
                                final next = await widget.repository
                                    .listArtifacts(_game.id);
                                if (!_disposed && mounted) {
                                  setState(() => _artifacts = next);
                                  _loadHtml();
                                }
                                if (ctx.mounted) setSheetState(() {});
                              },
                              child: Row(
                                children: [
                                  const Icon(Icons.extension_outlined, size: 19),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          a.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${a.mimeType} · ${_formatBytes(ctx, a.sizeBytes)}',
                                          style: NoklyrTheme.monoStyle(
                                            ctx,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: ctx.tr(
                                      "Supprimer l'asset",
                                      'Delete asset',
                                    ),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                    ),
                                    onPressed: () async {
                                      await widget.repository.deleteArtifact(
                                        _game.id,
                                        a.name,
                                      );
                                      final next = await widget.repository
                                          .listArtifacts(_game.id);
                                      if (!_disposed && mounted) {
                                        setState(() => _artifacts = next);
                                        _loadHtml();
                                      }
                                      if (ctx.mounted) setSheetState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
