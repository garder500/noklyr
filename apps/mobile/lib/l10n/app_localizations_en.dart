// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Noklyr';

  @override
  String get navAgent => 'Agent';

  @override
  String get navWorkspace => 'Workspace';

  @override
  String get navInfra => 'Infra';

  @override
  String get navSettings => 'Settings';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionSave => 'Save';

  @override
  String get actionSaving => 'Saving…';

  @override
  String get actionSaved => 'Saved';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get actionClose => 'Close';

  @override
  String get actionAdd => 'Add';

  @override
  String get actionCreate => 'Create';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionRename => 'Rename';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionCopy => 'Copy';

  @override
  String get actionCopied => 'Copied';

  @override
  String get actionSearch => 'Search';

  @override
  String get actionBack => 'Back';

  @override
  String get actionNext => 'Next';

  @override
  String get actionFinish => 'Finish';

  @override
  String get actionSkip => 'Skip';

  @override
  String get actionOpen => 'Open';

  @override
  String get actionInstall => 'Install';

  @override
  String get actionEnable => 'Enable';

  @override
  String get actionDisable => 'Disable';

  @override
  String get actionAllow => 'Allow';

  @override
  String get actionDeny => 'Deny';

  @override
  String get actionApprove => 'Approve';

  @override
  String get actionStay => 'Stay';

  @override
  String get actionDiscard => 'Leave without saving';

  @override
  String get statusEnabled => 'Enabled';

  @override
  String get statusDisabled => 'Disabled';

  @override
  String get statusActive => 'Active';

  @override
  String get statusActivate => 'Activate';

  @override
  String get statusOffline => 'Offline';

  @override
  String get statusUnavailable => 'Unavailable';

  @override
  String get statusModified => 'Modified';

  @override
  String get statusConnected => 'Connected';

  @override
  String get statusLoading => 'Loading…';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionAssistants => 'Assistants & Connections';

  @override
  String get settingsAssistantsTitle => 'Assistants';

  @override
  String get settingsAssistantsSubtitle =>
      'Providers, models, default assistant';

  @override
  String get settingsMcpTitle => 'MCP & OAuth Servers';

  @override
  String get settingsMcpSubtitle => 'Remote servers, tokens & synchronization';

  @override
  String get settingsProjectsTitle => 'Projects';

  @override
  String get settingsProjectsSubtitle =>
      'SSH / S3 / Companion access, MCP, native tools & rules';

  @override
  String get settingsSectionData => 'Data & Automations';

  @override
  String get settingsVaultTitle => 'Keys & Secrets';

  @override
  String get settingsVaultSubtitle =>
      'SSH keys, MCP peers, business APIs, connectors';

  @override
  String get settingsAutomationsTitle => 'Automations';

  @override
  String get settingsAutomationsSubtitle =>
      'Reminders & background loops (SSH / prompts)';

  @override
  String get settingsSectionSystem => 'System';

  @override
  String get settingsSandboxTitle => 'Sandbox Runtimes';

  @override
  String get settingsSandboxSubtitle =>
      'Pyodide WASM, offline packages & on-demand install';

  @override
  String get settingsAppearanceTitle => 'Theme / Appearance';

  @override
  String get settingsAppearanceSubtitle => 'Dark, light, or system mode';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLanguageSubtitle => 'System, Français, English';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsLanguageFrench => 'Français';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsAboutTitle => 'About / Privacy';

  @override
  String get settingsAboutSubtitle =>
      'noklyr.web.app — local-first, zero telemetry';

  @override
  String get settingsFooterVault =>
      'Everything is stored locally in the app’s encrypted vault.';

  @override
  String get themeModeDark => 'Dark (Obsidian)';

  @override
  String get themeModeLight => 'Light (Gallery)';

  @override
  String get themeModeSystem => 'Follow system';

  @override
  String get assistantsNoEndpointTitle => 'No assistant';

  @override
  String get assistantsNoEndpointSubtitle =>
      'Add a provider (OpenAI, DeepSeek, Ollama, gateway…) to chat with the agent.';

  @override
  String get assistantsNew => 'New assistant';

  @override
  String get assistantsSetDefault => 'Set as default assistant';

  @override
  String get assistantsIsDefault => 'Default assistant';

  @override
  String onboardingStep(int current, int total) {
    return 'Step $current / $total';
  }

  @override
  String get onboardingStep1Title => 'Noklyr, your local-first cockpit';

  @override
  String get onboardingStep1Body =>
      'Manage your SSH nodes, S3 buckets, and encrypted secrets on your phone without third-party clouds.';

  @override
  String get onboardingStep2Title => 'Connect your first assistant';

  @override
  String get onboardingStep2Body =>
      'Bring your own key (OpenAI, Anthropic, DeepSeek, Ollama) or run an embedded model offline.';

  @override
  String get onboardingStep3Title => 'Workspace & Infra';

  @override
  String get onboardingStep3Body =>
      'Organize SOUL, Skills, Projects, and Mini-Tools in Workspace, and your servers in Infra.';

  @override
  String get codeEditorLint => 'Lint';

  @override
  String codeEditorLines(int count) {
    return '$count lines';
  }

  @override
  String get workspaceTitle => 'Workspace';

  @override
  String get workspaceSectionWork => 'Workspace';

  @override
  String get workspaceSectionIdentity => 'Identity & Skills';

  @override
  String get workspaceSectionMiniTools => 'Mini-Tools';

  @override
  String get workspaceFilesTitle => 'Files';

  @override
  String get workspaceFilesSubtitle =>
      'Browse the local workspace (/plans, /skills, …)';

  @override
  String get workspaceVfsUnavailable => 'VFS unavailable in this context';

  @override
  String get workspaceProjectsTitle => 'Projects';

  @override
  String get workspaceProjectsSubtitle =>
      'Active context, SSH / S3 / Companion access, MCP & tool rules';

  @override
  String get workspaceCockpitTitle => 'Cockpit';

  @override
  String get workspaceCockpitSubtitle => 'AI dashboards and charts by project';

  @override
  String get workspacePlansTitle => 'Plans';

  @override
  String get workspacePlansSubtitle =>
      'Markdown plans written by the agent in /plans';

  @override
  String get workspaceSoulTitle => 'SOUL';

  @override
  String get workspaceSoulSubtitle =>
      'Cascade /SOUL.md -> project, assembled preview';

  @override
  String get workspaceSkillsTitle => 'Skills';

  @override
  String get workspaceSkillsSubtitle =>
      'Reusable playbooks /skills/<slug>/SKILL.md';

  @override
  String get workspaceExtensionsTitle => 'Extensions';

  @override
  String get workspaceExtensionsSubtitle =>
      'VFS modules /extensions/<slug>/ (tools, skills, UI)';

  @override
  String get workspaceFooterNote =>
      'The workspace lives in the app’s private storage. SSH, S3 & Companion live in the Infra tab.';

  @override
  String get agentNoAssistantTitle => 'No assistant configured';

  @override
  String get agentNoAssistantSubtitle =>
      'Add DeepSeek, Ollama, Anthropic, OpenAI-compatible API, an On-Device Gemma (.task) model, or a Remote Gateway. Link SSH, S3, Web Search, Scripts, and External MCP tools directly on your phone.';

  @override
  String get agentAddAssistantButton => '+ Add Assistant';

  @override
  String get agentPureChatStatus => 'Pure chat · tools disabled';

  @override
  String agentToolsReadyStatus(int count) {
    return '$count tools ready';
  }

  @override
  String get composerMessageHint => 'Your message';

  @override
  String get composerOptionsTitle => 'Message options';

  @override
  String get composerSectionCapabilities => 'Capabilities';

  @override
  String get composerToolsEnabled => 'Tools enabled';

  @override
  String get composerToolsDisabled => 'Tools disabled (pure chat)';

  @override
  String get composerSectionExecutionMode => 'Execution mode';

  @override
  String get composerSectionToolMode => 'Tool mode';

  @override
  String get composerSectionAttachments => 'Attachments';

  @override
  String get composerAttachmentImage => 'Image';

  @override
  String get composerAttachmentFile => 'File';

  @override
  String get composerVoiceStart => 'Voice dictation';

  @override
  String get composerVoiceStop => 'Stop dictation';

  @override
  String get composerMcpServers => 'MCP Servers';

  @override
  String get endpointEnableToolsTitle => 'Enable tools';

  @override
  String get endpointEnableToolsLocalSub =>
      'Disabled = pure conversation with no tool calls (recommended for small on-device models).';

  @override
  String get endpointEnableToolsRemoteSub =>
      'Disabled = pure conversation without tools or MCP.';

  @override
  String get projectsTitle => 'Projects';

  @override
  String get projectsEmptyTitle => 'No project';

  @override
  String get projectsEmptyBadge => 'Access · MCP · Policies';

  @override
  String get projectsEmptySubtitle =>
      'Create a project to scope SSH nodes, S3 profiles, MCP servers, and Read / Write / Execute policies for your assistant.';

  @override
  String get projectsNewButton => '+ New project';

  @override
  String get projectsDeleteTitle => 'Delete project?';

  @override
  String get projectsIdentity => 'Identity';

  @override
  String get projectsExecution => 'Execution';

  @override
  String get projectsAccess => 'Access';

  @override
  String get projectsMcp => 'MCP';

  @override
  String get projectsNativeTools => 'Native tools';

  @override
  String get projectsCategories => 'Categories';

  @override
  String get projectsRules => 'Custom rules';

  @override
  String get mcpTitle => 'External MCP Servers';

  @override
  String get mcpAddServer => 'Add MCP Server';

  @override
  String get mcpEditServer => 'Edit Server';

  @override
  String get mcpTestAndDetect => 'Test & Detect Tools';

  @override
  String get mcpOAuthConnect => 'Sign in with OAuth';

  @override
  String get mcpOAuthReconnect => 'Reconnect';

  @override
  String get mcpOAuthDisconnect => 'Disconnect';

  @override
  String get sandboxOfflinePackages => 'Offline Packages';

  @override
  String get sandboxInstallPackage => '+ Install package';

  @override
  String get extensionsTitle => 'Extensions';

  @override
  String get extensionsEmptyTitle => 'No extension installed';

  @override
  String get extensionsEmptySubtitle =>
      'Extensions live in /extensions/<slug>/ with optional tools, skills, and HTML5 UI.';

  @override
  String get extensionsImportZip => 'Import .zip';

  @override
  String get extensionsExportZip => 'Export .zip';

  @override
  String get sandboxPackagesSection => 'Installed Packages (Python & JS)';

  @override
  String get sandboxPackagesEmpty => 'No offline packages installed yet.';

  @override
  String sandboxPackagesTotalSize(int count, String sizeMb) {
    return '$count packages · $sizeMb MB';
  }

  @override
  String get sandboxPackageEcosystem => 'Ecosystem';

  @override
  String get sandboxPackageEcosystemPython => 'Python (Pyodide)';

  @override
  String get sandboxPackageEcosystemJs => 'JS / WASM (ESM)';

  @override
  String get sandboxPackageSource => 'Source';

  @override
  String get sandboxPackageSourceAuto => 'Registry (Pyodide / PyPI / esm.sh)';

  @override
  String get sandboxPackageSourceCustomUrl => 'Custom HTTPS URL';

  @override
  String get sandboxPackageNameHint => 'Package name (e.g. packaging, dayjs)';

  @override
  String get sandboxPackageUrlHint =>
      'https://... (.whl/.zip or .js/.mjs/.wasm)';

  @override
  String get sandboxPackageSha256Hint => 'Expected SHA-256 (optional)';

  @override
  String sandboxPackageTargetPreview(String registry, String host, String url) {
    return 'Target: $registry ($host) · $url';
  }

  @override
  String get sandboxPackageRemoveTitle => 'Remove package?';

  @override
  String sandboxPackageRemoveConfirm(String name) {
    return 'Remove $name from offline sandbox storage?';
  }

  @override
  String sandboxPackageInstalling(String name) {
    return 'Installing $name…';
  }

  @override
  String sandboxPackageInstalled(String name, String sizeMb) {
    return 'Installed $name ($sizeMb MB)';
  }

  @override
  String sandboxPackageRemoved(String name) {
    return 'Removed $name';
  }

  @override
  String sandboxPackageOrigin(String origin) {
    return 'Origin: $origin';
  }

  @override
  String extensionsMissingDeps(String deps) {
    return 'Missing dependencies: $deps';
  }

  @override
  String get extensionsInstallDeps => 'Install dependencies';

  @override
  String get extensionsInstallingDeps => 'Installing dependencies…';

  @override
  String extensionsDepsInstalled(String name) {
    return 'All dependencies installed for $name';
  }

  @override
  String get extensionsOpenUi => 'Open UI';

  @override
  String get extensionsOpenCode => 'Open code';

  @override
  String get extensionsDeleteTitle => 'Delete extension?';

  @override
  String extensionsDeleteConfirm(String slug) {
    return 'Delete /extensions/$slug/ and all its data? This cannot be undone.';
  }

  @override
  String extensionsImported(String slug) {
    return 'Extension /$slug imported';
  }

  @override
  String get extensionsExported => 'Extension exported';

  @override
  String extensionsExportSavedVfs(String path) {
    return 'Exported to $path';
  }

  @override
  String extensionsToolsCount(int count) {
    return '$count tools';
  }

  @override
  String get extensionsHasSkill => 'SKILL.md';

  @override
  String get extensionsHasUi => 'HTML5 UI';

  @override
  String get extensionsReload => 'Reload';

  @override
  String get extensionsAiRouting => 'AI routing';

  @override
  String get extensionsToolConfirmTitle => 'Extension requests tool access';

  @override
  String extensionsToolConfirmBody(String extensionName, String toolName) {
    return 'Extension \"$extensionName\" wants to call \"$toolName\".';
  }

  @override
  String extensionsToolCategory(String category) {
    return 'Category: $category';
  }

  @override
  String extensionsToolProject(String project) {
    return 'Project: $project';
  }

  @override
  String get extensionsUnavailableDesktop =>
      'Extension HTML5 WebView is available on Android.';

  @override
  String get appUpdateSectionTitle => 'Updates';

  @override
  String appUpdateCurrentVersion(String version) {
    return 'Installed version: v$version';
  }

  @override
  String get appUpdateCheckButton => 'Check for updates';

  @override
  String get appUpdateChecking => 'Checking Google Play…';

  @override
  String get appUpdateUpToDate => 'Noklyr is up to date.';

  @override
  String get appUpdateAvailableBanner => 'Update available on Google Play';

  @override
  String get appUpdateInstallNow => 'Update';

  @override
  String get appUpdateDownloading => 'Downloading update…';

  @override
  String get appUpdateReadyBanner => 'Update downloaded — restart to install';

  @override
  String get appUpdateRestartNow => 'Restart';

  @override
  String get appUpdateUnavailable =>
      'Automatic updates require installation from Google Play Store.';
}
