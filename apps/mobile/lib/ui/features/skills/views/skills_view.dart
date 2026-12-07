import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/skills/skill_models.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_code_editor.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Gabarit proposé à la création d'un skill.
const String _skillTemplate = '''---
name: Mon Skill
description: Décris ici quand et comment utiliser ce skill.
allowed-tools: [fs_ls, fs_read, fs_edit]
tags: [custom]
---
# Instructions

1. Étape 1…
''';

/// Claude Code Skills manager (`/skills/<slug>/SKILL.md`):
/// list, enable/disable toggle, Markdown editor, starter templates,
/// URL/GitHub directory import, and `.md` / `.zip` file import.
class SkillsView extends StatefulWidget {
  const SkillsView({
    super.key,
    required this.skillsService,
    this.onUseSlashCommand,
  });

  final SkillsService skillsService;
  final void Function(String slashCommand)? onUseSlashCommand;

  @override
  State<SkillsView> createState() => _SkillsViewState();
}

class _SkillsViewState extends State<SkillsView> {
  List<SkillDocument> _skills = const [];
  bool _loading = true;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload(showSpinner: false);
  }

  Future<void> _reload({bool showSpinner = true}) async {
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final list = await widget.skillsService.listSkills();
      if (!mounted) return;
      setState(() {
        _skills = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _toggleSkill(SkillDocument doc, bool enabled) async {
    await widget.skillsService.setEnabled(doc.meta.slug, enabled);
    await _reload();
  }

  Future<void> _installStarter(SkillStarterTemplate tpl) async {
    setState(() {
      _status = null;
      _error = null;
    });
    await widget.skillsService.installStarter(tpl.slug);
    await _reload();
    if (!mounted) return;
    setState(() => _status = 'Skill « ${tpl.name} » (/ ${tpl.slug}) installé.');
  }

  Future<void> _deleteSkill(SkillDocument doc) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ce skill ?'),
        content: Text(
          'Supprimer /skills/${doc.meta.slug}/SKILL.md (${doc.meta.name}) ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await widget.skillsService.deleteSkill(doc.meta.slug);
    await _reload();
  }

  Future<void> _openEditor({SkillDocument? existing}) async {
    final slugCtrl = TextEditingController(text: existing?.meta.slug ?? '');
    final initial = existing?.rawMarkdown ?? _skillTemplate;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          appBar: AppBar(
            title: Text(
              existing == null
                  ? 'Nouveau skill'
                  : 'Modifier /${existing.meta.slug}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (existing == null) ...[
                    TextField(
                      controller: slugCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Slug (ex: code-review)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Expanded(
                    child: NoklyrCodeEditor(
                      path: '/skills/${existing?.meta.slug ?? '<slug>'}/SKILL.md',
                      initialText: initial,
                      onSave: (text) async {
                        final slug = slugCtrl.text.trim();
                        if (slug.isEmpty) {
                          throw StateError(
                            'Renseignez un slug avant d’enregistrer.',
                          );
                        }
                        await widget.skillsService.saveSkill(slug, text);
                        if (!routeContext.mounted) return;
                        Navigator.of(routeContext).pop();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    slugCtrl.dispose();
    await _reload();
  }

  Future<void> _openUrlImportDialog() async {
    final urlCtrl = TextEditingController();
    final slugCtrl = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importer depuis une URL / GitHub'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'URL (.md, .zip, github.com/.../blob|tree/...)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: slugCtrl,
              decoration: const InputDecoration(
                labelText: 'Slug personnalisé (optionnel)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Importer'),
          ),
        ],
      ),
    );

    final url = urlCtrl.text.trim();
    final slugOverride = slugCtrl.text.trim();
    urlCtrl.dispose();
    slugCtrl.dispose();

    if (submitted != true || url.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _status = null;
    });
    try {
      final imported = await widget.skillsService.importFromUrl(
        url,
        slugOverride: slugOverride.isEmpty ? null : slugOverride,
      );
      await _reload();
      if (!mounted) return;
      setState(() => _status = 'Skill /${imported.meta.slug} importé.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Import impossible : $e';
      });
    }
  }

  Future<void> _pickLocalFile() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['md', 'zip'],
      );
      if (picked.isEmpty) return;
      final file = picked.first;
      final path = file.path;
      if (path == null) return;
      final bytes = await File(path).readAsBytes();

      setState(() {
        _loading = true;
        _error = null;
        _status = null;
      });
      if (file.name.toLowerCase().endsWith('.zip')) {
        final imported = await widget.skillsService.importFromZipBytes(bytes);
        await _reload();
        if (mounted) {
          setState(() => _status = 'Archive ZIP /${imported.meta.slug} importée.');
        }
      } else {
        final baseSlug = file.name.replaceAll(RegExp(r'\.md$', caseSensitive: false), '');
        final imported = await widget.skillsService.importMarkdown(
          slug: baseSlug,
          rawMarkdown: utf8.decode(bytes),
        );
        await _reload();
        if (mounted) {
          setState(() => _status = 'Skill /${imported.meta.slug} importé.');
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Import fichier impossible : $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final installedSlugs = {for (final s in _skills) s.meta.slug};

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Skills (Claude Code)',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Nouveau skill',
            onPressed: () => _openEditor(),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : RefreshIndicator(
                onRefresh: _reload,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _openEditor(),
                          icon: const Icon(Icons.edit_note_rounded, size: 18),
                          label: const Text('Créer'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _pickLocalFile,
                          icon: const Icon(Icons.upload_file_rounded, size: 16),
                          label: const Text('.md / .zip'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _openUrlImportDialog,
                          icon: const Icon(Icons.link_rounded, size: 16),
                          label: const Text('URL / GitHub'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: NoklyrStatusPill(
                          label: _error!,
                          tone: NoklyrTone.danger,
                        ),
                      ),
                    if (_status != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: NoklyrStatusPill(
                          label: _status!,
                          tone: NoklyrTone.success,
                        ),
                      ),
                    Text(
                      'SKILLS INSTALLÉS (${_skills.length})',
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                    const SizedBox(height: 8),
                    if (_skills.isEmpty)
                      NoklyrSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        child: const Text(
                          'Aucun skill installé dans `/skills/`. Installez un starter ci-dessous ou importez un `SKILL.md` / `.zip`.',
                        ),
                      )
                    else
                      for (final doc in _skills) ...[
                        _buildInstalledCard(context, doc),
                        const SizedBox(height: 8),
                      ],
                    const SizedBox(height: 16),
                    Text(
                      'CATALOGUE STARTER',
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                    const SizedBox(height: 8),
                    for (final tpl in SkillsService.starterCatalog) ...[
                      _buildStarterCard(
                        context,
                        tpl,
                        installed: installedSlugs.contains(tpl.slug),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildInstalledCard(BuildContext context, SkillDocument doc) {
    final cs = Theme.of(context).colorScheme;
    return NoklyrSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.meta.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '/${doc.meta.slug}',
                      style: NoklyrTheme.monoStyle(context, fontSize: 11).copyWith(
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: doc.meta.enabled,
                onChanged: (v) => _toggleSkill(doc, v),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            doc.meta.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final tag in doc.meta.tags)
                NoklyrStatusPill(
                  label: tag,
                  tone: NoklyrTone.neutral,
                ),
              if (doc.auxiliaryFiles.isNotEmpty)
                NoklyrStatusPill(
                  label: '${doc.auxiliaryFiles.length} fichier(s)',
                  tone: NoklyrTone.accent,
                ),
              if (widget.onUseSlashCommand != null && doc.meta.enabled)
                ActionChip(
                  label: Text('Utiliser /${doc.meta.slug}'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    widget.onUseSlashCommand!('/${doc.meta.slug} ');
                    Navigator.of(context).pop();
                  },
                ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Modifier',
                visualDensity: VisualDensity.compact,
                onPressed: () => _openEditor(existing: doc),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                tooltip: 'Supprimer',
                visualDensity: VisualDensity.compact,
                onPressed: () => _deleteSkill(doc),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStarterCard(
    BuildContext context,
    SkillStarterTemplate tpl, {
    required bool installed,
  }) {
    return NoklyrSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tpl.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '/${tpl.slug}',
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _installStarter(tpl),
                child: Text(installed ? 'Réinstaller' : 'Installer'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tpl.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
