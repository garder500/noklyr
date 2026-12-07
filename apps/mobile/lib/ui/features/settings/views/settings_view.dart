import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/app_update_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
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
    this.localeController,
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
    this.packageManagerService,
    this.cockpitRepository,
    this.appUpdateService,
  });

  final ThemeController themeController;
  final LocaleController? localeController;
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
  final PackageManagerService? packageManagerService;
  final CockpitRepository? cockpitRepository;
  final AppUpdateService? appUpdateService;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            NoklyrSectionHeader(title: l10n.settingsSectionAssistants),
            _SettingsTile(
              icon: Icons.smart_toy_outlined,
              title: l10n.settingsAssistantsTitle,
              subtitle: l10n.settingsAssistantsSubtitle,
              onTap: () => _push(context, _AssistantsPage(viewModel: agentViewModel)),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.cable_outlined,
              title: l10n.settingsMcpTitle,
              subtitle: l10n.settingsMcpSubtitle,
              onTap: () => _push(
                context,
                ExternalMcpServersView(viewModel: agentViewModel),
              ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.folder_outlined,
              title: l10n.settingsProjectsTitle,
              subtitle: l10n.settingsProjectsSubtitle,
              badge: projectStore == null ? l10n.statusUnavailable : null,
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
            NoklyrSectionHeader(title: l10n.settingsSectionData),
            _SettingsTile(
              icon: Icons.shield_outlined,
              title: l10n.settingsVaultTitle,
              subtitle: l10n.settingsVaultSubtitle,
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
                  packageManagerService: packageManagerService,
                  agentViewModel: agentViewModel,
                  cockpitRepository: cockpitRepository,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.schedule_outlined,
              title: l10n.settingsAutomationsTitle,
              subtitle: l10n.settingsAutomationsSubtitle,
              onTap: () => _push(
                context,
                AutomationsView(
                  viewModel: automationsViewModel,
                  nodesViewModel: nodesViewModel,
                ),
              ),
            ),
            const SizedBox(height: 18),
            NoklyrSectionHeader(title: l10n.settingsSectionSystem),
            _SettingsTile(
              icon: Icons.memory_outlined,
              title: l10n.settingsSandboxTitle,
              subtitle: l10n.settingsSandboxSubtitle,
              badge: runtimeManager == null ? l10n.statusUnavailable : null,
              onTap: runtimeManager == null
                  ? null
                  : () => _push(
                      context,
                      SandboxRuntimesView(
                        runtimeManager: runtimeManager,
                        scriptRunner: scriptRunnerService,
                        packageManager:
                            packageManagerService ??
                            agentViewModel.toolsRegistry.packageManager,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              icon: Icons.brightness_6_outlined,
              title: l10n.settingsAppearanceTitle,
              subtitle: l10n.settingsAppearanceSubtitle,
              onTap: () => _push(context, _AppearancePage(controller: themeController)),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              key: const Key('settings-language-tile'),
              icon: Icons.language_outlined,
              title: l10n.settingsLanguageTitle,
              subtitle: l10n.settingsLanguageSubtitle,
              badge: localeController?.locale?.languageCode.toUpperCase() ??
                  l10n.settingsLanguageSystem,
              onTap: localeController == null
                  ? null
                  : () => _push(
                      context,
                      _LanguagePage(controller: localeController!),
                    ),
            ),
            const SizedBox(height: 8),
            _SettingsTile(
              key: const Key('settings-about-tile'),
              icon: Icons.info_outline,
              title: l10n.settingsAboutTitle,
              subtitle: l10n.settingsAboutSubtitle,
              onTap: () => _push(
                context,
                _AboutPage(appUpdateService: appUpdateService),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              l10n.settingsFooterVault,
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
    super.key,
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
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsAssistantsTitle),
        actions: [
          IconButton(
            tooltip: l10n.assistantsNew,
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
                        l10n.assistantsNoEndpointTitle,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.assistantsNoEndpointSubtitle,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _openEditor(context),
                        icon: const Icon(Icons.add, size: 16),
                        label: Text(l10n.assistantsNew),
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
                              '${ep.kind.label} · ${ep.model?.isNotEmpty == true ? ep.model : context.tr('modèle auto', 'auto model')}',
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
                        NoklyrStatusPill(
                          label: context.tr('Défaut', 'Default'),
                          tone: NoklyrTone.accent,
                        ),
                      IconButton(
                        tooltip: l10n.actionEdit,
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
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsAppearanceTitle)),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                NoklyrSectionHeader(
                  title: context.tr('Mode d’affichage', 'Display mode'),
                ),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: const Icon(Icons.dark_mode_outlined, size: 16),
                      label: Text(context.tr('Sombre', 'Dark')),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: const Icon(Icons.light_mode_outlined, size: 16),
                      label: Text(context.tr('Clair', 'Light')),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: const Icon(Icons.settings_suggest_outlined, size: 16),
                      label: Text(l10n.settingsLanguageSystem),
                    ),
                  ],
                  selected: {controller.mode},
                  onSelectionChanged: (selection) =>
                      controller.setMode(selection.first),
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'Le thème monochrome Noklyr reste identique dans les deux modes : seules les surfaces et la luminosité changent.',
                    'Noklyr’s monochrome aesthetic stays identical in both modes: only surface tones and brightness change.',
                  ),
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

class _LanguagePage extends StatelessWidget {
  const _LanguagePage({required this.controller});

  final LocaleController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsLanguageTitle)),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final current = controller.locale?.languageCode ?? 'system';
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                NoklyrSectionHeader(
                  title: context.tr('Langue de l’interface', 'Interface language'),
                ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: 'system',
                      label: Text(
                        l10n.settingsLanguageSystem,
                        key: const Key('settings-locale-system'),
                      ),
                    ),
                    ButtonSegment(
                      value: 'fr',
                      label: Text(
                        l10n.settingsLanguageFrench,
                        key: const Key('settings-locale-fr'),
                      ),
                    ),
                    ButtonSegment(
                      value: 'en',
                      label: Text(
                        l10n.settingsLanguageEnglish,
                        key: const Key('settings-locale-en'),
                      ),
                    ),
                  ],
                  selected: {current},
                  onSelectionChanged: (selection) {
                    final code = selection.first;
                    controller.setLocale(
                      code == 'system' ? null : Locale(code),
                    );
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'Appliqué immédiatement sans redémarrage, y compris pour la dictée vocale et le formatage des dates.',
                    'Applied immediately without restart, including voice dictation locale and date formatting.',
                  ),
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
  const _AboutPage({this.appUpdateService});

  final AppUpdateService? appUpdateService;
  static const String privacyUrl = 'https://noklyr.web.app';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('À propos', 'About'))),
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
                    context.tr(
                      'Cockpit local-first pour assistants, fichiers et serveurs.',
                      'Local-first mobile cockpit for AI assistants, files, and servers.',
                    ),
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
                        SnackBar(
                          content: Text(
                            context.tr('Lien copié.', 'Link copied.'),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.link, size: 16),
                    label: Text(
                      context.tr('Copier le lien', 'Copy link'),
                    ),
                  ),
                ],
              ),
            ),
            if (appUpdateService != null) ...[
              const SizedBox(height: 18),
              NoklyrSectionHeader(title: l10n.appUpdateSectionTitle),
              ListenableBuilder(
                listenable: appUpdateService!,
                builder: (ctx, _) {
                  final svc = appUpdateService!;
                  final statusText = switch (svc.status) {
                    AppUpdateStatus.idle => l10n.appUpdateCurrentVersion(
                      svc.installedVersionName,
                    ),
                    AppUpdateStatus.checking => l10n.appUpdateChecking,
                    AppUpdateStatus.upToDate => l10n.appUpdateUpToDate,
                    AppUpdateStatus.available => l10n.appUpdateAvailableBanner,
                    AppUpdateStatus.downloading => l10n.appUpdateDownloading,
                    AppUpdateStatus.downloaded => l10n.appUpdateReadyBanner,
                    AppUpdateStatus.unsupported => l10n.appUpdateUnavailable,
                    AppUpdateStatus.error =>
                      svc.lastError ?? l10n.appUpdateUnavailable,
                  };
                  return NoklyrSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.appUpdateCurrentVersion(
                            svc.installedVersionName,
                          ),
                          style: NoklyrTheme.monoStyle(ctx, fontSize: 12)
                              .copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          statusText,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (svc.status == AppUpdateStatus.downloading) ...[
                          const SizedBox(height: 10),
                          LinearProgressIndicator(value: svc.downloadProgress),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (svc.status == AppUpdateStatus.available)
                              FilledButton.icon(
                                onPressed: svc.startFlexibleUpdate,
                                icon: const Icon(
                                  Icons.system_update_outlined,
                                  size: 16,
                                ),
                                label: Text(l10n.appUpdateInstallNow),
                              )
                            else if (svc.status == AppUpdateStatus.downloaded)
                              FilledButton.icon(
                                onPressed: svc.completeUpdate,
                                icon: const Icon(
                                  Icons.restart_alt_rounded,
                                  size: 16,
                                ),
                                label: Text(l10n.appUpdateRestartNow),
                              )
                            else
                              OutlinedButton.icon(
                                onPressed: svc.status == AppUpdateStatus.checking
                                    ? null
                                    : () => svc.checkForUpdate(silent: false),
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: Text(l10n.appUpdateCheckButton),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 16),
            Text(
              context.tr(
                'Confidentialité : conversations, clés et fichiers restent sur cet appareil. Les appels réseau partent uniquement vers les fournisseurs et serveurs que tu configures.',
                'Privacy: conversations, keys, and files stay on this device. Network requests only go to the providers and servers you configure.',
              ),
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
