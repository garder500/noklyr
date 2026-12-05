import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/minigames/mini_game_generator_service.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/minitools/views/mini_game_player_view.dart';

/// AI-Generated Mini-Games & Interactive Mini-Apps Arcade inside Mini-Tools.
class MiniGamesView extends StatefulWidget {
  const MiniGamesView({
    super.key,
    required this.repository,
    required this.agentViewModel,
    this.nodesRepository,
  });

  final MiniGamesRepository repository;
  final AgentViewModel agentViewModel;
  final NodesRepository? nodesRepository;

  @override
  State<MiniGamesView> createState() => _MiniGamesViewState();
}

class _MiniGamesViewState extends State<MiniGamesView> {
  static const _quickIdeas = [
    (
      'Donjon IA',
      'game',
      'RPG narratif mobile portrait au tour par tour utilisant window.GameAI.askJson pour générer salles, monstres et choix avec score d’or & fallback hors-ligne',
    ),
    (
      'Quiz Adaptatif IA',
      'game',
      'Quiz dynamique utilisant window.GameAI.askJson pour générer des questions adaptées au niveau du joueur avec combo score & Top Score persistant',
    ),
    (
      'Flappy Obsidian',
      'game',
      'Arcade minimaliste tactile avec physique fluide tap-to-fly et obstacles dynamiques',
    ),
    (
      'Breakout Tactile',
      'game',
      'Casse-briques portrait contrôlé au glisser du doigt avec combos et bonus',
    ),
    (
      'Pomodoro Focus',
      'app',
      'Minuteur Pomodoro 25/5 tactile avec compteur de sessions et son WebAudio léger',
    ),
  ];

  final _generatorService = MiniGameGeneratorService();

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
            'Configurez d’abord un assistant IA (Local Gemma/Qwen ou Distant) dans l’onglet Agent.',
      );
      return;
    }

    final titleCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    String category = 'game';

    final confirmed = await showNoklyrSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Générer avec ${ep.label}',
                style: Theme.of(ctx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Format mobile-first, API window.GameAI & Top Score persistant inclus.',
                style: Theme.of(ctx)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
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
                  ButtonSegment(value: 'game', label: Text('Mini-Jeu')),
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
                  labelText: 'Titre',
                  hintText: 'Donjon IA / Quiz / Breakout',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: promptCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Décrivez le jeu ou mini-app',
                  hintText: 'Règles, contrôles tactiles, difficulté, usage IA...',
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  if (promptCtrl.text.trim().isEmpty) return;
                  Navigator.of(ctx).pop(true);
                },
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: const Text('Générer & Lancer'),
              ),
            ],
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
      final outcome = await _generatorService.generateGame(
        endpoint: ep,
        title: title,
        description: prompt,
        category: category,
      );

      final created = await widget.repository.createGame(
        title: title.isEmpty ? 'AI ${category == 'app' ? 'App' : 'Game'}' : title,
        description: prompt,
        category: category,
        htmlCode: outcome.htmlCode,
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
          nodesRepository: widget.nodesRepository,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);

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
              label: Text(_generating ? 'Génération...' : '+ Générer'),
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
                    NoklyrSurfaceCard(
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
                              'Génération mobile-first avec Top Score & GameAI en cours...',
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final g in _games) ...[
                    NoklyrSurfaceCard(
                      onTap: () => _playGame(g),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: sem.surfaceElevated,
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
                                    const SizedBox(width: 8),
                                    NoklyrStatusPill(
                                      label: g.category == 'app'
                                          ? 'APP'
                                          : 'TOP ${g.highScore}',
                                      tone: g.highScore > 0
                                          ? NoklyrTone.success
                                          : NoklyrTone.neutral,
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
                                  'par ${g.createdBy}',
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Supprimer',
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
                    const SizedBox(height: 10),
                  ],
                ],
              ),
      ),
    );
  }
}
