import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Section repliable du formulaire projet (carte + en-tête monospace).
class ProjectEditorSection extends StatelessWidget {
  const ProjectEditorSection({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = true,
    this.trailing,
  });

  final String title;
  final List<Widget> children;
  final bool initiallyExpanded;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            maintainState: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            title: Text(
              title.toUpperCase(),
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 10.5,
              ).copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.7),
            ),
            trailing: trailing,
            children: children,
          ),
        ),
      ),
    );
  }
}

class ProjectIdentitySection extends StatelessWidget {
  const ProjectIdentitySection({
    super.key,
    required this.nameController,
    required this.descriptionController,
    required this.slugController,
    required this.soulController,
    required this.nameError,
    required this.slugError,
    required this.onNameChanged,
    required this.onSlugChanged,
    required this.onChanged,
  });

  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final TextEditingController slugController;
  final TextEditingController soulController;
  final String? nameError;
  final String? slugError;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<String> onSlugChanged;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: 'Identité',
      children: [
        TextField(
          key: const Key('project-name-field'),
          controller: nameController,
          onChanged: onNameChanged,
          decoration: InputDecoration(
            labelText: 'Nom du projet',
            errorText: nameError,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('project-slug-field'),
          controller: slugController,
          onChanged: onSlugChanged,
          style: NoklyrTheme.monoStyle(context, fontSize: 12),
          decoration: InputDecoration(
            labelText: 'Slug',
            hintText: 'mon-projet',
            helperText: 'Minuscules, chiffres et tirets : [a-z0-9-]+',
            errorText: slugError,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('project-description-field'),
          controller: descriptionController,
          onChanged: (_) => onChanged(),
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Description'),
        ),
        const SizedBox(height: 14),
        Text(
          'SOUL du projet',
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
        const SizedBox(height: 6),
        TextField(
          key: const Key('project-soul-field'),
          controller: soulController,
          onChanged: (_) => onChanged(),
          minLines: 4,
          maxLines: 10,
          style: NoklyrTheme.monoStyle(context, fontSize: 12),
          decoration: const InputDecoration(
            hintText: 'Instructions permanentes propres à ce projet…',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }
}

class ProjectExecutionSection extends StatelessWidget {
  const ProjectExecutionSection({
    super.key,
    required this.executionMode,
    required this.toolMode,
    required this.onExecutionModeChanged,
    required this.onToolModeChanged,
  });

  final AgentExecutionMode? executionMode;
  final ToolCallingMode? toolMode;
  final ValueChanged<AgentExecutionMode?> onExecutionModeChanged;
  final ValueChanged<ToolCallingMode?> onToolModeChanged;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: 'Exécution',
      children: [
        DropdownButtonFormField<String>(
          initialValue: executionMode?.name ?? '',
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Mode d’exécution',
            helperText: 'Par défaut : le mode de l’assistant s’applique.',
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Par défaut')),
            for (final mode in AgentExecutionMode.values)
              DropdownMenuItem(value: mode.name, child: Text(mode.label)),
          ],
          onChanged: (value) => onExecutionModeChanged(_modeFrom(value)),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: toolMode?.name ?? '',
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Mode d’outils',
            helperText: 'Par défaut : le mode de l’assistant s’applique.',
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Par défaut')),
            for (final mode in ToolCallingMode.values)
              DropdownMenuItem(value: mode.name, child: Text(mode.label)),
          ],
          onChanged: (value) => onToolModeChanged(_toolModeFrom(value)),
        ),
      ],
    );
  }
}

AgentExecutionMode? _modeFrom(String? raw) {
  for (final mode in AgentExecutionMode.values) {
    if (mode.name == raw) return mode;
  }
  return null;
}

ToolCallingMode? _toolModeFrom(String? raw) {
  for (final mode in ToolCallingMode.values) {
    if (mode.name == raw) return mode;
  }
  return null;
}

class ProjectAccessSection extends StatelessWidget {
  const ProjectAccessSection({
    super.key,
    required this.nodes,
    required this.profiles,
    required this.selectedNodeIds,
    required this.selectedProfileIds,
    required this.companions,
    required this.onToggleNode,
    required this.onToggleProfile,
    required this.onCompanionChanged,
    required this.onAddCompanion,
    required this.onRemoveCompanion,
  });

  final List<SshNode> nodes;
  final List<S3Profile> profiles;
  final Set<String> selectedNodeIds;
  final Set<String> selectedProfileIds;
  final List<CompanionScope> companions;
  final ValueChanged<String> onToggleNode;
  final ValueChanged<String> onToggleProfile;
  final void Function(int index, CompanionScope scope) onCompanionChanged;
  final VoidCallback onAddCompanion;
  final ValueChanged<int> onRemoveCompanion;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: 'Accès',
      initiallyExpanded: false,
      children: [
        Text(
          'Nœuds SSH',
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
        if (nodes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('Aucun nœud SSH configuré.'),
          )
        else
          for (final node in nodes)
            CheckboxListTile(
              key: Key('project-ssh-${node.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedNodeIds.contains(node.id),
              title: Text(node.label),
              subtitle: Text(node.host),
              onChanged: (_) => onToggleNode(node.id),
            ),
        const SizedBox(height: 10),
        Text(
          'Profils S3',
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
        if (profiles.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('Aucun profil S3 configuré.'),
          )
        else
          for (final profile in profiles)
            CheckboxListTile(
              key: Key('project-s3-${profile.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedProfileIds.contains(profile.id),
              title: Text(profile.label),
              subtitle: Text(profile.bucket.isEmpty ? 'Découverte' : profile.bucket),
              onChanged: (_) => onToggleProfile(profile.id),
            ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                'Périmètre Companion',
                style: NoklyrTheme.monoStyle(context, fontSize: 11),
              ),
            ),
            TextButton.icon(
              key: const Key('project-companion-add'),
              onPressed: onAddCompanion,
              icon: const Icon(Icons.add, size: 15),
              label: const Text('Ajouter'),
            ),
          ],
        ),
        for (var index = 0; index < companions.length; index++)
          _CompanionRow(
            key: ValueKey('companion-$index'),
            scope: companions[index],
            onChanged: (scope) => onCompanionChanged(index, scope),
            onRemove: () => onRemoveCompanion(index),
          ),
      ],
    );
  }
}

class _CompanionRow extends StatefulWidget {
  const _CompanionRow({
    super.key,
    required this.scope,
    required this.onChanged,
    required this.onRemove,
  });

  final CompanionScope scope;
  final ValueChanged<CompanionScope> onChanged;
  final VoidCallback onRemove;

  @override
  State<_CompanionRow> createState() => _CompanionRowState();
}

class _CompanionRowState extends State<_CompanionRow> {
  late final TextEditingController _peer = TextEditingController(
    text: widget.scope.peerId,
  );
  late final TextEditingController _project = TextEditingController(
    text: widget.scope.project,
  );
  late final TextEditingController _paths = TextEditingController(
    text: widget.scope.paths.join(', '),
  );

  @override
  void dispose() {
    _peer.dispose();
    _project.dispose();
    _paths.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(
      CompanionScope(
        peerId: _peer.text.trim(),
        project: _project.text.trim(),
        paths: _paths.text
            .split(',')
            .map((path) => path.trim())
            .where((path) => path.isNotEmpty)
            .toList(growable: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.all(10),
        child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _peer,
                  onChanged: (_) => _emit(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                  decoration: const InputDecoration(
                    labelText: 'Peer id',
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Retirer ce compagnon',
                onPressed: widget.onRemove,
                icon: const Icon(Icons.close, size: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _project,
            onChanged: (_) => _emit(),
            style: NoklyrTheme.monoStyle(context, fontSize: 11),
            decoration: const InputDecoration(
              labelText: 'Projet',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _paths,
            onChanged: (_) => _emit(),
            style: NoklyrTheme.monoStyle(context, fontSize: 11),
            decoration: const InputDecoration(
              labelText: 'Chemins (séparés par des virgules)',
              isDense: true,
            ),
          ),
          ],
        ),
      ),
    );
  }
}

class ProjectMcpSection extends StatelessWidget {
  const ProjectMcpSection({
    super.key,
    required this.servers,
    required this.selectedIds,
    required this.allowlistControllers,
    required this.onToggle,
    required this.onAllowlistChanged,
  });

  final List<ExternalMcpServer> servers;
  final Set<String> selectedIds;
  final Map<String, TextEditingController> allowlistControllers;
  final ValueChanged<String> onToggle;
  final ValueChanged<String> onAllowlistChanged;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: 'MCP',
      initiallyExpanded: false,
      children: [
        if (servers.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('Aucun serveur MCP externe configuré.'),
          )
        else
          for (final server in servers) ...[
            CheckboxListTile(
              key: Key('project-mcp-${server.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedIds.contains(server.id),
              title: Text(server.label),
              subtitle: Text(server.url, maxLines: 1, overflow: TextOverflow.ellipsis),
              onChanged: (_) => onToggle(server.id),
            ),
            if (selectedIds.contains(server.id))
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 8),
                child: TextField(
                  controller: allowlistControllers[server.id],
                  onChanged: (value) => onAllowlistChanged(server.id),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                  decoration: const InputDecoration(
                    labelText: 'Outils autorisés (virgules, vide = tous)',
                    isDense: true,
                  ),
                ),
              ),
          ],
      ],
    );
  }
}

class ProjectCategoriesSection extends StatelessWidget {
  const ProjectCategoriesSection({
    super.key,
    required this.policies,
    required this.onPolicyChanged,
  });

  final Map<ToolAccessCategory, ToolPolicy> policies;
  final void Function(ToolAccessCategory category, ToolPolicy policy)
  onPolicyChanged;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: 'Catégories',
      children: [
        for (final category in ToolAccessCategory.values) ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.label,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      category.description,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<ToolPolicy>(
                key: Key('project-policy-${category.name}'),
                value: policies[category] ?? ToolPolicy.confirm,
                items: const [
                  DropdownMenuItem(
                    value: ToolPolicy.auto,
                    child: Text('Auto'),
                  ),
                  DropdownMenuItem(
                    value: ToolPolicy.confirm,
                    child: Text('Confirmer'),
                  ),
                  DropdownMenuItem(
                    value: ToolPolicy.deny,
                    child: Text('Refuser'),
                  ),
                ],
                onChanged: (policy) {
                  if (policy != null) onPolicyChanged(category, policy);
                },
              ),
            ],
          ),
          if (category != ToolAccessCategory.values.last)
            const Divider(height: 18),
        ],
      ],
    );
  }
}

class ProjectRulesEditor extends StatefulWidget {
  const ProjectRulesEditor({
    super.key,
    required this.rules,
    required this.projectId,
    required this.onAdd,
    required this.onRemove,
  });

  final List<ToolRule> rules;
  final String projectId;
  final ValueChanged<ToolRule> onAdd;
  final ValueChanged<String> onRemove;

  @override
  State<ProjectRulesEditor> createState() => _ProjectRulesEditorState();
}

class _ProjectRulesEditorState extends State<ProjectRulesEditor> {
  final _pattern = TextEditingController();
  RuleScope _scope = RuleScope.project;
  RuleMatch _match = RuleMatch.tool;
  ToolAccessCategory? _category;
  ToolPolicy? _policy;
  String? _error;

  @override
  void dispose() {
    _pattern.dispose();
    super.dispose();
  }

  void _add() {
    final pattern = _pattern.text.trim();
    if (pattern.isEmpty) {
      setState(() => _error = 'Le motif est obligatoire.');
      return;
    }
    final rule = ToolRule(
      id: 'rule-${DateTime.now().microsecondsSinceEpoch}',
      scope: _scope,
      projectId: _scope == RuleScope.project ? widget.projectId : null,
      match: _match,
      pattern: pattern,
      category: _category,
      policy: _policy,
    );
    widget.onAdd(rule);
    _pattern.clear();
    setState(() {
      _category = null;
      _policy = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: 'Règles personnalisées',
      initiallyExpanded: false,
      children: [
        for (final rule in widget.rules)
          ListTile(
            key: Key('project-rule-${rule.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              rule.pattern,
              style: NoklyrTheme.monoStyle(context, fontSize: 11),
            ),
            subtitle: Text(_ruleSummary(rule), maxLines: 2),
            trailing: IconButton(
              tooltip: 'Supprimer la règle',
              onPressed: () => widget.onRemove(rule.id),
              icon: const Icon(Icons.delete_outline, size: 17),
            ),
          ),
        const Divider(height: 18),
        Text(
          'Nouvelle règle',
          style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<RuleScope>(
                key: const Key('project-rule-scope'),
                initialValue: _scope,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Portée',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: RuleScope.project,
                    child: Text('Projet'),
                  ),
                  DropdownMenuItem(
                    value: RuleScope.global,
                    child: Text('Globale'),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _scope = value ?? RuleScope.project),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<RuleMatch>(
                key: const Key('project-rule-match'),
                initialValue: _match,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Correspond à',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: RuleMatch.tool, child: Text('Outil')),
                  DropdownMenuItem(
                    value: RuleMatch.server,
                    child: Text('Serveur'),
                  ),
                  DropdownMenuItem(
                    value: RuleMatch.prefix,
                    child: Text('Préfixe'),
                  ),
                  DropdownMenuItem(
                    value: RuleMatch.category,
                    child: Text('Catégorie'),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _match = value ?? RuleMatch.tool),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('project-rule-pattern'),
          controller: _pattern,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
          decoration: InputDecoration(
            labelText: 'Motif',
            hintText: 'noklyr_ssh_exec, fs_, read…',
            isDense: true,
            errorText: _error,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const Key('project-rule-category'),
                initialValue: _category?.name ?? '',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Catégorie forcée',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Aucune')),
                  for (final category in ToolAccessCategory.values)
                    DropdownMenuItem(
                      value: category.name,
                      child: Text(category.label),
                    ),
                ],
                onChanged: (value) => setState(
                  () => _category = ToolAccessCategory.fromName(value),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const Key('project-rule-policy'),
                initialValue: _policy?.name ?? '',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Politique',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: '', child: Text('Aucune')),
                  DropdownMenuItem(value: 'auto', child: Text('Auto')),
                  DropdownMenuItem(value: 'confirm', child: Text('Confirmer')),
                  DropdownMenuItem(value: 'deny', child: Text('Refuser')),
                ],
                onChanged: (value) => setState(() => _policy = _policyFrom(value)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            key: const Key('project-rule-add'),
            onPressed: _add,
            icon: const Icon(Icons.add, size: 15),
            label: const Text('Ajouter la règle'),
          ),
        ),
      ],
    );
  }
}

ToolPolicy? _policyFrom(String? raw) {
  for (final policy in ToolPolicy.values) {
    if (policy.name == raw) return policy;
  }
  return null;
}

String _ruleSummary(ToolRule rule) {
  final scope = rule.scope == RuleScope.project ? 'Projet' : 'Globale';
  final match = switch (rule.match) {
    RuleMatch.tool => 'outil',
    RuleMatch.server => 'serveur',
    RuleMatch.prefix => 'préfixe',
    RuleMatch.category => 'catégorie',
  };
  final outcome = [
    if (rule.category != null) '→ ${rule.category!.label}',
    if (rule.policy != null) '⇒ ${rule.policy!.name}',
  ].join(' ');
  return '$scope · $match « ${rule.pattern} » $outcome';
}
