import 'dart:io';

import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Builds a compact, Prompt-Cache-friendly `## Runtime Context` block for remote
/// assistants (`Anthropic` and `OpenAI-compatible`).
///
/// Always uses day-level date granularity (never `HH:MM:SS`) and deterministic
/// alphabetical sorting so repeated turns hit provider Prompt Caches. Never
/// emits credentials, tokens, hosts, URLs, or passwords.
class RuntimeContextBuilder {
  RuntimeContextBuilder({
    required this.registry,
    DateTime Function()? now,
    String Function()? localeProvider,
    String Function()? osProvider,
  }) : _now = now ?? DateTime.now,
       _localeProvider = localeProvider ?? _defaultLocale,
       _osProvider = osProvider ?? _defaultOs;

  final LocalToolsRegistry registry;
  final DateTime Function() _now;
  final String Function() _localeProvider;
  final String Function() _osProvider;

  static String _defaultLocale() => Platform.localeName;
  static String _defaultOs() => Platform.operatingSystem;

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// Formats [dt] at day granularity (`YYYY-MM-DD (Weekday)`) to preserve Prompt Caching.
  static String formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d (${_weekdays[dt.weekday - 1]})';
  }

  /// Formats timezone offset cleanly without duplicating Android `GMT+XX:XX` names.
  static String formatTimezone(DateTime dt) {
    final offset = dt.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final totalMinutes = offset.inMinutes.abs();
    final hours = (totalMinutes ~/ 60).toString().padLeft(2, '0');
    final minutes = (totalMinutes % 60).toString().padLeft(2, '0');
    final utcOffset = 'UTC$sign$hours:$minutes';

    final tzName = dt.timeZoneName.trim();
    final upper = tzName.toUpperCase();
    if (tzName.isEmpty || upper.startsWith('UTC') || upper.startsWith('GMT')) {
      return utcOffset;
    }
    return '$tzName ($utcOffset)';
  }

  static String _policySummary(AgentExecutionMode mode) => switch (mode) {
    AgentExecutionMode.policy =>
      'Policy (read-only allowed; mutations require approval; DENY blocks)',
    AgentExecutionMode.ask =>
      'Ask (all actions require approval; DENY blocks)',
    AgentExecutionMode.auto =>
      'Auto (tools run automatically; explicit DENY still blocks)',
  };

  static String _styleDirective(ResponseStyle style) => switch (style) {
    ResponseStyle.concise =>
      'Style: Concise — direct answers, bullet points, no filler greetings, do not repeat data already shown in tool cards.',
    ResponseStyle.normal =>
      'Style: Balanced — clear structured answers without filler or echoing raw tool dumps.',
    ResponseStyle.detailed =>
      'Style: Detailed — thorough technical explanations and full context.',
  };

  /// Bloc `## Projet actif` : noms lisibles et compteurs uniquement, jamais
  /// d'identifiant de credential, d'hôte ni d'URL. Tri alphabétique stable.
  Future<List<String>> _projectLines(ProjectConfig project) async {
    final modes = <String>[
      if (project.executionMode != null)
        'Exécution ${project.executionMode!.name}',
      if (project.toolMode != null) 'Outils ${project.toolMode!.name}',
    ];
    final policies = ToolAccessCategory.values
        .map((category) => '${category.label} ${project.policyForCategory(category).name}')
        .join(' · ');
    return <String>[
      '## Projet actif',
      '- Projet : ${project.name} (slug : ${project.slug})',
      if (modes.isNotEmpty) '- Surcharges : ${modes.join(' · ')}',
      '- Accès : SSH ${project.sshNodeIds.length} · '
          'S3 ${project.s3ProfileIds.length} · '
          'Companion ${project.companionScopes.length}',
      await _mcpProjectLine(project),
      '- Politiques : $policies',
      '- Config mise à jour : ${formatDate(project.updatedAt.toLocal())}',
    ];
  }

  /// Serveurs MCP du projet par leur label ; jamais leur identifiant brut.
  Future<String> _mcpProjectLine(ProjectConfig project) async {
    if (project.mcpServerIds.isEmpty) return '- Serveurs MCP : aucun';
    final labelsById = <String, String>{};
    try {
      final servers = await registry.agentRepository.listExternalMcpServers();
      for (final server in servers) {
        labelsById[server.id] = server.label;
      }
    } catch (_) {}
    final labels = <String>[
      for (final id in project.mcpServerIds)
        if (labelsById[id] != null) labelsById[id]!,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final unknown = project.mcpServerIds.length - labels.length;
    if (labels.isEmpty) {
      return '- Serveurs MCP : $unknown configuré(s), non synchronisé(s)';
    }
    final suffix = unknown > 0 ? ' (+$unknown non synchronisé(s))' : '';
    return '- Serveurs MCP : ${labels.join(', ')}$suffix';
  }

  /// Returns the runtime context section for remote endpoints, or `null` for
  /// local on-device / remote gateway endpoints.
  Future<String?> build(AgentEndpoint endpoint) async {
    if (endpoint.kind == AgentBackendKind.localOnDevice ||
        endpoint.kind == AgentBackendKind.remoteGateway) {
      return null;
    }

    final now = _now();
    final locale = _localeProvider().trim();
    final os = _osProvider().trim();
    final clientLabel = os.isEmpty ? 'Noklyr Mobile' : 'Noklyr Mobile ($os)';
    final localePrefix = locale.isEmpty ? '' : 'Locale: $locale · ';
    final modelLabel =
        (endpoint.model == null || endpoint.model!.trim().isEmpty)
        ? 'default'
        : endpoint.model!.trim();

    final lines = <String>[
      '## Runtime Context',
      '- Date: ${formatDate(now)} · Timezone: ${formatTimezone(now)}',
      '- ${localePrefix}Client: $clientLabel · Formatting: GitHub Flavored Markdown (keep tables compact for mobile)',
      '- Assistant: ${endpoint.label} · Model: $modelLabel · Tools: ${endpoint.usesFileDrivenMode ? 'File-Driven' : (endpoint.usesCodeMode ? 'Code Mode' : 'Classic')} · Policy: ${_policySummary(endpoint.executionMode)}',
      '- ${_styleDirective(endpoint.responseStyle)}',
    ];

    await registry.refreshActiveProject();
    final project = registry.activeProject;
    if (project != null) {
      lines.addAll(await _projectLines(project));
    }

    if (endpoint.enableLocalSshTools) {
      try {
        final nodes = await registry.nodesRepository.listNodes();
        if (nodes.isNotEmpty) {
          final sorted = [...nodes]
            ..sort(
              (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
            );
          const cap = 20;
          final items = sorted.take(cap).map((n) {
            if (n.tags.isEmpty) return n.label;
            return '${n.label} [${n.tags.join(', ')}]';
          }).toList();
          if (sorted.length > cap) {
            items.add('+${sorted.length - cap} more');
          }
          lines.add('- SSH nodes: ${items.join(', ')}');
        }
      } catch (_) {}
    }

    if (endpoint.enableLocalS3Tools) {
      try {
        final profiles = await registry.storageRepository.listProfiles();
        if (profiles.isNotEmpty) {
          final sorted = [...profiles]
            ..sort(
              (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
            );
          const cap = 15;
          final items = sorted
              .take(cap)
              .map(
                (p) =>
                    '${p.label} (${p.provider.name} · ${p.hasPinnedBucket ? 'bucket: ${p.bucket}' : 'discovery'})',
              )
              .toList();
          if (sorted.length > cap) {
            items.add('+${sorted.length - cap} more');
          }
          lines.add('- S3 profiles: ${items.join(', ')}');
        }
      } catch (_) {}
    }

    try {
      final servers = await registry.agentRepository.listExternalMcpServers();
      final enabled = servers.where((s) => s.enabled).toList()
        ..sort(
          (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        );
      if (enabled.isNotEmpty) {
        lines.add(
          '- External MCP servers: ${enabled.map((s) => s.label).join(', ')}',
        );
      }
      if (registry.mcpIssues.isNotEmpty) {
        lines.add('- MCP issues: ${registry.mcpIssues.join('; ')}');
      }
    } catch (_) {}

    if (registry.apiConnectorsRepository != null) {
      try {
        final connectors = await registry.apiConnectorsRepository!
            .listConnectors();
        if (connectors.isNotEmpty) {
          final sorted = [...connectors]
            ..sort(
              (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
            );
          const cap = 15;
          final items = sorted
              .take(cap)
              .map((c) => '${c.label} (${c.preset.name})')
              .toList();
          if (sorted.length > cap) {
            items.add('+${sorted.length - cap} more');
          }
          lines.add('- API connectors: ${items.join(', ')}');
        }
      } catch (_) {}
    }

    if (registry.automationsRepository != null) {
      try {
        final tasks = await registry.automationsRepository!.listTasks();
        final activeCount = tasks.where((t) => t.enabled).length;
        if (activeCount > 0) {
          lines.add('- Active automations: $activeCount scheduled task(s)');
        }
      } catch (_) {}
    }

    if (endpoint.enableLocalMemoryTools) {
      try {
        final memory = await registry.agentRepository.listMemory();
        if (memory.isNotEmpty) {
          const maxItems = 12;
          const maxTotalChars = 1200;
          final memItems = <String>[];
          var totalChars = 0;
          for (final entry in memory.take(maxItems)) {
            final singleLine = entry.value
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            final clipped = singleLine.length > 120
                ? '${singleLine.substring(0, 117)}...'
                : singleLine;
            final formatted = '${entry.key}=$clipped';
            if (memItems.isNotEmpty &&
                totalChars + formatted.length + 2 > maxTotalChars) {
              break;
            }
            memItems.add(formatted);
            totalChars += formatted.length + 2;
          }
          final omitted = memory.length - memItems.length;
          if (omitted > 0) {
            memItems.add('(+$omitted more via recall_memory)');
          }
          lines.add('- Saved memory: ${memItems.join('; ')}');
        }
      } catch (_) {}
    }

    return lines.join('\n');
  }
}
