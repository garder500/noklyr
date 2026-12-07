import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/projects/widgets/project_editor_sections.dart';

/// Formulaire d'édition d'un projet : identité, exécution, accès, MCP,
/// catégories et règles personnalisées. Persiste via [ProjectStore].
class ProjectEditorView extends StatefulWidget {
  const ProjectEditorView({
    super.key,
    required this.store,
    required this.config,
    required this.nodesRepository,
    required this.storageRepository,
    required this.agentRepository,
  });

  final ProjectStore store;
  final ProjectConfig config;
  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;

  @override
  State<ProjectEditorView> createState() => _ProjectEditorViewState();
}

class _ProjectEditorViewState extends State<ProjectEditorView> {
  late final TextEditingController _name = TextEditingController(
    text: widget.config.name,
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.config.description ?? '',
  );
  late final TextEditingController _slug = TextEditingController(
    text: widget.config.slug,
  );
  late final TextEditingController _soul = TextEditingController(
    text: widget.config.soul ?? '',
  );
  late final Map<String, TextEditingController> _allowlist = {
    for (final entry in widget.config.mcpToolAllowlist.entries)
      entry.key: TextEditingController(text: entry.value.join(', ')),
  };

  late final Set<String> _ssh = {...widget.config.sshNodeIds};
  late final Set<String> _s3 = {...widget.config.s3ProfileIds};
  late final Set<String> _mcp = {...widget.config.mcpServerIds};
  late final List<CompanionScope> _companions = [
    ...widget.config.companionScopes,
  ];
  late final Map<ToolAccessCategory, ToolPolicy> _policies = {
    ...ProjectConfig.defaultCategoryPolicies,
    ...widget.config.categoryPolicies,
  };
  late final List<ToolRule> _rules = [...widget.config.rules];

  AgentExecutionMode? _executionMode;
  ToolCallingMode? _toolMode;
  bool _slugEdited = false;
  bool _dirty = false;
  bool _saving = false;
  bool _allowPop = false;
  String? _nameError;
  String? _slugError;

  List<SshNode> _nodes = const [];
  List<S3Profile> _profiles = const [];
  List<ExternalMcpServer> _servers = const [];

  @override
  void initState() {
    super.initState();
    _executionMode = widget.config.executionMode;
    _toolMode = widget.config.toolMode;
    _slugEdited = widget.config.slug != ProjectConfig.slugify(widget.config.name);
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    List<SshNode> nodes = const [];
    List<S3Profile> profiles = const [];
    List<ExternalMcpServer> servers = const [];
    try {
      nodes = await widget.nodesRepository.listNodes();
      profiles = await widget.storageRepository.listProfiles();
      servers = await widget.agentRepository.listExternalMcpServers();
    } catch (_) {
      // Les accès restent éditables à partir de la config existante.
    }
    if (!mounted) return;
    setState(() {
      _nodes = nodes;
      _profiles = profiles;
      _servers = servers;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _slug.dispose();
    _soul.dispose();
    for (final controller in _allowlist.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _touch() {
    if (!_dirty) setState(() => _dirty = true);
  }

  void _onNameChanged(String value) {
    if (!_slugEdited) _slug.text = ProjectConfig.slugify(value);
    if (_nameError != null) setState(() => _nameError = null);
    _touch();
  }

  void _onSlugChanged(String value) {
    _slugEdited = true;
    if (_slugError != null) setState(() => _slugError = null);
    _touch();
  }

  TextEditingController _allowlistController(String serverId) {
    return _allowlist.putIfAbsent(
      serverId,
      () => TextEditingController(
        text: (widget.config.mcpToolAllowlist[serverId] ?? const []).join(', '),
      ),
    );
  }

  static List<String> _csv(String raw) => raw
      .split(',')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toList(growable: false);

  ProjectConfig _buildConfig() {
    final name = _name.text.trim();
    final description = _description.text.trim();
    final soul = _soul.text.trim();
    return ProjectConfig(
      projectId: widget.config.projectId,
      slug: _slug.text.trim(),
      name: name,
      description: description.isEmpty ? null : description,
      soul: soul.isEmpty ? null : soul,
      executionMode: _executionMode,
      toolMode: _toolMode,
      sshNodeIds: _ssh.toList(growable: false),
      s3ProfileIds: _s3.toList(growable: false),
      companionScopes: [
        for (final scope in _companions)
          if (scope.peerId.trim().isNotEmpty) scope,
      ],
      mcpServerIds: _mcp.toList(growable: false),
      mcpToolAllowlist: {
        for (final id in _mcp)
          id: _csv(_allowlist[id]?.text ?? ''),
      },
      categoryPolicies: _policies,
      rules: List.of(_rules),
      updatedAt: DateTime.now(),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final slug = _slug.text.trim();
    final nameError = name.isEmpty ? 'Le nom est obligatoire.' : null;
    final slugError = RegExp(r'^[a-z0-9-]+$').hasMatch(slug)
        ? null
        : 'Slug invalide : minuscules, chiffres et tirets uniquement.';
    if (nameError != null || slugError != null) {
      setState(() {
        _nameError = nameError;
        _slugError = slugError;
      });
      return;
    }
    setState(() => _saving = true);
    try {
      // L'identité fait foi dans ProjectsTable : sans renommage Cockpit, le
      // nom saisi serait écrasé à la prochaine lecture du projet.
      if (name != widget.config.name) {
        await widget.store.cockpitRepository.renameProject(
          widget.config.projectId,
          name,
        );
      }
      await widget.store.saveProject(_buildConfig());
      if (!mounted) return;
      setState(() {
        _dirty = false;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Projet enregistré.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Enregistrement impossible : $e')),
      );
    }
  }

  Future<void> _requestClose() async {
    if (!_dirty) {
      _leave(changed: false);
      return;
    }
    final leave = await showNoklyrDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modifications non enregistrées'),
        content: const Text(
          'Ce projet a des modifications non enregistrées. '
          'Quitter maintenant les abandonnera.',
        ),
        actions: [
          TextButton(
            key: const Key('project-editor-stay'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Rester'),
          ),
          FilledButton(
            key: const Key('project-editor-discard'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Quitter sans enregistrer'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) _leave(changed: false);
  }

  void _leave({required bool changed}) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(changed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return PopScope(
      canPop: _allowPop || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_name.text.trim().isEmpty ? 'Projet' : _name.text.trim()),
          actions: [
            if (_dirty)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: NoklyrStatusPill(
                  label: 'Modifié',
                  tone: NoklyrTone.warning,
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                  children: [
                    ProjectIdentitySection(
                      nameController: _name,
                      descriptionController: _description,
                      slugController: _slug,
                      soulController: _soul,
                      nameError: _nameError,
                      slugError: _slugError,
                      onNameChanged: _onNameChanged,
                      onSlugChanged: _onSlugChanged,
                      onChanged: _touch,
                    ),
                    ProjectExecutionSection(
                      executionMode: _executionMode,
                      toolMode: _toolMode,
                      onExecutionModeChanged: (mode) {
                        setState(() => _executionMode = mode);
                        _touch();
                      },
                      onToolModeChanged: (mode) {
                        setState(() => _toolMode = mode);
                        _touch();
                      },
                    ),
                    ProjectAccessSection(
                      nodes: _nodes,
                      profiles: _profiles,
                      selectedNodeIds: _ssh,
                      selectedProfileIds: _s3,
                      companions: _companions,
                      onToggleNode: (id) {
                        setState(() {
                          _ssh.contains(id) ? _ssh.remove(id) : _ssh.add(id);
                        });
                        _touch();
                      },
                      onToggleProfile: (id) {
                        setState(() {
                          _s3.contains(id) ? _s3.remove(id) : _s3.add(id);
                        });
                        _touch();
                      },
                      onCompanionChanged: (index, scope) {
                        setState(() => _companions[index] = scope);
                        _touch();
                      },
                      onAddCompanion: () {
                        setState(() {
                          _companions.add(
                            const CompanionScope(peerId: '', project: ''),
                          );
                        });
                        _touch();
                      },
                      onRemoveCompanion: (index) {
                        setState(() => _companions.removeAt(index));
                        _touch();
                      },
                    ),
                    ProjectMcpSection(
                      servers: _servers,
                      selectedIds: _mcp,
                      allowlistControllers: _allowlist,
                      onToggle: (id) {
                        setState(() {
                          if (_mcp.contains(id)) {
                            _mcp.remove(id);
                          } else {
                            _mcp.add(id);
                            _allowlistController(id);
                          }
                        });
                        _touch();
                      },
                      onAllowlistChanged: (id) => _touch(),
                    ),
                    ProjectCategoriesSection(
                      policies: _policies,
                      onPolicyChanged: (category, policy) {
                        setState(() => _policies[category] = policy);
                        _touch();
                      },
                    ),
                    ProjectRulesEditor(
                      rules: _rules,
                      projectId: widget.config.projectId,
                      onAdd: (rule) {
                        setState(() => _rules.add(rule));
                        _touch();
                      },
                      onRemove: (id) {
                        setState(() => _rules.removeWhere((rule) => rule.id == id));
                        _touch();
                      },
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border(top: BorderSide(color: cs.outline)),
                ),
                child: Row(
                  children: [
                    if (_dirty)
                      Text(
                        'Modifié',
                        style: NoklyrTheme.monoStyle(
                          context,
                          fontSize: 10.5,
                        ).copyWith(color: sem.warning),
                      ),
                    const Spacer(),
                    FilledButton.icon(
                      key: const Key('project-editor-save'),
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined, size: 16),
                      label: const Text('Enregistrer'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
