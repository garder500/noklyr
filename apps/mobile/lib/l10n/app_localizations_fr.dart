// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'Noklyr';

  @override
  String get navAgent => 'Agent';

  @override
  String get navWorkspace => 'Workspace';

  @override
  String get navInfra => 'Infra';

  @override
  String get navSettings => 'Réglages';

  @override
  String get actionCancel => 'Annuler';

  @override
  String get actionSave => 'Enregistrer';

  @override
  String get actionSaving => 'Enregistrement…';

  @override
  String get actionSaved => 'Enregistré';

  @override
  String get actionDelete => 'Supprimer';

  @override
  String get actionConfirm => 'Confirmer';

  @override
  String get actionClose => 'Fermer';

  @override
  String get actionAdd => 'Ajouter';

  @override
  String get actionCreate => 'Créer';

  @override
  String get actionEdit => 'Modifier';

  @override
  String get actionRename => 'Renommer';

  @override
  String get actionRetry => 'Réessayer';

  @override
  String get actionRefresh => 'Rafraîchir';

  @override
  String get actionCopy => 'Copier';

  @override
  String get actionCopied => 'Copié';

  @override
  String get actionSearch => 'Rechercher';

  @override
  String get actionBack => 'Retour';

  @override
  String get actionNext => 'Suivant';

  @override
  String get actionFinish => 'Terminer';

  @override
  String get actionSkip => 'Passer';

  @override
  String get actionOpen => 'Ouvrir';

  @override
  String get actionInstall => 'Installer';

  @override
  String get actionEnable => 'Activer';

  @override
  String get actionDisable => 'Désactiver';

  @override
  String get actionAllow => 'Autoriser';

  @override
  String get actionDeny => 'Refuser';

  @override
  String get actionApprove => 'Approuver';

  @override
  String get actionStay => 'Rester';

  @override
  String get actionDiscard => 'Quitter sans enregistrer';

  @override
  String get statusEnabled => 'Actif';

  @override
  String get statusDisabled => 'Désactivé';

  @override
  String get statusActive => 'Actif';

  @override
  String get statusActivate => 'Activer';

  @override
  String get statusOffline => 'Hors ligne';

  @override
  String get statusUnavailable => 'Indisponible';

  @override
  String get statusModified => 'Modifié';

  @override
  String get statusConnected => 'Connecté';

  @override
  String get statusLoading => 'Chargement…';

  @override
  String get settingsTitle => 'Réglages';

  @override
  String get settingsSectionAssistants => 'Assistants & connexions';

  @override
  String get settingsAssistantsTitle => 'Assistants';

  @override
  String get settingsAssistantsSubtitle =>
      'Fournisseurs, modèles, assistant par défaut';

  @override
  String get settingsMcpTitle => 'Serveurs MCP & OAuth';

  @override
  String get settingsMcpSubtitle =>
      'Serveurs distants, jetons et synchronisation';

  @override
  String get settingsProjectsTitle => 'Projets';

  @override
  String get settingsProjectsSubtitle =>
      'Accès SSH / S3 / Companion, MCP, outils natifs et règles d’outils';

  @override
  String get settingsSectionData => 'Données & automatisations';

  @override
  String get settingsVaultTitle => 'Clés & secrets';

  @override
  String get settingsVaultSubtitle =>
      'Clés SSH, peers MCP, APIs business, connecteurs';

  @override
  String get settingsAutomationsTitle => 'Automations';

  @override
  String get settingsAutomationsSubtitle =>
      'Rappels et boucles de fond (SSH / prompts)';

  @override
  String get settingsSectionSystem => 'Système';

  @override
  String get settingsSandboxTitle => 'Runtimes sandbox';

  @override
  String get settingsSandboxSubtitle =>
      'Pyodide WASM, packages hors ligne et installation à la demande';

  @override
  String get settingsAppearanceTitle => 'Thème / Apparence';

  @override
  String get settingsAppearanceSubtitle => 'Mode sombre, clair ou système';

  @override
  String get settingsLanguageTitle => 'Langue';

  @override
  String get settingsLanguageSubtitle => 'Système, Français, English';

  @override
  String get settingsLanguageSystem => 'Système';

  @override
  String get settingsLanguageFrench => 'Français';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsAboutTitle => 'À propos / Confidentialité';

  @override
  String get settingsAboutSubtitle =>
      'noklyr.web.app — local-first, aucune télémétrie';

  @override
  String get settingsFooterVault =>
      'Tout est stocké localement dans le coffre chiffré de l’app.';

  @override
  String get themeModeDark => 'Sombre (Obsidian)';

  @override
  String get themeModeLight => 'Clair (Gallery)';

  @override
  String get themeModeSystem => 'Suivre le système';

  @override
  String get assistantsNoEndpointTitle => 'Aucun assistant';

  @override
  String get assistantsNoEndpointSubtitle =>
      'Ajoute un fournisseur (OpenAI, DeepSeek, Ollama, gateway…) pour discuter avec l’agent.';

  @override
  String get assistantsNew => 'Nouvel assistant';

  @override
  String get assistantsSetDefault => 'Définir par défaut';

  @override
  String get assistantsIsDefault => 'Assistant par défaut';

  @override
  String onboardingStep(int current, int total) {
    return 'Étape $current / $total';
  }

  @override
  String get onboardingStep1Title => 'Noklyr, ton cockpit local-first';

  @override
  String get onboardingStep1Body =>
      'Pilote tes nœuds SSH, tes buckets S3 et tes secrets chiffrés depuis ton téléphone, sans cloud tiers.';

  @override
  String get onboardingStep2Title => 'Connecte ton premier assistant';

  @override
  String get onboardingStep2Body =>
      'Apporte ta clé (OpenAI, Anthropic, DeepSeek, Ollama) ou lance un modèle embarqué hors ligne.';

  @override
  String get onboardingStep3Title => 'Workspace & Infra';

  @override
  String get onboardingStep3Body =>
      'Retrouve SOUL, Skills, Projets et Mini-outils dans Workspace, et tes serveurs dans Infra.';

  @override
  String get codeEditorLint => 'Lint';

  @override
  String codeEditorLines(int count) {
    return '$count lignes';
  }

  @override
  String get workspaceTitle => 'Workspace';

  @override
  String get workspaceSectionWork => 'Espace de travail';

  @override
  String get workspaceSectionIdentity => 'Identité & compétences';

  @override
  String get workspaceSectionMiniTools => 'Mini-outils';

  @override
  String get workspaceFilesTitle => 'Fichiers';

  @override
  String get workspaceFilesSubtitle =>
      'Parcourir le workspace local (/plans, /skills, …)';

  @override
  String get workspaceVfsUnavailable => 'VFS indisponible dans ce contexte';

  @override
  String get workspaceProjectsTitle => 'Projets';

  @override
  String get workspaceProjectsSubtitle =>
      'Contexte actif, accès SSH / S3 / Companion, MCP & règles d’outils';

  @override
  String get workspaceCockpitTitle => 'Cockpit';

  @override
  String get workspaceCockpitSubtitle => 'Panneaux IA et graphiques par projet';

  @override
  String get workspacePlansTitle => 'Plans';

  @override
  String get workspacePlansSubtitle =>
      'Plans Markdown écrits par l’agent dans /plans';

  @override
  String get workspaceSoulTitle => 'SOUL';

  @override
  String get workspaceSoulSubtitle =>
      'Cascade /SOUL.md → projet, aperçu assemblé';

  @override
  String get workspaceSkillsTitle => 'Skills';

  @override
  String get workspaceSkillsSubtitle => 'Compétences /skills/<slug>/SKILL.md';

  @override
  String get workspaceExtensionsTitle => 'Extensions';

  @override
  String get workspaceExtensionsSubtitle =>
      'Modules VFS /extensions/<slug>/ (outils, skills, UI)';

  @override
  String get workspaceFooterNote =>
      'Le workspace vit dans le stockage privé de l’app. SSH, S3 et Companion sont dans l’onglet Infra.';

  @override
  String get agentNoAssistantTitle => 'Aucun assistant configuré';

  @override
  String get agentNoAssistantSubtitle =>
      'Ajoute DeepSeek, Ollama, Anthropic, une API OpenAI compatible, un modèle embarqué Gemma (.task) ou un Remote Gateway. Branche SSH, S3, Recherche Web, Scripts et MCP sur ton téléphone.';

  @override
  String get agentAddAssistantButton => '+ Ajouter un assistant';

  @override
  String get agentPureChatStatus => 'Chat pur · outils désactivés';

  @override
  String agentToolsReadyStatus(int count) {
    return '$count outils prêts';
  }

  @override
  String get composerMessageHint => 'Votre message';

  @override
  String get composerOptionsTitle => 'Options du message';

  @override
  String get composerSectionCapabilities => 'Capacités';

  @override
  String get composerToolsEnabled => 'Outils activés';

  @override
  String get composerToolsDisabled => 'Outils désactivés (chat pur)';

  @override
  String get composerSectionExecutionMode => 'Mode d’exécution';

  @override
  String get composerSectionToolMode => 'Mode d’outils';

  @override
  String get composerSectionAttachments => 'Pièces jointes';

  @override
  String get composerAttachmentImage => 'Image';

  @override
  String get composerAttachmentFile => 'Fichier';

  @override
  String get composerVoiceStart => 'Dictée vocale';

  @override
  String get composerVoiceStop => 'Arrêter la dictée';

  @override
  String get composerMcpServers => 'Serveurs MCP';

  @override
  String get endpointEnableToolsTitle => 'Activer les outils';

  @override
  String get endpointEnableToolsLocalSub =>
      'Désactivé = conversation pure sans appel d’outil (recommandé pour les petits modèles locaux).';

  @override
  String get endpointEnableToolsRemoteSub =>
      'Désactivé = conversation pure sans catalogue d’outils ni MCP.';

  @override
  String get projectsTitle => 'Projets';

  @override
  String get projectsEmptyTitle => 'Aucun projet';

  @override
  String get projectsEmptyBadge => 'Accès · MCP · Politiques';

  @override
  String get projectsEmptySubtitle =>
      'Crée un projet pour borner les nœuds SSH, les profils S3, les serveurs MCP et les politiques Lecture / Écriture / Exécution de l’assistant.';

  @override
  String get projectsNewButton => '+ Nouveau projet';

  @override
  String get projectsDeleteTitle => 'Supprimer le projet ?';

  @override
  String get projectsIdentity => 'Identité';

  @override
  String get projectsExecution => 'Exécution';

  @override
  String get projectsAccess => 'Accès';

  @override
  String get projectsMcp => 'MCP';

  @override
  String get projectsNativeTools => 'Outils natifs';

  @override
  String get projectsCategories => 'Catégories';

  @override
  String get projectsRules => 'Règles personnalisées';

  @override
  String get mcpTitle => 'Serveurs MCP externes';

  @override
  String get mcpAddServer => 'Ajouter un serveur MCP';

  @override
  String get mcpEditServer => 'Modifier le serveur';

  @override
  String get mcpTestAndDetect => 'Tester & détecter les outils';

  @override
  String get mcpOAuthConnect => 'Se connecter avec OAuth';

  @override
  String get mcpOAuthReconnect => 'Se reconnecter';

  @override
  String get mcpOAuthDisconnect => 'Déconnecter';

  @override
  String get sandboxOfflinePackages => 'Packages hors-ligne';

  @override
  String get sandboxInstallPackage => '+ Installer un package';

  @override
  String get extensionsTitle => 'Extensions';

  @override
  String get extensionsEmptyTitle => 'Aucune extension installée';

  @override
  String get extensionsEmptySubtitle =>
      'Les extensions vivent dans /extensions/<slug>/ avec outils, skills et UI HTML5.';

  @override
  String get extensionsImportZip => 'Importer .zip';

  @override
  String get extensionsExportZip => 'Exporter .zip';

  @override
  String get sandboxPackagesSection => 'Packages installés (Python & JS)';

  @override
  String get sandboxPackagesEmpty => 'Aucun package hors-ligne installé.';

  @override
  String sandboxPackagesTotalSize(int count, String sizeMb) {
    return '$count packages · $sizeMb Mo';
  }

  @override
  String get sandboxPackageEcosystem => 'Écosystème';

  @override
  String get sandboxPackageEcosystemPython => 'Python (Pyodide)';

  @override
  String get sandboxPackageEcosystemJs => 'JS / WASM (ESM)';

  @override
  String get sandboxPackageSource => 'Origine';

  @override
  String get sandboxPackageSourceAuto => 'Registre (Pyodide / PyPI / esm.sh)';

  @override
  String get sandboxPackageSourceCustomUrl => 'URL HTTPS personnalisée';

  @override
  String get sandboxPackageNameHint => 'Nom du package (ex. packaging, dayjs)';

  @override
  String get sandboxPackageUrlHint =>
      'https://... (.whl/.zip ou .js/.mjs/.wasm)';

  @override
  String get sandboxPackageSha256Hint => 'SHA-256 attendu (optionnel)';

  @override
  String sandboxPackageTargetPreview(String registry, String host, String url) {
    return 'Cible : $registry ($host) · $url';
  }

  @override
  String get sandboxPackageRemoveTitle => 'Supprimer le package ?';

  @override
  String sandboxPackageRemoveConfirm(String name) {
    return 'Supprimer $name du stockage hors-ligne sandbox ?';
  }

  @override
  String sandboxPackageInstalling(String name) {
    return 'Installation de $name…';
  }

  @override
  String sandboxPackageInstalled(String name, String sizeMb) {
    return '$name installé ($sizeMb Mo)';
  }

  @override
  String sandboxPackageRemoved(String name) {
    return '$name supprimé';
  }

  @override
  String sandboxPackageOrigin(String origin) {
    return 'Origine : $origin';
  }

  @override
  String extensionsMissingDeps(String deps) {
    return 'Dépendances manquantes : $deps';
  }

  @override
  String get extensionsInstallDeps => 'Installer les dépendances';

  @override
  String get extensionsInstallingDeps => 'Installation des dépendances…';

  @override
  String extensionsDepsInstalled(String name) {
    return 'Dépendances installées pour $name';
  }

  @override
  String get extensionsOpenUi => 'Ouvrir l’UI';

  @override
  String get extensionsOpenCode => 'Ouvrir le code';

  @override
  String get extensionsDeleteTitle => 'Supprimer l’extension ?';

  @override
  String extensionsDeleteConfirm(String slug) {
    return 'Supprimer /extensions/$slug/ et ses données ? Cette action est irréversible.';
  }

  @override
  String extensionsImported(String slug) {
    return 'Extension /$slug importée';
  }

  @override
  String get extensionsExported => 'Extension exportée';

  @override
  String extensionsExportSavedVfs(String path) {
    return 'Exportée vers $path';
  }

  @override
  String extensionsToolsCount(int count) {
    return '$count outils';
  }

  @override
  String get extensionsHasSkill => 'SKILL.md';

  @override
  String get extensionsHasUi => 'UI HTML5';

  @override
  String get extensionsReload => 'Recharger';

  @override
  String get extensionsAiRouting => 'Routage IA';

  @override
  String get extensionsToolConfirmTitle => 'L’extension demande un accès outil';

  @override
  String extensionsToolConfirmBody(String extensionName, String toolName) {
    return 'L’extension « $extensionName » souhaite appeler « $toolName ».';
  }

  @override
  String extensionsToolCategory(String category) {
    return 'Catégorie : $category';
  }

  @override
  String extensionsToolProject(String project) {
    return 'Projet : $project';
  }

  @override
  String get extensionsUnavailableDesktop =>
      'La WebView HTML5 des extensions est disponible sur Android.';

  @override
  String get appUpdateSectionTitle => 'Mises à jour';

  @override
  String appUpdateCurrentVersion(String version) {
    return 'Version installée : v$version';
  }

  @override
  String get appUpdateCheckButton => 'Vérifier les mises à jour';

  @override
  String get appUpdateChecking => 'Vérification sur Google Play…';

  @override
  String get appUpdateUpToDate => 'Noklyr est à jour.';

  @override
  String get appUpdateAvailableBanner =>
      'Mise à jour disponible sur Google Play';

  @override
  String get appUpdateInstallNow => 'Mettre à jour';

  @override
  String get appUpdateDownloading => 'Téléchargement de la mise à jour…';

  @override
  String get appUpdateReadyBanner =>
      'Mise à jour prête — redémarrer pour installer';

  @override
  String get appUpdateRestartNow => 'Redémarrer';

  @override
  String get appUpdateUnavailable =>
      'Les mises à jour automatiques nécessitent une installation via Google Play Store.';
}
