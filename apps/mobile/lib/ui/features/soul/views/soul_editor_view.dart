import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/runtime_context_builder.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// 3-level SOUL cascade editor:
/// 1. Global `/SOUL.md`
/// 2. Active Project `/projects/<slug>/SOUL.md`
/// 3. Assembled cascade preview + token budget
class SoulEditorView extends StatefulWidget {
  const SoulEditorView({
    super.key,
    required this.soulService,
    this.skillsService,
    this.cockpitRepository,
    this.agentViewModel,
    this.runtimeContextBuilder,
    this.initialProjectId,
  });

  final SoulService soulService;
  final SkillsService? skillsService;
  final CockpitRepository? cockpitRepository;
  final AgentViewModel? agentViewModel;
  final RuntimeContextBuilder? runtimeContextBuilder;
  final String? initialProjectId;

  @override
  State<SoulEditorView> createState() => _SoulEditorViewState();
}

class _SoulEditorViewState extends State<SoulEditorView> {
  final _globalCtrl = TextEditingController();
  final _projectCtrl = TextEditingController();

  int _tab = 0; // 0 = Global, 1 = Projet, 2 = Aperçu
  bool _loading = true;
  bool _saving = false;
  bool _globalDirty = false;
  bool _projectDirty = false;
  String? _statusMessage;

  List<NoklyrProject> _projects = const [];
  NoklyrProject? _selectedProject;
  AssembledSoul? _assembled;

  @override
  void initState() {
    super.initState();
    _load(showSpinner: false);
  }

  @override
  void dispose() {
    _globalCtrl.dispose();
    _projectCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner && mounted) setState(() => _loading = true);
    try {
      final global = await widget.soulService.readGlobalSoul();
      final repo =
          widget.cockpitRepository ?? widget.soulService.cockpitRepository;
      final projects = repo != null
          ? await repo.listProjects()
          : <NoklyrProject>[];

      NoklyrProject? selected;
      final preferredId = widget.initialProjectId ??
          widget.agentViewModel?.selectedEndpoint?.projectId;
      if (preferredId != null && projects.isNotEmpty) {
        selected = projects.where((p) => p.id == preferredId).firstOrNull;
      }
      selected ??= projects.firstOrNull;

      final projectSoul = selected != null
          ? await widget.soulService.readProjectSoul(selected)
          : '';

      _globalCtrl.text = global;
      _projectCtrl.text = projectSoul;

      final assembled = await _buildAssembled(selected);

      if (!mounted) return;
      setState(() {
        _projects = projects;
        _selectedProject = selected;
        _assembled = assembled;
        _globalDirty = false;
        _projectDirty = false;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMessage = 'Erreur chargement : $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<AssembledSoul> _buildAssembled(NoklyrProject? project) async {
    final ep = widget.agentViewModel?.selectedEndpoint;
    final skillsIndex = await widget.skillsService?.buildPromptIndex();
    final runtime = (ep != null && widget.runtimeContextBuilder != null)
        ? await widget.runtimeContextBuilder!.build(ep)
        : null;
    return widget.soulService.assemble(
      endpoint: ep,
      project: project,
      skillsIndex: skillsIndex,
      runtimeContext: runtime,
    );
  }

  Future<void> _selectProject(NoklyrProject? project) async {
    final content = project != null
        ? await widget.soulService.readProjectSoul(project)
        : '';
    _projectCtrl.text = content;
    final assembled = await _buildAssembled(project);
    if (!mounted) return;
    setState(() {
      _selectedProject = project;
      _projectDirty = false;
      _assembled = assembled;
      _statusMessage = null;
    });
  }

  Future<void> _saveCurrent() async {
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      if (_tab == 0 || _globalDirty) {
        await widget.soulService.writeGlobalSoul(_globalCtrl.text);
        _globalDirty = false;
      }
      if ((_tab == 1 || _projectDirty) && _selectedProject != null) {
        await widget.soulService.writeProjectSoul(
          _selectedProject!,
          _projectCtrl.text,
        );
        _projectDirty = false;
      }
      final assembled = await _buildAssembled(_selectedProject);
      if (!mounted) return;
      setState(() {
        _assembled = assembled;
        _statusMessage = 'SOUL enregistré dans le workspace.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetGlobal() async {
    setState(() => _saving = true);
    await widget.soulService.resetGlobalSoul();
    final fresh = await widget.soulService.readGlobalSoul();
    _globalCtrl.text = fresh;
    final assembled = await _buildAssembled(_selectedProject);
    if (!mounted) return;
    setState(() {
      _globalDirty = false;
      _assembled = assembled;
      _saving = false;
      _statusMessage = 'SOUL global réinitialisé.';
    });
  }

  Future<void> _clearProjectSoul() async {
    final proj = _selectedProject;
    if (proj == null) return;
    setState(() => _saving = true);
    await widget.soulService.clearProjectSoul(proj);
    _projectCtrl.clear();
    final assembled = await _buildAssembled(proj);
    if (!mounted) return;
    setState(() {
      _projectDirty = false;
      _assembled = assembled;
      _saving = false;
      _statusMessage = 'SOUL du projet "${proj.name}" effacé.';
    });
  }

  Future<void> _applyPreset(SoulPreset preset) async {
    _globalCtrl.text = preset.content;
    setState(() {
      _globalDirty = true;
      _statusMessage = 'Preset « ${preset.name} » chargé (non encore enregistré).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDirty = _tab == 0 ? _globalDirty : _projectDirty;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SOUL & Instructions',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            IconButton(
              icon: Icon(
                Icons.save_outlined,
                color: isDirty ? cs.primary : null,
              ),
              tooltip: 'Enregistrer',
              onPressed: _tab == 2 ? null : _saveCurrent,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Global')),
                      ButtonSegment(value: 1, label: Text('Projet')),
                      ButtonSegment(value: 2, label: Text('Aperçu')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (set) async {
                      final next = set.first;
                      if (next == 2) {
                        final assembled = await _buildAssembled(_selectedProject);
                        if (!mounted) return;
                        setState(() {
                          _tab = next;
                          _assembled = assembled;
                        });
                      } else {
                        setState(() => _tab = next);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  if (_statusMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoklyrStatusPill(
                        label: _statusMessage!,
                        tone: NoklyrTone.success,
                      ),
                    ),
                  if (_tab == 0) _buildGlobalTab(context, cs),
                  if (_tab == 1) _buildProjectTab(context, cs),
                  if (_tab == 2) _buildPreviewTab(context, cs),
                ],
              ),
      ),
    );
  }

  Widget _buildGlobalTab(BuildContext context, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '/SOUL.md',
              style: NoklyrTheme.monoStyle(context, fontSize: 12),
            ),
            if (_globalDirty)
              const NoklyrStatusPill(
                label: 'Modifié',
                tone: NoklyrTone.warning,
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Presets rapides',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final preset in SoulService.presets)
              ActionChip(
                label: Text(preset.name),
                tooltip: preset.description,
                visualDensity: VisualDensity.compact,
                onPressed: () => _applyPreset(preset),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _globalCtrl,
          maxLines: 14,
          minLines: 10,
          onChanged: (_) {
            if (!_globalDirty) setState(() => _globalDirty = true);
          },
          style: NoklyrTheme.monoStyle(context, fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Contenu Markdown de /SOUL.md',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _saving ? null : _saveCurrent,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text('Enregistrer /SOUL.md'),
            ),
            OutlinedButton.icon(
              onPressed: _saving ? null : _resetGlobal,
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Réinitialiser'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProjectTab(BuildContext context, ColorScheme cs) {
    if (_projects.isEmpty) {
      return NoklyrSurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Text(
          'Aucun projet Cockpit créé pour le moment. Créez un projet ou écrivez directement dans `/projects/<nom>/SOUL.md`.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    final selected = _selectedProject;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: selected?.id,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Projet cible',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final p in _projects)
              DropdownMenuItem(
                value: p.id,
                child: Text(
                  p.name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (id) {
            final next = _projects.where((p) => p.id == id).firstOrNull;
            if (next != null) _selectProject(next);
          },
        ),
        const SizedBox(height: 8),
        if (selected != null)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                widget.soulService.projectSoulPath(selected),
                style: NoklyrTheme.monoStyle(context, fontSize: 11),
              ),
              if (_projectDirty)
                const NoklyrStatusPill(
                  label: 'Modifié',
                  tone: NoklyrTone.warning,
                ),
            ],
          ),
        const SizedBox(height: 10),
        TextField(
          controller: _projectCtrl,
          maxLines: 12,
          minLines: 8,
          onChanged: (_) {
            if (!_projectDirty) setState(() => _projectDirty = true);
          },
          style: NoklyrTheme.monoStyle(context, fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Instructions spécifiques au projet (Markdown)',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _saving ? null : _saveCurrent,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text('Enregistrer projet'),
            ),
            OutlinedButton.icon(
              onPressed: _saving ? null : _clearProjectSoul,
              icon: const Icon(Icons.delete_outline, size: 16),
              label: const Text('Effacer SOUL projet'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewTab(BuildContext context, ColorScheme cs) {
    final assembled = _assembled;
    if (assembled == null) {
      return const Center(child: Text('Aperçu indisponible'));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            NoklyrStatusPill(
              label: '~${assembled.estimatedTokens} tokens',
              tone: NoklyrTone.accent,
            ),
            NoklyrStatusPill(
              label: assembled.globalSoul.isNotEmpty
                  ? 'Global: actif'
                  : 'Global: vide',
              tone: assembled.globalSoul.isNotEmpty
                  ? NoklyrTone.success
                  : NoklyrTone.neutral,
            ),
            NoklyrStatusPill(
              label: assembled.projectSoul.isNotEmpty
                  ? 'Projet (${assembled.projectName}): actif'
                  : 'Projet: aucun',
              tone: assembled.projectSoul.isNotEmpty
                  ? NoklyrTone.success
                  : NoklyrTone.neutral,
            ),
            NoklyrStatusPill(
              label: assembled.assistantPrompt.isNotEmpty
                  ? 'Assistant: actif'
                  : 'Assistant: aucun',
              tone: assembled.assistantPrompt.isNotEmpty
                  ? NoklyrTone.success
                  : NoklyrTone.neutral,
            ),
          ],
        ),
        const SizedBox(height: 10),
        NoklyrSurfaceCard(
          padding: const EdgeInsets.all(12),
          child: SelectableText(
            assembled.combinedPrompt.isEmpty
                ? '(Aucune instruction configurée)'
                : assembled.combinedPrompt,
            style: NoklyrTheme.monoStyle(context, fontSize: 11.5),
          ),
        ),
      ],
    );
  }
}
