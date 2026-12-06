import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/cockpit/views/cockpit_view.dart';
import 'package:noklyr/ui/features/skills/views/skills_view.dart';
import 'package:noklyr/ui/features/soul/views/soul_editor_view.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_plans_view.dart';

/// Onglet Workspace : le dossier de travail local, en sections.
///
/// Rien n'est dupliqué : chaque carte pousse une vue existante (SOUL, Skills,
/// Cockpit & Mini-Tools) ou un écran read-only du VFS (Fichiers, Plans).
class WorkspaceView extends StatelessWidget {
  const WorkspaceView({
    super.key,
    required this.cockpitViewModel,
    this.vfs,
    this.soulService,
    this.skillsService,
    this.cockpitRepository,
    this.nodesRepository,
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.agentViewModel,
    this.mlKitToolsService,
  });

  final CockpitViewModel cockpitViewModel;
  final NoklyrVfs? vfs;
  final SoulService? soulService;
  final SkillsService? skillsService;
  final CockpitRepository? cockpitRepository;
  final NodesRepository? nodesRepository;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final AgentViewModel? agentViewModel;
  final MlKitToolsService? mlKitToolsService;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mount = vfs;

    return Scaffold(
      appBar: AppBar(title: const Text('Workspace')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            const NoklyrSectionHeader(title: 'Espace de travail'),
            _WorkspaceTile(
              icon: Icons.folder_open_outlined,
              title: 'Fichiers',
              subtitle: mount == null
                  ? 'VFS indisponible dans ce contexte'
                  : 'Parcourir le workspace local (/plans, /skills, …)',
              badge: mount == null ? 'Hors ligne' : null,
              onTap: mount == null
                  ? null
                  : () => _push(context, WorkspaceFilesView(vfs: mount)),
            ),
            const SizedBox(height: 18),
            const NoklyrSectionHeader(title: 'Identité & outils'),
            _WorkspaceTile(
              icon: Icons.psychology_outlined,
              title: 'SOUL',
              subtitle: 'Cascade /SOUL.md → projet, aperçu assemblé',
              onTap: soulService == null
                  ? null
                  : () => _push(
                      context,
                      SoulEditorView(
                        soulService: soulService!,
                        skillsService: skillsService,
                        cockpitRepository: cockpitRepository,
                        agentViewModel: agentViewModel,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.extension_outlined,
              title: 'Skills',
              subtitle: 'Compétences /skills/<slug>/SKILL.md',
              onTap: skillsService == null
                  ? null
                  : () => _push(context, SkillsView(skillsService: skillsService!)),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.article_outlined,
              title: 'Plans',
              subtitle: 'Plans Markdown écrits par l’agent dans /plans',
              onTap: mount == null
                  ? null
                  : () => _push(context, WorkspacePlansView(vfs: mount)),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.insights_outlined,
              title: 'Cockpit & Mini-Tools',
              subtitle: 'Projets, panneaux IA et outils on-device',
              onTap: () => _push(
                context,
                CockpitView(
                  viewModel: cockpitViewModel,
                  nodesRepository: nodesRepository,
                  dynamicToolsRepository: dynamicToolsRepository,
                  miniGamesRepository: miniGamesRepository,
                  artifactsRepository: artifactsRepository,
                  agentViewModel: agentViewModel,
                  mlKitToolsService: mlKitToolsService,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Le workspace vit dans le stockage privé de l’app. '
              'SSH, S3 et Companion sont dans l’onglet Infra.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceTile extends StatelessWidget {
  const _WorkspaceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final enabled = onTap != null;

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: enabled ? sem.accent : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              NoklyrStatusPill(label: badge!, tone: NoklyrTone.warning),
            ],
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
