import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/projects/views/projects_view.dart';
import 'package:noklyr/ui/features/sandbox/views/sandbox_runtimes_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';
import 'package:noklyr/ui/features/vault/views/automations_view.dart';
import 'package:noklyr/ui/features/vault/views/vault_view.dart';

/// Onglet Réglages : index des écrans de configuration existants.
///
/// Chaque ligne pousse la vue d'origine telle quelle (aucune duplication de
/// formulaire) ; seuls les écrans vraiment transverses (Assistants, Apparence,
/// À propos) sont assemblés ici.
class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.themeController,
    required this.agentViewModel,
    required this.nodesViewModel,
    required this.storageViewModel,
    required this.vaultViewModel,
    required this.automationsViewModel,
    required this.apiConnectorsRepository,
    this.dynamicToolsRepository,
    this.scriptRunnerService,
    this.wakeWordService,
    this.soulService,
    this.skillsService,
    this.sandboxRuntimeManager,
    this.cockpitRepository,
  });

  final ThemeController themeController;
  final AgentViewModel agentViewModel;
  final NodesViewModel nodesViewModel;
  final StorageViewModel storageViewModel;
  final VaultViewModel vaultViewModel;
  final AutomationsViewModel automationsViewModel;
  final ApiConnectorsRepository apiConnectorsRepository;
  final DynamicToolsRepository? dynamicToolsRepository;
  final ScriptRunnerService? scriptRunnerService;
  final WakeWordService? wakeWordService;
  final SoulService? soulService;
  final SkillsService? skillsService;
  final SandboxRuntimeManager? sandboxRuntimeManager;
  final CockpitRepository? cockpitRepository;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final runtimeManager = sandboxRuntimeManager;
    final registry = agentViewModel.toolsRegistry;
    final cockpit = cockpitRepository;
    final projectStore = cockpit == null
        ? null
        : ProjectStore(
            agentRepository: registry.agentRepository,
            cockpitRepository: cockpit,
          );

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            const NoklyrSectionHeader(title: 'Assistants & connexions'),
            _SettingsTile(
              icon: Icons.smart_toy_outlined,
              title: 'Assistants',
              subtitle: 'Fournisseurs, modèles, assistant par défaut',
              onTap: () => _push(context, _AssistantsPage(viewModel: agentViewModel)),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.cable_outlined,
              title: 'Serveurs MCP & OAuth',
              subtitle: 'Serveurs distants, jetons et synchronisation',
              onTap: () => _push(
                context,
                ExternalMcpServersView(viewModel: agentViewModel),
              ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.folder_outlined,
              title: 'Projets',
              subtitle:
                  'Accès SSH / S3 / Companion, MCP, catégories et règles d’outils',
              badge: projectStore == null ? 'Indisponible' : null,
              onTap: projectStore == null
                  ? null
                  : () => _push(
                      context,
                      ProjectsView(
                        store: projectStore,
                        nodesRepository: registry.nodesRepository,
                        storageRepository: registry.storageRepository,
                        agentRepository: registry.agentRepository,
                      ),
                    ),
            ),
            const SizedBox(height: 18),
            const NoklyrSectionHeader(title: 'Données & automatisations'),
            _SettingsTile(
              icon: Icons.shield_outlined,
              title: 'Clés & secrets',
              subtitle: 'Clés SSH, peers MCP, APIs business, connecteurs',
              onTap: () => _push(
                context,
                VaultView(
                  themeController: themeController,
                  nodesViewModel: nodesViewModel,
                  storageViewModel: storageViewModel,
                  vaultViewModel: vaultViewModel,
                  automationsViewModel: automationsViewModel,
                  apiConnectorsRepository: apiConnectorsRepository,
                  dynamicToolsRepository: dynamicToolsRepository,
                  scriptRunnerService: scriptRunnerService,
                  wakeWordService: wakeWordService,
                  soulService: soulService,
                  skillsService: skillsService,
                  sandboxRuntimeManager: sandboxRuntimeManager,
                  agentViewModel: agentViewModel,
                  cockpitRepository: cockpitRepository,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.schedule_outlined,
              title: 'Automations',
              subtitle: 'Rappels et boucles de fond (SSH / prompts)',
              onTap: () => _push(
                context,
                AutomationsView(
                  viewModel: automationsViewModel,
                  nodesViewModel: nodesViewModel,
                ),
              ),
            ),
            const SizedBox(height: 18),
            const NoklyrSectionHeader(title: 'Système'),
            _SettingsTile(
              icon: Icons.memory_outlined,
              title: 'Runtimes sandbox',
              subtitle: 'Pyodide WASM, installation à la demande',
              badge: runtimeManager == null ? 'Indisponible' : null,
              onTap: runtimeManager == null
                  ? null
                  : () => _push(
                      context,
                      SandboxRuntimesView(
                        runtimeManager: runtimeManager,
                        scriptRunner: scriptRunnerService,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.brightness_6_outlined,
              title: 'Thème / Apparence',
              subtitle: 'Mode sombre, clair ou système',
              onTap: () => _push(context, _AppearancePage(controller: themeController)),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.info_outline,
              title: 'À propos / Confidentialité',
              subtitle: 'noklyr.web.app — local-first, aucune télémétrie',
              onTap: () => _push(context, const _AboutPage()),
            ),
            const SizedBox(height: 18),
            Text(
              'Tout est stocké localement dans le coffre chiffré de l’app.',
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

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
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
            Icon(Icons.chevron_right, size: 18, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// Liste des assistants + création/édition via l'écran existant.
class _AssistantsPage extends StatelessWidget {
  const _AssistantsPage({required this.viewModel});

  final AgentViewModel viewModel;

  void _openEditor(BuildContext context, {AgentEndpoint? initial}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddAgentEndpointView(
          viewModel: viewModel,
          initialEndpoint: initial,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assistants'),
        actions: [
          IconButton(
            tooltip: 'Nouvel assistant',
            onPressed: () => _openEditor(context),
            icon: const Icon(Icons.add, size: 22),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            final endpoints = viewModel.endpoints;
            if (endpoints.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.smart_toy_outlined,
                        size: 30,
                        color: NoklyrTheme.semantic(context).accent,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Aucun assistant',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Ajoute un fournisseur (OpenAI, DeepSeek, Ollama, '
                        'gateway…) pour discuter avec l’agent.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _openEditor(context),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Nouvel assistant'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final selectedId = viewModel.selectedEndpoint?.id;
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              itemCount: endpoints.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final ep = endpoints[index];
                final isDefault = ep.id == selectedId;
                return NoklyrSurfaceCard(
                  onTap: () => viewModel.setDefaultEndpoint(ep.id),
                  child: Row(
                    children: [
                      Icon(
                        Icons.smart_toy_outlined,
                        size: 18,
                        color: NoklyrTheme.semantic(context).accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ep.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${ep.kind.label} · ${ep.model?.isNotEmpty == true ? ep.model : 'modèle auto'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 10.5,
                              ).copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (isDefault)
                        const NoklyrStatusPill(
                          label: 'Défaut',
                          tone: NoklyrTone.accent,
                        ),
                      IconButton(
                        tooltip: 'Modifier',
                        onPressed: () => _openEditor(context, initial: ep),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _AppearancePage extends StatelessWidget {
  const _AppearancePage({required this.controller});

  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Thème / Apparence')),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const NoklyrSectionHeader(title: 'Mode d’affichage'),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode_outlined, size: 16),
                      label: Text('Sombre'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode_outlined, size: 16),
                      label: Text('Clair'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.settings_suggest_outlined, size: 16),
                      label: Text('Système'),
                    ),
                  ],
                  selected: {controller.mode},
                  onSelectionChanged: (selection) =>
                      controller.setMode(selection.first),
                ),
                const SizedBox(height: 12),
                Text(
                  'Le thème monochrome Noklyr reste identique dans les deux '
                  'modes : seules les surfaces et la luminosité changent.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AboutPage extends StatelessWidget {
  const _AboutPage();

  static const String privacyUrl = 'https://noklyr.web.app';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('À propos')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const NoklyrSectionHeader(title: 'Noklyr'),
            NoklyrSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cockpit local-first pour assistants, fichiers et serveurs.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 10),
                  SelectableText(
                    privacyUrl,
                    style: NoklyrTheme.monoStyle(context, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        const ClipboardData(text: privacyUrl),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Lien copié.')),
                      );
                    },
                    icon: const Icon(Icons.link, size: 16),
                    label: const Text('Copier le lien'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Confidentialité : conversations, clés et fichiers restent sur cet '
              'appareil. Les appels réseau partent uniquement vers les '
              'fournisseurs et serveurs que tu configures.',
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
