import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fr'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Noklyr'**
  String get appTitle;

  /// No description provided for @navAgent.
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get navAgent;

  /// No description provided for @navWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get navWorkspace;

  /// No description provided for @navInfra.
  ///
  /// In en, this message translates to:
  /// **'Infra'**
  String get navInfra;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get actionSaving;

  /// No description provided for @actionSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get actionSaved;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get actionAdd;

  /// No description provided for @actionCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get actionCreate;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get actionRename;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// No description provided for @actionCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get actionCopy;

  /// No description provided for @actionCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get actionCopied;

  /// No description provided for @actionSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get actionSearch;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get actionNext;

  /// No description provided for @actionFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get actionFinish;

  /// No description provided for @actionSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get actionSkip;

  /// No description provided for @actionOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get actionOpen;

  /// No description provided for @actionInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get actionInstall;

  /// No description provided for @actionEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get actionEnable;

  /// No description provided for @actionDisable.
  ///
  /// In en, this message translates to:
  /// **'Disable'**
  String get actionDisable;

  /// No description provided for @actionAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get actionAllow;

  /// No description provided for @actionDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get actionDeny;

  /// No description provided for @actionApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get actionApprove;

  /// No description provided for @actionStay.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get actionStay;

  /// No description provided for @actionDiscard.
  ///
  /// In en, this message translates to:
  /// **'Leave without saving'**
  String get actionDiscard;

  /// No description provided for @statusEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get statusEnabled;

  /// No description provided for @statusDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get statusDisabled;

  /// No description provided for @statusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get statusActive;

  /// No description provided for @statusActivate.
  ///
  /// In en, this message translates to:
  /// **'Activate'**
  String get statusActivate;

  /// No description provided for @statusOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get statusOffline;

  /// No description provided for @statusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get statusUnavailable;

  /// No description provided for @statusModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get statusModified;

  /// No description provided for @statusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get statusConnected;

  /// No description provided for @statusLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get statusLoading;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSectionAssistants.
  ///
  /// In en, this message translates to:
  /// **'Assistants & Connections'**
  String get settingsSectionAssistants;

  /// No description provided for @settingsAssistantsTitle.
  ///
  /// In en, this message translates to:
  /// **'Assistants'**
  String get settingsAssistantsTitle;

  /// No description provided for @settingsAssistantsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Providers, models, default assistant'**
  String get settingsAssistantsSubtitle;

  /// No description provided for @settingsMcpTitle.
  ///
  /// In en, this message translates to:
  /// **'MCP & OAuth Servers'**
  String get settingsMcpTitle;

  /// No description provided for @settingsMcpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Remote servers, tokens & synchronization'**
  String get settingsMcpSubtitle;

  /// No description provided for @settingsProjectsTitle.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get settingsProjectsTitle;

  /// No description provided for @settingsProjectsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'SSH / S3 / Companion access, MCP, native tools & rules'**
  String get settingsProjectsSubtitle;

  /// No description provided for @settingsSectionData.
  ///
  /// In en, this message translates to:
  /// **'Data & Automations'**
  String get settingsSectionData;

  /// No description provided for @settingsVaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Keys & Secrets'**
  String get settingsVaultTitle;

  /// No description provided for @settingsVaultSubtitle.
  ///
  /// In en, this message translates to:
  /// **'SSH keys, MCP peers, business APIs, connectors'**
  String get settingsVaultSubtitle;

  /// No description provided for @settingsAutomationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Automations'**
  String get settingsAutomationsTitle;

  /// No description provided for @settingsAutomationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reminders & background loops (SSH / prompts)'**
  String get settingsAutomationsSubtitle;

  /// No description provided for @settingsSectionSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsSectionSystem;

  /// No description provided for @settingsSandboxTitle.
  ///
  /// In en, this message translates to:
  /// **'Sandbox Runtimes'**
  String get settingsSandboxTitle;

  /// No description provided for @settingsSandboxSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Pyodide WASM, offline packages & on-demand install'**
  String get settingsSandboxSubtitle;

  /// No description provided for @settingsAppearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Theme / Appearance'**
  String get settingsAppearanceTitle;

  /// No description provided for @settingsAppearanceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Dark, light, or system mode'**
  String get settingsAppearanceSubtitle;

  /// No description provided for @settingsLanguageTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// No description provided for @settingsLanguageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'System, Français, English'**
  String get settingsLanguageSubtitle;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageFrench.
  ///
  /// In en, this message translates to:
  /// **'Français'**
  String get settingsLanguageFrench;

  /// No description provided for @settingsLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// No description provided for @settingsAboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About / Privacy'**
  String get settingsAboutTitle;

  /// No description provided for @settingsAboutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'noklyr.web.app — local-first, zero telemetry'**
  String get settingsAboutSubtitle;

  /// No description provided for @settingsFooterVault.
  ///
  /// In en, this message translates to:
  /// **'Everything is stored locally in the app’s encrypted vault.'**
  String get settingsFooterVault;

  /// No description provided for @themeModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark (Obsidian)'**
  String get themeModeDark;

  /// No description provided for @themeModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light (Gallery)'**
  String get themeModeLight;

  /// No description provided for @themeModeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get themeModeSystem;

  /// No description provided for @assistantsNoEndpointTitle.
  ///
  /// In en, this message translates to:
  /// **'No assistant'**
  String get assistantsNoEndpointTitle;

  /// No description provided for @assistantsNoEndpointSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add a provider (OpenAI, DeepSeek, Ollama, gateway…) to chat with the agent.'**
  String get assistantsNoEndpointSubtitle;

  /// No description provided for @assistantsNew.
  ///
  /// In en, this message translates to:
  /// **'New assistant'**
  String get assistantsNew;

  /// No description provided for @assistantsSetDefault.
  ///
  /// In en, this message translates to:
  /// **'Set as default assistant'**
  String get assistantsSetDefault;

  /// No description provided for @assistantsIsDefault.
  ///
  /// In en, this message translates to:
  /// **'Default assistant'**
  String get assistantsIsDefault;

  /// No description provided for @onboardingStep.
  ///
  /// In en, this message translates to:
  /// **'Step {current} / {total}'**
  String onboardingStep(int current, int total);

  /// No description provided for @onboardingStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Noklyr, your local-first cockpit'**
  String get onboardingStep1Title;

  /// No description provided for @onboardingStep1Body.
  ///
  /// In en, this message translates to:
  /// **'Manage your SSH nodes, S3 buckets, and encrypted secrets on your phone without third-party clouds.'**
  String get onboardingStep1Body;

  /// No description provided for @onboardingStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Connect your first assistant'**
  String get onboardingStep2Title;

  /// No description provided for @onboardingStep2Body.
  ///
  /// In en, this message translates to:
  /// **'Bring your own key (OpenAI, Anthropic, DeepSeek, Ollama) or run an embedded model offline.'**
  String get onboardingStep2Body;

  /// No description provided for @onboardingStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Workspace & Infra'**
  String get onboardingStep3Title;

  /// No description provided for @onboardingStep3Body.
  ///
  /// In en, this message translates to:
  /// **'Organize SOUL, Skills, Projects, and Mini-Tools in Workspace, and your servers in Infra.'**
  String get onboardingStep3Body;

  /// No description provided for @codeEditorLint.
  ///
  /// In en, this message translates to:
  /// **'Lint'**
  String get codeEditorLint;

  /// No description provided for @codeEditorLines.
  ///
  /// In en, this message translates to:
  /// **'{count} lines'**
  String codeEditorLines(int count);

  /// No description provided for @workspaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get workspaceTitle;

  /// No description provided for @workspaceSectionWork.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get workspaceSectionWork;

  /// No description provided for @workspaceSectionIdentity.
  ///
  /// In en, this message translates to:
  /// **'Identity & Skills'**
  String get workspaceSectionIdentity;

  /// No description provided for @workspaceSectionMiniTools.
  ///
  /// In en, this message translates to:
  /// **'Mini-Tools'**
  String get workspaceSectionMiniTools;

  /// No description provided for @workspaceFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get workspaceFilesTitle;

  /// No description provided for @workspaceFilesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Browse the local workspace (/plans, /skills, …)'**
  String get workspaceFilesSubtitle;

  /// No description provided for @workspaceVfsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'VFS unavailable in this context'**
  String get workspaceVfsUnavailable;

  /// No description provided for @workspaceProjectsTitle.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get workspaceProjectsTitle;

  /// No description provided for @workspaceProjectsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Active context, SSH / S3 / Companion access, MCP & tool rules'**
  String get workspaceProjectsSubtitle;

  /// No description provided for @workspaceCockpitTitle.
  ///
  /// In en, this message translates to:
  /// **'Cockpit'**
  String get workspaceCockpitTitle;

  /// No description provided for @workspaceCockpitSubtitle.
  ///
  /// In en, this message translates to:
  /// **'AI dashboards and charts by project'**
  String get workspaceCockpitSubtitle;

  /// No description provided for @workspacePlansTitle.
  ///
  /// In en, this message translates to:
  /// **'Plans'**
  String get workspacePlansTitle;

  /// No description provided for @workspacePlansSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Markdown plans written by the agent in /plans'**
  String get workspacePlansSubtitle;

  /// No description provided for @workspaceSoulTitle.
  ///
  /// In en, this message translates to:
  /// **'SOUL'**
  String get workspaceSoulTitle;

  /// No description provided for @workspaceSoulSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Cascade /SOUL.md -> project, assembled preview'**
  String get workspaceSoulSubtitle;

  /// No description provided for @workspaceSkillsTitle.
  ///
  /// In en, this message translates to:
  /// **'Skills'**
  String get workspaceSkillsTitle;

  /// No description provided for @workspaceSkillsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reusable playbooks /skills/<slug>/SKILL.md'**
  String get workspaceSkillsSubtitle;

  /// No description provided for @workspaceExtensionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Extensions'**
  String get workspaceExtensionsTitle;

  /// No description provided for @workspaceExtensionsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'VFS modules /extensions/<slug>/ (tools, skills, UI)'**
  String get workspaceExtensionsSubtitle;

  /// No description provided for @workspaceFooterNote.
  ///
  /// In en, this message translates to:
  /// **'The workspace lives in the app’s private storage. SSH, S3 & Companion live in the Infra tab.'**
  String get workspaceFooterNote;

  /// No description provided for @agentNoAssistantTitle.
  ///
  /// In en, this message translates to:
  /// **'No assistant configured'**
  String get agentNoAssistantTitle;

  /// No description provided for @agentNoAssistantSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add DeepSeek, Ollama, Anthropic, OpenAI-compatible API, an On-Device Gemma (.task) model, or a Remote Gateway. Link SSH, S3, Web Search, Scripts, and External MCP tools directly on your phone.'**
  String get agentNoAssistantSubtitle;

  /// No description provided for @agentAddAssistantButton.
  ///
  /// In en, this message translates to:
  /// **'+ Add Assistant'**
  String get agentAddAssistantButton;

  /// No description provided for @agentPureChatStatus.
  ///
  /// In en, this message translates to:
  /// **'Pure chat · tools disabled'**
  String get agentPureChatStatus;

  /// No description provided for @agentToolsReadyStatus.
  ///
  /// In en, this message translates to:
  /// **'{count} tools ready'**
  String agentToolsReadyStatus(int count);

  /// No description provided for @composerMessageHint.
  ///
  /// In en, this message translates to:
  /// **'Your message'**
  String get composerMessageHint;

  /// No description provided for @composerOptionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Message options'**
  String get composerOptionsTitle;

  /// No description provided for @composerSectionCapabilities.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get composerSectionCapabilities;

  /// No description provided for @composerToolsEnabled.
  ///
  /// In en, this message translates to:
  /// **'Tools enabled'**
  String get composerToolsEnabled;

  /// No description provided for @composerToolsDisabled.
  ///
  /// In en, this message translates to:
  /// **'Tools disabled (pure chat)'**
  String get composerToolsDisabled;

  /// No description provided for @composerSectionExecutionMode.
  ///
  /// In en, this message translates to:
  /// **'Execution mode'**
  String get composerSectionExecutionMode;

  /// No description provided for @composerSectionToolMode.
  ///
  /// In en, this message translates to:
  /// **'Tool mode'**
  String get composerSectionToolMode;

  /// No description provided for @composerSectionAttachments.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get composerSectionAttachments;

  /// No description provided for @composerAttachmentImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get composerAttachmentImage;

  /// No description provided for @composerAttachmentFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get composerAttachmentFile;

  /// No description provided for @composerVoiceStart.
  ///
  /// In en, this message translates to:
  /// **'Voice dictation'**
  String get composerVoiceStart;

  /// No description provided for @composerVoiceStop.
  ///
  /// In en, this message translates to:
  /// **'Stop dictation'**
  String get composerVoiceStop;

  /// No description provided for @composerMcpServers.
  ///
  /// In en, this message translates to:
  /// **'MCP Servers'**
  String get composerMcpServers;

  /// No description provided for @endpointEnableToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable tools'**
  String get endpointEnableToolsTitle;

  /// No description provided for @endpointEnableToolsLocalSub.
  ///
  /// In en, this message translates to:
  /// **'Disabled = pure conversation with no tool calls (recommended for small on-device models).'**
  String get endpointEnableToolsLocalSub;

  /// No description provided for @endpointEnableToolsRemoteSub.
  ///
  /// In en, this message translates to:
  /// **'Disabled = pure conversation without tools or MCP.'**
  String get endpointEnableToolsRemoteSub;

  /// No description provided for @projectsTitle.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get projectsTitle;

  /// No description provided for @projectsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No project'**
  String get projectsEmptyTitle;

  /// No description provided for @projectsEmptyBadge.
  ///
  /// In en, this message translates to:
  /// **'Access · MCP · Policies'**
  String get projectsEmptyBadge;

  /// No description provided for @projectsEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Create a project to scope SSH nodes, S3 profiles, MCP servers, and Read / Write / Execute policies for your assistant.'**
  String get projectsEmptySubtitle;

  /// No description provided for @projectsNewButton.
  ///
  /// In en, this message translates to:
  /// **'+ New project'**
  String get projectsNewButton;

  /// No description provided for @projectsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete project?'**
  String get projectsDeleteTitle;

  /// No description provided for @projectsIdentity.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get projectsIdentity;

  /// No description provided for @projectsExecution.
  ///
  /// In en, this message translates to:
  /// **'Execution'**
  String get projectsExecution;

  /// No description provided for @projectsAccess.
  ///
  /// In en, this message translates to:
  /// **'Access'**
  String get projectsAccess;

  /// No description provided for @projectsMcp.
  ///
  /// In en, this message translates to:
  /// **'MCP'**
  String get projectsMcp;

  /// No description provided for @projectsNativeTools.
  ///
  /// In en, this message translates to:
  /// **'Native tools'**
  String get projectsNativeTools;

  /// No description provided for @projectsCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get projectsCategories;

  /// No description provided for @projectsRules.
  ///
  /// In en, this message translates to:
  /// **'Custom rules'**
  String get projectsRules;

  /// No description provided for @mcpTitle.
  ///
  /// In en, this message translates to:
  /// **'External MCP Servers'**
  String get mcpTitle;

  /// No description provided for @mcpAddServer.
  ///
  /// In en, this message translates to:
  /// **'Add MCP Server'**
  String get mcpAddServer;

  /// No description provided for @mcpEditServer.
  ///
  /// In en, this message translates to:
  /// **'Edit Server'**
  String get mcpEditServer;

  /// No description provided for @mcpTestAndDetect.
  ///
  /// In en, this message translates to:
  /// **'Test & Detect Tools'**
  String get mcpTestAndDetect;

  /// No description provided for @mcpOAuthConnect.
  ///
  /// In en, this message translates to:
  /// **'Sign in with OAuth'**
  String get mcpOAuthConnect;

  /// No description provided for @mcpOAuthReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get mcpOAuthReconnect;

  /// No description provided for @mcpOAuthDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get mcpOAuthDisconnect;

  /// No description provided for @sandboxOfflinePackages.
  ///
  /// In en, this message translates to:
  /// **'Offline Packages'**
  String get sandboxOfflinePackages;

  /// No description provided for @sandboxInstallPackage.
  ///
  /// In en, this message translates to:
  /// **'+ Install package'**
  String get sandboxInstallPackage;

  /// No description provided for @extensionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Extensions'**
  String get extensionsTitle;

  /// No description provided for @extensionsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No extension installed'**
  String get extensionsEmptyTitle;

  /// No description provided for @extensionsEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Extensions live in /extensions/<slug>/ with optional tools, skills, and HTML5 UI.'**
  String get extensionsEmptySubtitle;

  /// No description provided for @extensionsImportZip.
  ///
  /// In en, this message translates to:
  /// **'Import .zip'**
  String get extensionsImportZip;

  /// No description provided for @extensionsExportZip.
  ///
  /// In en, this message translates to:
  /// **'Export .zip'**
  String get extensionsExportZip;

  /// No description provided for @sandboxPackagesSection.
  ///
  /// In en, this message translates to:
  /// **'Installed Packages (Python & JS)'**
  String get sandboxPackagesSection;

  /// No description provided for @sandboxPackagesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No offline packages installed yet.'**
  String get sandboxPackagesEmpty;

  /// No description provided for @sandboxPackagesTotalSize.
  ///
  /// In en, this message translates to:
  /// **'{count} packages · {sizeMb} MB'**
  String sandboxPackagesTotalSize(int count, String sizeMb);

  /// No description provided for @sandboxPackageEcosystem.
  ///
  /// In en, this message translates to:
  /// **'Ecosystem'**
  String get sandboxPackageEcosystem;

  /// No description provided for @sandboxPackageEcosystemPython.
  ///
  /// In en, this message translates to:
  /// **'Python (Pyodide)'**
  String get sandboxPackageEcosystemPython;

  /// No description provided for @sandboxPackageEcosystemJs.
  ///
  /// In en, this message translates to:
  /// **'JS / WASM (ESM)'**
  String get sandboxPackageEcosystemJs;

  /// No description provided for @sandboxPackageSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get sandboxPackageSource;

  /// No description provided for @sandboxPackageSourceAuto.
  ///
  /// In en, this message translates to:
  /// **'Registry (Pyodide / PyPI / esm.sh)'**
  String get sandboxPackageSourceAuto;

  /// No description provided for @sandboxPackageSourceCustomUrl.
  ///
  /// In en, this message translates to:
  /// **'Custom HTTPS URL'**
  String get sandboxPackageSourceCustomUrl;

  /// No description provided for @sandboxPackageNameHint.
  ///
  /// In en, this message translates to:
  /// **'Package name (e.g. packaging, dayjs)'**
  String get sandboxPackageNameHint;

  /// No description provided for @sandboxPackageUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://... (.whl/.zip or .js/.mjs/.wasm)'**
  String get sandboxPackageUrlHint;

  /// No description provided for @sandboxPackageSha256Hint.
  ///
  /// In en, this message translates to:
  /// **'Expected SHA-256 (optional)'**
  String get sandboxPackageSha256Hint;

  /// No description provided for @sandboxPackageTargetPreview.
  ///
  /// In en, this message translates to:
  /// **'Target: {registry} ({host}) · {url}'**
  String sandboxPackageTargetPreview(String registry, String host, String url);

  /// No description provided for @sandboxPackageRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove package?'**
  String get sandboxPackageRemoveTitle;

  /// No description provided for @sandboxPackageRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from offline sandbox storage?'**
  String sandboxPackageRemoveConfirm(String name);

  /// No description provided for @sandboxPackageInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing {name}…'**
  String sandboxPackageInstalling(String name);

  /// No description provided for @sandboxPackageInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed {name} ({sizeMb} MB)'**
  String sandboxPackageInstalled(String name, String sizeMb);

  /// No description provided for @sandboxPackageRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}'**
  String sandboxPackageRemoved(String name);

  /// No description provided for @sandboxPackageOrigin.
  ///
  /// In en, this message translates to:
  /// **'Origin: {origin}'**
  String sandboxPackageOrigin(String origin);

  /// No description provided for @extensionsMissingDeps.
  ///
  /// In en, this message translates to:
  /// **'Missing dependencies: {deps}'**
  String extensionsMissingDeps(String deps);

  /// No description provided for @extensionsInstallDeps.
  ///
  /// In en, this message translates to:
  /// **'Install dependencies'**
  String get extensionsInstallDeps;

  /// No description provided for @extensionsInstallingDeps.
  ///
  /// In en, this message translates to:
  /// **'Installing dependencies…'**
  String get extensionsInstallingDeps;

  /// No description provided for @extensionsDepsInstalled.
  ///
  /// In en, this message translates to:
  /// **'All dependencies installed for {name}'**
  String extensionsDepsInstalled(String name);

  /// No description provided for @extensionsOpenUi.
  ///
  /// In en, this message translates to:
  /// **'Open UI'**
  String get extensionsOpenUi;

  /// No description provided for @extensionsOpenCode.
  ///
  /// In en, this message translates to:
  /// **'Open code'**
  String get extensionsOpenCode;

  /// No description provided for @extensionsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete extension?'**
  String get extensionsDeleteTitle;

  /// No description provided for @extensionsDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete /extensions/{slug}/ and all its data? This cannot be undone.'**
  String extensionsDeleteConfirm(String slug);

  /// No description provided for @extensionsImported.
  ///
  /// In en, this message translates to:
  /// **'Extension /{slug} imported'**
  String extensionsImported(String slug);

  /// No description provided for @extensionsExported.
  ///
  /// In en, this message translates to:
  /// **'Extension exported'**
  String get extensionsExported;

  /// No description provided for @extensionsExportSavedVfs.
  ///
  /// In en, this message translates to:
  /// **'Exported to {path}'**
  String extensionsExportSavedVfs(String path);

  /// No description provided for @extensionsToolsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} tools'**
  String extensionsToolsCount(int count);

  /// No description provided for @extensionsHasSkill.
  ///
  /// In en, this message translates to:
  /// **'SKILL.md'**
  String get extensionsHasSkill;

  /// No description provided for @extensionsHasUi.
  ///
  /// In en, this message translates to:
  /// **'HTML5 UI'**
  String get extensionsHasUi;

  /// No description provided for @extensionsReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get extensionsReload;

  /// No description provided for @extensionsAiRouting.
  ///
  /// In en, this message translates to:
  /// **'AI routing'**
  String get extensionsAiRouting;

  /// No description provided for @extensionsToolConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Extension requests tool access'**
  String get extensionsToolConfirmTitle;

  /// No description provided for @extensionsToolConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Extension \"{extensionName}\" wants to call \"{toolName}\".'**
  String extensionsToolConfirmBody(String extensionName, String toolName);

  /// No description provided for @extensionsToolCategory.
  ///
  /// In en, this message translates to:
  /// **'Category: {category}'**
  String extensionsToolCategory(String category);

  /// No description provided for @extensionsToolProject.
  ///
  /// In en, this message translates to:
  /// **'Project: {project}'**
  String extensionsToolProject(String project);

  /// No description provided for @extensionsUnavailableDesktop.
  ///
  /// In en, this message translates to:
  /// **'Extension HTML5 WebView is available on Android.'**
  String get extensionsUnavailableDesktop;

  /// No description provided for @appUpdateSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Updates'**
  String get appUpdateSectionTitle;

  /// No description provided for @appUpdateCurrentVersion.
  ///
  /// In en, this message translates to:
  /// **'Installed version: v{version}'**
  String appUpdateCurrentVersion(String version);

  /// No description provided for @appUpdateCheckButton.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get appUpdateCheckButton;

  /// No description provided for @appUpdateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking Google Play…'**
  String get appUpdateChecking;

  /// No description provided for @appUpdateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Noklyr is up to date.'**
  String get appUpdateUpToDate;

  /// No description provided for @appUpdateAvailableBanner.
  ///
  /// In en, this message translates to:
  /// **'Update available on Google Play'**
  String get appUpdateAvailableBanner;

  /// No description provided for @appUpdateInstallNow.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get appUpdateInstallNow;

  /// No description provided for @appUpdateDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading update…'**
  String get appUpdateDownloading;

  /// No description provided for @appUpdateReadyBanner.
  ///
  /// In en, this message translates to:
  /// **'Update downloaded — restart to install'**
  String get appUpdateReadyBanner;

  /// No description provided for @appUpdateRestartNow.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get appUpdateRestartNow;

  /// No description provided for @appUpdateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Automatic updates require installation from Google Play Store.'**
  String get appUpdateUnavailable;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
