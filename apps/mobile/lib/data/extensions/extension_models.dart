import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Sanitizes an extension folder/manifest slug (`[a-z0-9_-]`).
String sanitizeExtensionSlug(String raw) {
  final lower = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return lower.isEmpty ? 'extension' : lower;
}

/// Sanitizes a tool name segment inside `ext__<slug>__<tool>`.
String sanitizeToolSegment(String raw) {
  final lower = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return lower.isEmpty ? 'tool' : lower;
}

String _confineRelativePath(String raw, {required String requiredPrefix}) {
  final cleanInput = raw.trim().replaceAll('\\', '/');
  final candidate = cleanInput.startsWith('/') ? cleanInput : '/$cleanInput';
  final parsed = VfsPath.parse(candidate);
  final rel = parsed.normalized.substring(1);
  if (rel.isEmpty) {
    throw FormatException('Chemin relatif d’extension vide ($raw).');
  }
  final prefixed = rel.startsWith('$requiredPrefix/')
      ? rel
      : '$requiredPrefix/$rel';
  if (!prefixed.startsWith('$requiredPrefix/')) {
    throw FormatException(
      'Chemin "$raw" doit rester confiné sous $requiredPrefix/.',
    );
  }
  return prefixed;
}

/// Optional HTML5 UI entrypoint declared in an extension's `manifest.json`.
class ExtensionUiDef {
  const ExtensionUiDef({
    required this.entry,
    this.title,
  });

  final String entry;
  final String? title;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'entry': entry,
    if (title != null && title!.isNotEmpty) 'title': title,
  };

  factory ExtensionUiDef.fromJson(Map<String, dynamic> json) {
    final rawEntry = json['entry']?.toString().trim() ?? 'ui/index.html';
    final confined = _confineRelativePath(
      rawEntry.isEmpty ? 'ui/index.html' : rawEntry,
      requiredPrefix: 'ui',
    );
    final rawTitle = json['title']?.toString().trim();
    return ExtensionUiDef(
      entry: confined,
      title: rawTitle == null || rawTitle.isEmpty ? null : rawTitle,
    );
  }
}

/// Offline Python (Pyodide/PyPI) and JS/WASM dependencies declared by an extension.
class ExtensionDependencies {
  const ExtensionDependencies({
    this.python = const [],
    this.js = const [],
  });

  final List<String> python;
  final List<String> js;

  bool get isEmpty => python.isEmpty && js.isEmpty;
  bool get isNotEmpty => !isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'python': python,
    'js': js,
  };

  factory ExtensionDependencies.fromJson(Object? raw) {
    if (raw is! Map) return const ExtensionDependencies();
    List<String> listOf(Object? v) => v is List
        ? [
            for (final item in v)
              if (item != null && item.toString().trim().isNotEmpty)
                item.toString().trim(),
          ]
        : const [];
    return ExtensionDependencies(
      python: List.unmodifiable(listOf(raw['python'])),
      js: List.unmodifiable(listOf(raw['js'])),
    );
  }
}

/// Tool script exposed by an extension (`ext__<slug>__<name>`).
class ExtensionToolDef {
  const ExtensionToolDef({
    required this.name,
    required this.description,
    required this.runtime,
    required this.entry,
    this.policy,
    this.inputSchema = const {
      'type': 'object',
      'properties': <String, dynamic>{},
    },
  });

  final String name;
  final String description;
  final DynamicToolRuntime runtime;
  final String entry;
  final ToolPolicy? policy;
  final Map<String, dynamic> inputSchema;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'description': description,
    'runtime': runtime.name,
    'entry': entry,
    if (policy != null) 'policy': policy!.name,
    'inputSchema': inputSchema,
  };

  factory ExtensionToolDef.fromJson(Map<String, dynamic> json) {
    final rawName = json['name']?.toString().trim() ?? '';
    if (rawName.isEmpty) {
      throw const FormatException('Outil extension invalide : "name" requis.');
    }
    final cleanName = sanitizeToolSegment(rawName);
    final rawEntry = json['entry']?.toString().trim() ?? '';
    if (rawEntry.isEmpty) {
      throw FormatException(
        'Outil extension "$cleanName" invalide : "entry" requis.',
      );
    }
    final confinedEntry = _confineRelativePath(
      rawEntry,
      requiredPrefix: 'tools',
    );

    final rawRt = json['runtime']?.toString().trim().toLowerCase() ?? '';
    final DynamicToolRuntime runtime;
    if (rawRt.isNotEmpty) {
      if (rawRt == 'ssh') {
        throw FormatException(
          'Runtime "ssh" interdit pour l’outil extension "$cleanName".',
        );
      }
      runtime = DynamicToolRuntime.fromName(rawRt);
      if (runtime == DynamicToolRuntime.ssh) {
        throw FormatException(
          'Runtime "ssh" interdit pour l’outil extension "$cleanName".',
        );
      }
    } else {
      final lowerEntry = confinedEntry.toLowerCase();
      if (lowerEntry.endsWith('.py')) {
        runtime = DynamicToolRuntime.python;
      } else if (lowerEntry.endsWith('.sh')) {
        runtime = DynamicToolRuntime.sh;
      } else {
        runtime = DynamicToolRuntime.js;
      }
    }

    final rawPolicy = json['policy']?.toString().trim().toLowerCase();
    final ToolPolicy? policy = switch (rawPolicy) {
      'auto' => ToolPolicy.auto,
      'confirm' => ToolPolicy.confirm,
      'deny' => ToolPolicy.deny,
      _ => null,
    };

    final rawSchema = json['inputSchema'] ?? json['input_schema'];
    final schema = rawSchema is Map
        ? Map<String, dynamic>.from(rawSchema)
        : const <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{},
          };

    return ExtensionToolDef(
      name: cleanName,
      description: json['description']?.toString().trim() ?? cleanName,
      runtime: runtime,
      entry: confinedEntry,
      policy: policy,
      inputSchema: schema,
    );
  }
}

/// Parsed `/extensions/<slug>/manifest.json` contract.
class ExtensionManifest {
  const ExtensionManifest({
    required this.slug,
    required this.name,
    required this.version,
    required this.description,
    this.icon,
    this.badge,
    this.permissions = const [],
    this.dependencies = const ExtensionDependencies(),
    this.tools = const [],
    this.ui,
  });

  final String slug;
  final String name;
  final String version;
  final String description;
  final String? icon;
  final String? badge;
  final List<String> permissions;
  final ExtensionDependencies dependencies;
  final List<ExtensionToolDef> tools;
  final ExtensionUiDef? ui;

  bool hasPermission(String permission) {
    final needle = permission.trim().toLowerCase();
    return permissions.any((p) => p.trim().toLowerCase() == needle);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'slug': slug,
    'name': name,
    'version': version,
    'description': description,
    if (icon != null && icon!.isNotEmpty) 'icon': icon,
    if (badge != null && badge!.isNotEmpty) 'badge': badge,
    'permissions': permissions,
    'dependencies': dependencies.toJson(),
    'tools': [for (final t in tools) t.toJson()],
    if (ui != null) 'ui': ui!.toJson(),
  };

  factory ExtensionManifest.fromJson(
    Map<String, dynamic> json, {
    String? fallbackSlug,
  }) {
    final rawSlug = json['slug']?.toString().trim() ?? '';
    final effectiveSlug = sanitizeExtensionSlug(
      rawSlug.isNotEmpty ? rawSlug : (fallbackSlug ?? 'extension'),
    );
    final rawName = json['name']?.toString().trim() ?? '';
    if (rawName.isEmpty) {
      throw const FormatException('manifest.json invalide : "name" requis.');
    }
    final version = json['version']?.toString().trim() ?? '1.0.0';
    final description = json['description']?.toString().trim() ?? '';
    final icon = json['icon']?.toString().trim();
    final badge = json['badge']?.toString().trim();

    final perms = <String>[
      if (json['permissions'] is List)
        for (final p in json['permissions'] as List)
          if (p != null && p.toString().trim().isNotEmpty)
            p.toString().trim().toLowerCase(),
    ];

    final tools = <ExtensionToolDef>[];
    if (json['tools'] is List) {
      for (final rawTool in (json['tools'] as List).whereType<Map>()) {
        tools.add(
          ExtensionToolDef.fromJson(Map<String, dynamic>.from(rawTool)),
        );
      }
    }

    ExtensionUiDef? ui;
    if (json['ui'] is Map) {
      ui = ExtensionUiDef.fromJson(
        Map<String, dynamic>.from(json['ui'] as Map),
      );
    }

    return ExtensionManifest(
      slug: effectiveSlug,
      name: rawName,
      version: version.isEmpty ? '1.0.0' : version,
      description: description,
      icon: icon == null || icon.isEmpty ? null : icon,
      badge: badge == null || badge.isEmpty ? null : badge,
      permissions: List.unmodifiable(perms),
      dependencies: ExtensionDependencies.fromJson(json['dependencies']),
      tools: List.unmodifiable(tools),
      ui: ui,
    );
  }
}

/// Loaded VFS extension module from `/extensions/<slug>/`.
class NoklyrExtension {
  const NoklyrExtension({
    required this.manifest,
    required this.enabled,
    required this.hasSkill,
    required this.hasUi,
    required this.rootVfsPath,
    this.files = const [],
  });

  final ExtensionManifest manifest;
  final bool enabled;
  final bool hasSkill;
  final bool hasUi;
  final String rootVfsPath;
  final List<String> files;

  String get slug => manifest.slug;
  String get name => manifest.name;

  String fullToolName(ExtensionToolDef tool) => 'ext__${manifest.slug}__${tool.name}';
}

/// Snapshot of missing Python/JS dependencies for an extension.
class MissingExtensionDependencies {
  const MissingExtensionDependencies({
    this.python = const [],
    this.js = const [],
  });

  final List<String> python;
  final List<String> js;

  bool get isEmpty => python.isEmpty && js.isEmpty;
  bool get isNotEmpty => !isEmpty;

  List<String> get allLabels => <String>[
    for (final p in python) 'py:$p',
    for (final j in js) 'js:$j',
  ];
}
