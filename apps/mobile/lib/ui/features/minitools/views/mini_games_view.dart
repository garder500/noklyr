import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/minitools/views/mini_game_player_view.dart';

/// AI-Generated Mini-Games & Interactive Mini-Apps Arcade inside Mini-Tools.
class MiniGamesView extends StatefulWidget {
  const MiniGamesView({
    super.key,
    required this.repository,
    required this.agentViewModel,
  });

  final MiniGamesRepository repository;
  final AgentViewModel agentViewModel;

  @override
  State<MiniGamesView> createState() => _MiniGamesViewState();
}

class _MiniGamesViewState extends State<MiniGamesView> {
  static const _quickIdeas = [
    ('Flappy Obsidian', 'game', 'Minimalist monochrome Flappy Bird with tap-to-flap physics and pipes'),
    ('Breakout', 'game', 'Touch paddle brick-breaker arcade game with combos'),
    ('Memory Grid', 'game', 'Pattern memory game with increasing sequence length'),
    ('Pomodoro Focus', 'app', 'Minimalist 25/5 Pomodoro timer with WebAudio chime and session counter'),
  ];

  List<MiniGame> _games = const [];
  bool _loading = true;
  bool _generating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await widget.repository.ensureStarterGames();
    final list = await widget.repository.listGames();
    if (mounted) {
      setState(() {
        _games = list;
        _loading = false;
      });
    }
  }

  Future<void> _openGenerateSheet() async {
    final ep = widget.agentViewModel.selectedEndpoint;
    if (ep == null) {
      setState(
        () => _error =
            'Configure an AI assistant (Local Qwen/Gemma or DeepSeek/Anthropic) in the Agent tab first.',
      );
      return;
    }

    final titleCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    String category = 'game';

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Generate with ${ep.label}',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _quickIdeas.map((idea) {
                      return ActionChip(
                        label: Text(
                          idea.$1,
                          style: NoklyrTheme.monoStyle(ctx, fontSize: 10.5)
                              .copyWith(color: Theme.of(ctx).colorScheme.onSurface),
                        ),
                        onPressed: () => setModalState(() {
                          titleCtrl.text = idea.$1;
                          category = idea.$2;
                          promptCtrl.text = idea.$3;
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'game', label: Text('Mini-Game')),
                      ButtonSegment(value: 'app', label: Text('Mini-App')),
                    ],
                    selected: {category},
                    onSelectionChanged: (v) =>
                        setModalState(() => category = v.first),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Title',
                      hintText: 'Neon Pong / Pomodoro / Sudoku',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: promptCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Describe the game or mini-app',
                      hintText: 'Rules, touch controls, sound effects, difficulty...',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () {
                      if (promptCtrl.text.trim().isEmpty) return;
                      Navigator.of(ctx).pop(true);
                    },
                    icon: const Icon(Icons.auto_awesome, size: 16),
                    label: const Text('Generate & Launch'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final title = titleCtrl.text.trim();
    final prompt = promptCtrl.text.trim();
    titleCtrl.dispose();
    promptCtrl.dispose();

    if (confirmed != true || prompt.isEmpty) return;

    setState(() {
      _generating = true;
      _error = null;
    });

    try {
      final client = AgentClientService();
      final msg = AgentMessage(
        id: 'gen_${DateTime.now().microsecondsSinceEpoch}',
        endpointId: ep.id,
        conversationId: 'minigame_gen',
        role: AgentMessageRole.user,
        content:
            'Create a complete, polished, self-contained single-file HTML5 mobile ${category == 'app' ? 'mini-app' : 'mini-game'} for Noklyr.\n'
            'Requirements:\n'
            '- Obsidian dark monochrome aesthetic (#0B0B0D background, #121215 surface, #232329 borders, #F4F4F6 text, #4ADE80 green accent)\n'
            '- Responsive mobile viewport, zero external CDN dependencies (100% offline)\n'
            '- Smooth touch/tap/swipe controls (touch-action: none on canvas)\n'
            '- Call `window.NoklyrGame?.saveScore(score)` whenever score increases, `window.NoklyrGame?.haptic()` on impacts, and read `window.NOKLYR_HIGH_SCORE || 0`.\n'
            '- Output ONLY the raw HTML document starting with <!doctype html>, no explanation.\n\n'
            'TITLE: ${title.isEmpty ? 'Custom $category' : title}\n'
            'DESCRIPTION: $prompt',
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

      final html = MiniGamePlayerView.extractHtmlFromLlmOutput(buf.toString());
      if (html == null) {
        throw Exception('AI response did not contain a valid HTML5 document.');
      }

      final created = await widget.repository.createGame(
        title: title.isEmpty ? 'AI ${category == 'app' ? 'App' : 'Game'}' : title,
        description: prompt,
        category: category,
        htmlCode: html,
        createdBy: ep.label,
      );
      await _load();
      if (!mounted) return;
      setState(() => _generating = false);
      await _playGame(created);
    } catch (e) {
      if (mounted) {
        setState(() {
          _generating = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _playGame(MiniGame game) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MiniGamePlayerView(
          game: game,
          repository: widget.repository,
          agentViewModel: widget.agentViewModel,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mini-Games & Apps'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _generating ? null : _openGenerateSheet,
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
              ),
              icon: _generating
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome, size: 15),
              label: Text(_generating ? 'Building...' : '+ Generate'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
                children: [
                  if (_error != null) ...[
                    NoklyrErrorBanner(
                      message: _error!,
                      onDismiss: () => setState(() => _error = null),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_generating) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: cs.outline),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Generating self-contained HTML5 game with your AI...',
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  for (final g in _games)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _playGame(g),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: cs.outline),
                                ),
                                child: Icon(
                                  g.category == 'app'
                                      ? Icons.widgets_outlined
                                      : Icons.sports_esports_outlined,
                                  size: 20,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            g.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: cs.onSurface,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cs.surfaceContainerHighest,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            border:
                                                Border.all(color: cs.outline),
                                          ),
                                          child: Text(
                                            g.highScore > 0
                                                ? 'BEST ${g.highScore}'
                                                : g.category.toUpperCase(),
                                            style: NoklyrTheme.monoStyle(
                                              context,
                                              fontSize: 9.5,
                                            ).copyWith(
                                              color: g.highScore > 0
                                                  ? const Color(0xFF4ADE80)
                                                  : cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      g.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'by ${g.createdBy}',
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                ),
                                onPressed: () async {
                                  await widget.repository.deleteGame(g.id);
                                  await _load();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
