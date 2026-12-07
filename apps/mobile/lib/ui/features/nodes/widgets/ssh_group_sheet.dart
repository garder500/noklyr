import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Résultat du formulaire de groupe : nom normalisé + parent (`null` = racine).
class SshGroupEditorResult {
  const SshGroupEditorResult({required this.name, this.parentId});

  final String name;
  final String? parentId;
}

/// Choix d'affectation d'un nœud. Un `null` renvoyé par le sheet = annulation ;
/// un [SshGroupAssignment] avec `groupId == null` = « Aucun » (racine).
class SshGroupAssignment {
  const SshGroupAssignment(this.groupId);

  final String? groupId;
}

/// Profondeur d'un groupe dans la hiérarchie (0 = racine).
int sshGroupDepth(List<SshGroup> groups, String? groupId) {
  final byId = {for (final g in groups) g.id: g};
  var depth = 0;
  final visited = <String>{};
  var cursor = groupId == null ? null : byId[groupId];
  while (cursor != null && visited.add(cursor.id)) {
    depth++;
    final parent = cursor.parentId;
    cursor = parent == null ? null : byId[parent];
  }
  return depth;
}

/// Identifiants de [groupId] et de tous ses descendants (pour interdire un
/// déplacement qui créerait un cycle).
Set<String> sshGroupSubtreeIds(List<SshGroup> groups, String groupId) {
  final result = <String>{groupId};
  var changed = true;
  while (changed) {
    changed = false;
    for (final group in groups) {
      final parentId = group.parentId;
      if (parentId != null &&
          result.contains(parentId) &&
          result.add(group.id)) {
        changed = true;
      }
    }
  }
  return result;
}

/// Indentation textuelle compacte (`· ` par niveau) pour un groupe.
String _sshGroupIndent(List<SshGroup> groups, String groupId) =>
    List.filled(sshGroupDepth(groups, groupId), '· ').join();

/// Formulaire « nouveau groupe / renommer » : nom obligatoire + parent.
Future<SshGroupEditorResult?> showSshGroupEditorSheet({
  required BuildContext context,
  required List<SshGroup> groups,
  SshGroup? group,
  String? initialParentId,
}) async {
  final nameCtrl = TextEditingController(text: group?.name ?? '');
  final blocked = group == null
      ? <String>{}
      : sshGroupSubtreeIds(groups, group.id);
  final parentOptions = groups.where((g) => !blocked.contains(g.id)).toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  String? parentId = group?.parentId ?? initialParentId;
  if (parentId != null && blocked.contains(parentId)) parentId = null;
  String? error;

  final result = await showNoklyrSheet<SshGroupEditorResult>(
    context: context,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        final cs = Theme.of(sheetCtx).colorScheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NoklyrSectionHeader(
              title: group == null
                  ? sheetCtx.tr('Nouveau groupe SSH', 'New SSH Group')
                  : sheetCtx.tr('Renommer le groupe', 'Rename Group'),
            ),
            const SizedBox(height: 4),
            TextField(
              key: const Key('ssh-group-name'),
              controller: nameCtrl,
              autofocus: true,
              textInputAction: TextInputAction.done,
              style: NoklyrTheme.monoStyle(sheetCtx, fontSize: 13)
                  .copyWith(color: cs.onSurface),
              onChanged: (_) => setSheetState(() => error = null),
              onSubmitted: (_) {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  setSheetState(
                    () => error = sheetCtx.tr(
                      'Le nom du groupe est obligatoire.',
                      'Group name is required.',
                    ),
                  );
                  return;
                }
                Navigator.of(sheetCtx)
                    .pop(SshGroupEditorResult(name: name, parentId: parentId));
              },
              decoration: InputDecoration(
                labelText: sheetCtx.tr('Nom du groupe', 'Group name'),
                hintText: sheetCtx.tr(
                  'Production, Clients, Lab…',
                  'Production, Clients, Lab…',
                ),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              key: const Key('ssh-group-parent'),
              initialValue: parentId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: sheetCtx.tr('Groupe parent', 'Parent group'),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(sheetCtx.tr('Aucun (racine)', 'None (root)')),
                ),
                for (final option in parentOptions)
                  DropdownMenuItem<String?>(
                    value: option.id,
                    child: Text(
                      '${_sshGroupIndent(groups, option.id)}${option.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setSheetState(() => parentId = v),
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(
                error!,
                key: const Key('ssh-group-error'),
                style: Theme.of(sheetCtx)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.error),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                    child: Text(sheetCtx.l10n.actionCancel),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setSheetState(
                          () => error = sheetCtx.tr(
                            'Le nom du groupe est obligatoire.',
                            'Group name is required.',
                          ),
                        );
                        return;
                      }
                      Navigator.of(sheetCtx).pop(
                        SshGroupEditorResult(name: name, parentId: parentId),
                      );
                    },
                    child: Text(
                      group == null
                          ? sheetCtx.tr('Créer le groupe', 'Create group')
                          : sheetCtx.l10n.actionRename,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
  nameCtrl.dispose();
  return result;
}

/// Confirmation FR de suppression d'un groupe. Les nœuds (et sous-groupes)
/// remontent au parent.
Future<bool> confirmDeleteSshGroup({
  required BuildContext context,
  required SshGroup group,
  required int nodeCount,
  int childGroupCount = 0,
  String? parentName,
}) async {
  final nodesText = nodeCount == 0
      ? context.tr(
          'Ce groupe ne contient aucun nœud.',
          'This group contains no nodes.',
        )
      : context.tr(
          '$nodeCount nœud${nodeCount > 1 ? 's' : ''} '
          '${nodeCount > 1 ? 'remonteront' : 'remontera'} '
          '${parentName == null ? 'à la racine' : 'dans « $parentName »'}',
          '$nodeCount node${nodeCount > 1 ? 's' : ''} will move '
          '${parentName == null ? 'to root' : 'into "$parentName"'}',
        );
  final subgroupsText = childGroupCount > 0
      ? context.tr(
          ' ainsi que $childGroupCount sous-groupe${childGroupCount > 1 ? 's' : ''}',
          ' along with $childGroupCount subgroup${childGroupCount > 1 ? 's' : ''}',
        )
      : '';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        ctx.tr('Supprimer « ${group.name} » ?', 'Delete "${group.name}"?'),
      ),
      content: Text(
        ctx.tr(
          '$nodesText$subgroupsText. Aucun serveur n’est supprimé.',
          '$nodesText$subgroupsText. No servers are deleted.',
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.l10n.actionCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(ctx.tr('Supprimer le groupe', 'Delete group')),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Bottom sheet listant les groupes pour déplacer un nœud, avec « Aucun ».
Future<SshGroupAssignment?> showSshGroupAssignmentSheet({
  required BuildContext context,
  required List<SshGroup> groups,
  required SshNode node,
}) {
  final hasCurrent = node.groupId != null;
  return showNoklyrSheet<SshGroupAssignment>(
    context: context,
    builder: (sheetCtx) {
      final cs = Theme.of(sheetCtx).colorScheme;
      final ordered = [...groups]
        ..sort((a, b) {
          final depthA = sshGroupDepth(groups, a.id);
          final depthB = sshGroupDepth(groups, b.id);
          if (depthA != depthB) return depthA.compareTo(depthB);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoklyrSectionHeader(
            title: sheetCtx.tr('Déplacer vers un groupe', 'Move to group'),
          ),
          Text(
            node.label,
            style: NoklyrTheme.monoStyle(sheetCtx, fontSize: 12)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  key: const Key('ssh-assign-none'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.folder_off_outlined, size: 18),
                  title: Text(sheetCtx.tr('Aucun', 'None')),
                  subtitle: Text(
                    sheetCtx.tr(
                      'À la racine, sans groupe',
                      'At root, no group',
                    ),
                  ),
                  trailing: hasCurrent ? null : const Icon(Icons.check, size: 18),
                  onTap: () =>
                      Navigator.of(sheetCtx).pop(const SshGroupAssignment(null)),
                ),
                for (final group in ordered)
                  ListTile(
                    key: Key('ssh-assign-${group.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.folder_outlined, size: 18),
                    title: Text(
                      '${_sshGroupIndent(groups, group.id)}${group.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: node.groupId == group.id
                        ? const Icon(Icons.check, size: 18)
                        : null,
                    onTap: () => Navigator.of(sheetCtx)
                        .pop(SshGroupAssignment(group.id)),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
