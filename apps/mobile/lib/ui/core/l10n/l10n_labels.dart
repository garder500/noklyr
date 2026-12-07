import 'package:flutter/widgets.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/l10n/app_localizations.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_providers.dart';

extension AgentExecutionModeL10n on AgentExecutionMode {
  String localizedLabel(BuildContext context) => switch (this) {
    AgentExecutionMode.policy => context.tr('Politique', 'Policy'),
    AgentExecutionMode.ask => context.tr('Demander', 'Ask'),
    AgentExecutionMode.auto => context.tr('Auto', 'Auto'),
  };
}

extension ToolCallingModeL10n on ToolCallingMode {
  String localizedLabel(BuildContext context) => switch (this) {
    ToolCallingMode.fileDriven => 'File',
    ToolCallingMode.code => 'Code',
    ToolCallingMode.classic => context.tr('Classique', 'Classic'),
    ToolCallingMode.plan => 'Plan',
  };
}

extension ResponseStyleL10n on ResponseStyle {
  String localizedLabel(BuildContext context) => switch (this) {
    ResponseStyle.concise => context.tr('Concis', 'Concise'),
    ResponseStyle.normal => 'Normal',
    ResponseStyle.detailed => context.tr('Détaillé', 'Detailed'),
  };
}

extension ToolAccessCategoryL10n on ToolAccessCategory {
  String localizedLabel(BuildContext context) => switch (this) {
    ToolAccessCategory.read => context.tr('Lecture', 'Read'),
    ToolAccessCategory.write => context.tr('Écriture', 'Write'),
    ToolAccessCategory.exec => context.tr('Exécution', 'Execute'),
  };

  String localizedDescription(BuildContext context) => switch (this) {
    ToolAccessCategory.read => context.tr(
      'Consulte des données sans les modifier (fichiers, listes, métriques).',
      'Reads data without modifying it (files, lists, metrics).',
    ),
    ToolAccessCategory.write => context.tr(
      'Modifie ou supprime des données persistantes (fichiers, mémoire, objets distants).',
      'Creates, edits, or deletes persistent data (files, memory, remote objects).',
    ),
    ToolAccessCategory.exec => context.tr(
      'Exécute du code ou une action sur un système (shell, script, API, appareil).',
      'Executes code or system actions (shell, script, API, device).',
    ),
  };
}

extension ToolPolicyL10n on ToolPolicy {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    ToolPolicy.auto => 'Auto',
    ToolPolicy.confirm => l10n.actionConfirm,
    ToolPolicy.deny => l10n.actionDeny,
  };
}

extension NativeToolGroupL10n on NativeToolGroup {
  String localizedLabel(BuildContext context) => switch (this) {
    NativeToolGroup.web => context.tr('Web & recherche', 'Web & Search'),
    NativeToolGroup.ssh => context.tr('SSH & nœuds', 'SSH & Nodes'),
    NativeToolGroup.s3 => context.tr('Stockage S3', 'S3 Storage'),
    NativeToolGroup.memory => context.tr('Mémoire chiffrée', 'Encrypted Memory'),
    NativeToolGroup.workspace => context.tr(
      'Workspace & fichiers (fs_*)',
      'Workspace & Files (fs_*)',
    ),
    NativeToolGroup.sandbox => context.tr(
      'Sandbox & prévisualisation',
      'Sandbox & Preview',
    ),
    NativeToolGroup.companion => context.tr('Companion PC', 'Desktop Companion'),
    NativeToolGroup.minigames => context.tr('Mini-jeux & Apps', 'Mini-Games & Apps'),
    NativeToolGroup.artifacts => context.tr('Artifacts globaux', 'Global Artifacts'),
    NativeToolGroup.dynamicTools => context.tr(
      'Outils dynamiques',
      'Dynamic Tools',
    ),
    NativeToolGroup.extensions => 'Extensions',
    NativeToolGroup.automations => context.tr(
      'Automatisations & rappels',
      'Automations & Reminders',
    ),
    NativeToolGroup.cockpit => context.tr(
      'Cockpit, projets & assistants',
      'Cockpit, Projects & Assistants',
    ),
  };

  String localizedDescription(BuildContext context) => switch (this) {
    NativeToolGroup.companion => context.tr(
      'Accès /companion et runtime companion',
      '/companion mount and desktop companion runtime',
    ),
    NativeToolGroup.dynamicTools => context.tr(
      'noklyr_create_tool, outils dynamiques',
      'noklyr_create_tool, dynamic tools',
    ),
    NativeToolGroup.extensions => context.tr(
      'ext__*, noklyr_extension_list / install_deps',
      'ext__*, noklyr_extension_list / install_deps',
    ),
    NativeToolGroup.cockpit => context.tr(
      'Projets, panneaux, assistants, serveurs MCP',
      'Projects, panels, assistants, MCP servers',
    ),
    _ => description,
  };
}

extension AgentProviderPresetL10n on AgentProviderPreset {
  String localizedLabel(BuildContext context) => switch (this) {
    AgentProviderPreset.local => 'Local',
    AgentProviderPreset.custom => context.tr('Autre', 'Custom'),
    _ => label,
  };

  String localizedHelper(BuildContext context) => switch (this) {
    AgentProviderPreset.hermes => context.tr(
      'Gateway Hermes en WebSocket · JSON-RPC sur /api/ws, jeton facultatif.',
      'Hermes WebSocket gateway · JSON-RPC on /api/ws, optional token.',
    ),
    AgentProviderPreset.gemini => context.tr(
      'Google AI Studio · surface compatible OpenAI.',
      'Google AI Studio · OpenAI-compatible surface.',
    ),
    AgentProviderPreset.anthropic => context.tr(
      'API Messages d’Anthropic.',
      'Anthropic Messages API.',
    ),
    AgentProviderPreset.openai => context.tr(
      'API OpenAI standard.',
      'Standard OpenAI API.',
    ),
    AgentProviderPreset.cloudflare => context.tr(
      'Passerelle AI Gateway : compte, gateway et route.',
      'AI Gateway proxy: account, gateway and route.',
    ),
    AgentProviderPreset.openRouter => context.tr(
      'OpenRouter · métadonnées d’application et ordre des fournisseurs.',
      'OpenRouter · app metadata and provider routing order.',
    ),
    AgentProviderPreset.openAiCompatible => context.tr(
      'Tout serveur compatible OpenAI (Ollama, vLLM, DeepSeek…).',
      'Any OpenAI-compatible endpoint (Ollama, vLLM, DeepSeek…).',
    ),
    AgentProviderPreset.anthropicCompatible => context.tr(
      'Tout serveur compatible Anthropic Messages.',
      'Any Anthropic Messages-compatible endpoint.',
    ),
    AgentProviderPreset.local => context.tr(
      'Modèle embarqué sur l’appareil · LiteRT-LM, aucune clé requise.',
      'On-device model · LiteRT-LM, no API key required.',
    ),
    AgentProviderPreset.ws => context.tr(
      'Gateway WebSocket générique.',
      'Generic WebSocket gateway.',
    ),
    AgentProviderPreset.custom => context.tr(
      'Configuration libre : tous les champs sont modifiables.',
      'Custom configuration: all fields are editable.',
    ),
  };

  String localizedUrlHint(BuildContext context) => switch (this) {
    AgentProviderPreset.hermes => context.tr(
      'ws://… ou http://… · JSON-RPC /api/ws',
      'ws://… or http://… · JSON-RPC /api/ws',
    ),
    AgentProviderPreset.openAiCompatible => context.tr(
      'https://api.exemple.com/v1',
      'https://api.example.com/v1',
    ),
    AgentProviderPreset.anthropicCompatible => context.tr(
      'https://api.exemple.com',
      'https://api.example.com',
    ),
    _ => urlHint,
  };

  String localizedModelHint(BuildContext context) => switch (this) {
    AgentProviderPreset.openAiCompatible => context.tr(
      'nom-du-modèle (ex. deepseek-chat)',
      'model-name (e.g. deepseek-chat)',
    ),
    AgentProviderPreset.local => context.tr(
      'nom du modèle embarqué',
      'on-device model name',
    ),
    AgentProviderPreset.custom => context.tr('nom-du-modèle', 'model-name'),
    _ => modelHint,
  };
}
