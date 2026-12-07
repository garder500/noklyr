import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_peer.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/projects/widgets/project_editor_sections.dart';

/// Formulaire d'édition d'un projet : identité, exécution, accès, MCP,
/// outils natifs, catégories et règles personnalisées. Persiste via [ProjectStore].
class ProjectEditorView extends StatefulWidget {
  const ProjectEditorView({
    super.key,
    required this.store,
    required this.config,
    required this.nodesRepository,
    required this.storageRepository,
    required this.agentRepository,
    this.isNew = false,
    this.companionStore,
    this.onDiscoverMcpTools,
  });

  final ProjectStore store;
  final ProjectConfig config;
  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;
  final bool isNew;
  final CompanionStore? companionStore;
  final Future<List<Map<String, dynamic>>> Function(ExternalMcpServer server)?
  onDiscoverMcpTools;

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

  late final Map<String, Set<String>> _allowlist = {
    for (final entry in widget.config.mcpToolAllowlist.entries)
      entry.key: Set.of(entry.value),
  };

  late final Set<String> _ssh = {...widget.config.sshNodeIds};
  late final Set<String> _s3 = {...widget.config.s3ProfileIds};
  late final Set<String> _mcp = {...widget.config.mcpServerIds};
  late final Set<NativeToolGroup> _disabledNativeGroups = {
    ...widget.config.disabledNativeToolGroups,
  };
  late final List<CompanionScope> _companions = [
    ...widget.config.companionScopes,
  ];
  late final Map<ToolAccessCategory, ToolPolicy> _policies = {
    ...ProjectConfig.defaultCategoryPolicies,
    ...widget.config.categoryPolicies,
  };
  late final List<ToolRule> _rules = [...widget.config.rules];

  String? _persistedProjectId;
  late String _savedName;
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
  List<CompanionPeer> _pairedPeers = const [];
  final Set<String> _discoveringServers = <String>{};

  @override
  void initState() {
    super.initState();
    _persistedProjectId = (widget.isNew || widget.config.projectId.isEmpty)
        ? null
        : widget.config.projectId;
    _savedName = widget.config.name;
    _executionMode = widget.config.executionMode;
    _toolMode = widget.config.toolMode;
    _slugEdited = widget.config.slug != ProjectConfig.slugify(widget.config.name);
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    List<SshNode> nodes = const [];
    List<S3Profile> profiles = const [];
    List<ExternalMcpServer> servers = const [];
    List<CompanionPeer> peers = const [];
    try {
      nodes = await widget.nodesRepository.listNodes();
      profiles = await widget.storageRepository.listProfiles();
      servers = await widget.agentRepository.listExternalMcpServers();
      final cStore =
          widget.companionStore ??
          CompanionStore(agentRepository: widget.agentRepository);
      peers = await cStore.peers();
    } catch (_) {
      // Les accès restent éditables à partir de la config existante.
    }
    if (!mounted) return;
    setState(() {
      _nodes = nodes;
      _profiles = profiles;
      _servers = servers;
      _pairedPeers = peers;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _slug.dispose();
    _soul.dispose();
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

  ProjectConfig _buildConfig(String projectId) {
    final name = _name.text.trim();
    final description = _description.text.trim();
    final soul = _soul.text.trim();
    return ProjectConfig(
      projectId: projectId,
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
          id: (_allowlist[id] ?? const <String>{}).toList(growable: false)
            ..sort(),
      },
      categoryPolicies: _policies,
      rules: List.of(_rules),
      disabledNativeToolGroups: Set.of(_disabledNativeGroups),
      updatedAt: DateTime.now(),
    );
  }

  Future<void> _discoverTools(ExternalMcpServer server) async {
    if (_discoveringServers.contains(server.id)) return;
    setState(() => _discoveringServers.add(server.id));
    try {
      final tools = await (widget.onDiscoverMcpTools != null
          ? widget.onDiscoverMcpTools!(server)
          : ExternalMcpClient().discoverTools(server));
      final updated = server.copyWith(
        cachedToolsJson: jsonEncode(tools),
        lastSyncedAt: DateTime.now(),
      );
      await widget.agentRepository.updateExternalMcpServer(updated);
      final refreshed = await widget.agentRepository.listExternalMcpServers();
      if (!mounted) return;
      setState(() {
        _servers = refreshed;
        _discoveringServers.remove(server.id);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _discoveringServers.remove(server.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Découverte MCP impossible : $e',
              'MCP discovery failed: $e',
            ),
          ),
        ),
      );
    }
  }

  List<String> _ruleSuggestions() {
    final suggestions = <String>{...kKnownToolRuleSuggestions};
    for (final server in _servers) {
      if (!_mcp.contains(server.id)) continue;
      final prefix = server.label.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]+'),
        '_',
      );
      suggestions.add('mcp__${prefix}__');
      try {
        final raw = jsonDecode(server.cachedToolsJson);
        if (raw is List) {
          for (final item in raw.whereType<Map>()) {
            final name = item['name']?.toString().trim() ?? '';
            if (name.isNotEmpty) suggestions.add('mcp__${prefix}__$name');
          }
        }
      } catch (_) {}
    }
    return suggestions.toList(growable: false);
  }

  void _togglePeer(CompanionPeer peer) {
    setState(() {
      final existingIndex = _companions.indexWhere((c) => c.peerId == peer.id);
      if (existingIndex != -1) {
        _companions.removeAt(existingIndex);
      } else {
        _companions.add(
          CompanionScope(peerId: peer.id, project: _slug.text.trim()),
        );
      }
    });
    _touch();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final slug = _slug.text.trim();
    final desc = _description.text.trim();
    final nameError = name.isEmpty
        ? context.tr('Le nom est obligatoire.', 'Name is required.')
        : null;
    final slugError = RegExp(r'^[a-z0-9-]+$').hasMatch(slug)
        ? null
        : context.tr(
            'Slug invalide : minuscules, chiffres et tirets uniquement.',
            'Invalid slug: lowercase letters, digits, and hyphens only.',
          );
    if (nameError != null || slugError != null) {
      setState(() {
        _nameError = nameError;
        _slugError = slugError;
      });
      return;
    }
    setState(() => _saving = true);
    try {
      var projectId = _persistedProjectId;
      if (projectId == null) {
        final created = await widget.store.cockpitRepository.createProject(
          name: name,
          description: desc.isEmpty ? null : desc,
        );
        projectId = created.id;
        _persistedProjectId = projectId;
        _savedName = name;
      } else if (name != _savedName) {
        // L'identité fait foi dans ProjectsTable : sans renommage Cockpit, le
        // nom saisi serait écrasé à la prochaine lecture du projet.
        await widget.store.cockpitRepository.renameProject(projectId, name);
        _savedName = name;
      }
      await widget.store.saveProject(_buildConfig(projectId));
      if (!mounted) return;
      setState(() {
        _dirty = false;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Projet enregistré.', 'Project saved.'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Enregistrement impossible : $e', 'Unable to save: $e'),
          ),
        ),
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
        title: Text(
          ctx.tr('Modifications non enregistrées', 'Unsaved changes'),
        ),
        content: Text(
          ctx.tr(
            'Ce projet a des modifications non enregistrées. '
            'Quitter maintenant les abandonnera.',
            'This project has unsaved changes. Leaving now will discard them.',
          ),
        ),
        actions: [
          TextButton(
            key: const Key('project-editor-stay'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionStay),
          ),
          FilledButton(
            key: const Key('project-editor-discard'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionDiscard),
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
    return PopScope(
      canPop: _allowPop || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _name.text.trim().isEmpty
                ? context.tr('Projet', 'Project')
                : _name.text.trim(),
          ),
          actions: [
            if (_dirty)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: NoklyrStatusPill(
                  label: context.l10n.statusModified,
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
                      pairedPeers: _pairedPeers,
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
                      onTogglePeer: _togglePeer,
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
                      selectedToolsByServer: _allowlist,
                      discoveringServerIds: _discoveringServers,
                      onToggle: (id) {
                        setState(() {
                          if (_mcp.contains(id)) {
                            _mcp.remove(id);
                          } else {
                            _mcp.add(id);
                            _allowlist.putIfAbsent(id, () => <String>{});
                          }
                        });
                        _touch();
                      },
                      onSelectedToolsChanged: (serverId, nextTools) {
                        setState(() => _allowlist[serverId] = nextTools);
                        _touch();
                      },
                      onDiscoverTools: _discoverTools,
                    ),
                    ProjectNativeToolsSection(
                      disabledGroups: _disabledNativeGroups,
                      onToggleGroup: (group, enabled) {
                        setState(() {
                          if (enabled) {
                            _disabledNativeGroups.remove(group);
                          } else {
                            _disabledNativeGroups.add(group);
                          }
                        });
                        _touch();
                      },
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
                      projectId:
                          _persistedProjectId ?? widget.config.projectId,
                      suggestions: _ruleSuggestions(),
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
                      label: Text(context.l10n.actionSave),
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
