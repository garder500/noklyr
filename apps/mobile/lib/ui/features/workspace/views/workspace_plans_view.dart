import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart'
    show formatWorkspaceBytes;

/// Liste des plans Markdown déposés dans `/plans` par l'agent.
///
/// Lecture seule : ouverture d'un plan dans une feuille, copie du Markdown
/// brut dans le presse-papiers, pull-to-refresh.
class WorkspacePlansView extends StatefulWidget {
  const WorkspacePlansView({super.key, required this.vfs});

  final NoklyrVfs vfs;

  @override
  State<WorkspacePlansView> createState() => _WorkspacePlansViewState();
}

class _WorkspacePlansViewState extends State<WorkspacePlansView> {
  late Future<List<VfsEntry>> _plans;

  @override
  void initState() {
    super.initState();
    _plans = _load();
  }

  Future<List<VfsEntry>> _load() async {
    final entries = await widget.vfs.list('/plans');
    final plans = entries
        .where((e) => !e.isDir && e.name.toLowerCase().endsWith('.md'))
        .toList()
      ..sort((a, b) {
        final am = a.modifiedAt;
        final bm = b.modifiedAt;
        if (am != null && bm != null && am != bm) return bm.compareTo(am);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return plans;
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _plans = next);
    try {
      await next;
    } on Object {
      // Le FutureBuilder rend l'erreur, l'indicateur n'a rien à jeter.
    }
  }

  Future<void> _copy(VfsEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final copiedMsg = context.tr(
      'Markdown copié dans le presse-papiers.',
      'Markdown copied to clipboard.',
    );
    final failPrefix = context.tr('Copie impossible : ', 'Copy failed: ');
    try {
      final result = await widget.vfs.read(entry.path);
      await Clipboard.setData(ClipboardData(text: result.content));
      messenger.showSnackBar(
        SnackBar(content: Text(copiedMsg)),
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('$failPrefix$e')),
      );
    }
  }

  void _open(VfsEntry entry) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _PlanSheet(vfs: widget.vfs, entry: entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.workspacePlansTitle),
        actions: [
          IconButton(
            tooltip: context.l10n.actionRefresh,
            onPressed: _refresh,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: FutureBuilder<List<VfsEntry>>(
            future: _plans,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final entries = snapshot.data ?? const <VfsEntry>[];
              if (snapshot.hasError) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
                  children: [
                    Text(
                      context.tr('Plans illisibles', 'Unable to load plans'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                );
              }
              if (entries.isEmpty) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
                  children: [
                    Icon(
                      Icons.article_outlined,
                      size: 28,
                      color: NoklyrTheme.semantic(context).accent,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      context.tr('Aucun plan', 'No plans'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.tr(
                        'Les plans Markdown écrits dans /plans par l’agent '
                        'apparaissent ici.',
                        'Markdown plans written by the agent in /plans '
                        'appear here.',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                );
              }
              return ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  return NoklyrSurfaceCard(
                    padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                    onTap: () => _open(entry),
                    child: Row(
                      children: [
                        Icon(
                          Icons.article_outlined,
                          size: 18,
                          color: NoklyrTheme.semantic(context).accent,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                formatWorkspaceBytes(entry.sizeBytes),
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 10.5,
                                ).copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr(
                            'Copier le Markdown',
                            'Copy Markdown',
                          ),
                          onPressed: () => _copy(entry),
                          icon: const Icon(Icons.copy_all_outlined, size: 18),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PlanSheet extends StatefulWidget {
  const _PlanSheet({required this.vfs, required this.entry});

  final NoklyrVfs vfs;
  final VfsEntry entry;

  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  late Future<VfsReadResult> _content;

  @override
  void initState() {
    super.initState();
    _content = widget.vfs.read(widget.entry.path);
  }

  Future<void> _copy(String markdown) async {
    final copiedMsg = context.tr(
      'Markdown copié dans le presse-papiers.',
      'Markdown copied to clipboard.',
    );
    await Clipboard.setData(ClipboardData(text: markdown));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(copiedMsg)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: FutureBuilder<VfsReadResult>(
          future: _content,
          builder: (context, snapshot) {
            final loading = snapshot.connectionState == ConnectionState.waiting;
            final error = snapshot.error;
            final markdown = snapshot.data?.content ?? '';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(
                          context,
                          fontSize: 13,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: context.l10n.actionClose,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: sem.codeBackground,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: cs.outline),
                    ),
                    child: loading
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(),
                            ),
                          )
                        : error != null
                        ? SingleChildScrollView(
                            child: Text(
                              context.tr(
                                'Lecture impossible : $error',
                                'Unable to read: $error',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : SingleChildScrollView(
                            child: SelectableText(
                              markdown,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 12,
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: loading || error != null
                            ? null
                            : () => _copy(markdown),
                        icon: const Icon(Icons.copy_all_outlined, size: 16),
                        label: Text(
                          context.tr('Copier le Markdown', 'Copy Markdown'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
