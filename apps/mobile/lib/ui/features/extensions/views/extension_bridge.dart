import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Brightness, Color;

import 'package:http/http.dart' as http;
import 'package:noklyr/data/extensions/extension_models.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

typedef ExtensionToolConfirmCallback = Future<bool> Function({
  required HarnessToolDefinition tool,
  required ToolAccessCategory category,
  required Map<String, dynamic> arguments,
  String? projectName,
});

/// Injects strict CSP, theme CSS tokens, `globalThis.noklyrImport(pkg)`, and
/// the full `window.NoklyrExt` JS bridge into an extension's HTML5 entrypoint.
class ExtensionBridgeInjector {
  const ExtensionBridgeInjector._();

  static const String strictCsp =
      "default-src 'self' https://noklyr.local data: blob:; "
      "script-src 'self' https://noklyr.local 'unsafe-inline' 'wasm-unsafe-eval'; "
      "style-src 'self' https://noklyr.local 'unsafe-inline'; "
      "img-src 'self' https://noklyr.local data: blob:; "
      "font-src 'self' https://noklyr.local data:; "
      "connect-src 'self' https://noklyr.local; "
      "frame-src 'none'; object-src 'none'; base-uri 'self';";

  static String inject({
    required NoklyrExtension extension,
    required String rawHtml,
    required Brightness brightness,
    Map<String, String> jsPackageIndex = const {},
  }) {
    final isDark = brightness == Brightness.dark;
    final sem = isDark ? NoklyrSemanticColors.dark : NoklyrSemanticColors.light;

    final cspMeta = '<meta http-equiv="Content-Security-Policy" content="$strictCsp">';
    final cssVars = '''
<style data-noklyr-ext-theme>
:root {
  color-scheme: ${isDark ? 'dark' : 'light'};
  --noklyr-bg: ${_hex(isDark ? NoklyrColors.darkBackground : NoklyrColors.lightBackground)};
  --noklyr-surface: ${_hex(isDark ? NoklyrColors.darkSurface : NoklyrColors.lightSurface)};
  --noklyr-surface-elevated: ${_hex(sem.surfaceElevated)};
  --noklyr-border: ${_hex(isDark ? NoklyrColors.darkBorder : NoklyrColors.lightBorder)};
  --noklyr-text: ${_hex(isDark ? NoklyrColors.darkTextPrimary : NoklyrColors.lightTextPrimary)};
  --noklyr-text-muted: ${_hex(isDark ? NoklyrColors.darkTextSecondary : NoklyrColors.lightTextSecondary)};
  --noklyr-accent: ${_hex(sem.accent)};
  --noklyr-success: ${_hex(sem.success)};
  --noklyr-danger: ${_hex(sem.danger)};
}
</style>''';

    final safeSlug = jsonEncode(extension.slug);
    final safeName = jsonEncode(extension.name);
    final safeVersion = jsonEncode(extension.manifest.version);
    final safePerms = jsonEncode(extension.manifest.permissions);
    final safeTheme = jsonEncode(isDark ? 'dark' : 'light');
    final safePkgIndex = jsonEncode(jsPackageIndex).replaceAll('<', '\\u003c');

    final bridgeScript = '''
<script data-noklyr-ext-bridge>
(function() {
  const __pkgIndex = $safePkgIndex;
  globalThis.noklyrImport = async function(pkg) {
    const key = String(pkg || '').trim();
    if (!key) throw new Error('Package name is required for noklyrImport()');
    const lower = key.toLowerCase();
    const slug = lower.replace(/@/g, '').replace(/\\//g, '__').replace(/[^a-z0-9._-]+/g, '-').replace(/^-+|-+\$/g, '');
    let rel = __pkgIndex[key] || __pkgIndex[lower] || __pkgIndex[slug];
    if (!rel) {
      rel = (lower.endsWith('.js') || lower.endsWith('.mjs') || lower.endsWith('.wasm'))
        ? key.replace(/^\\/+/, '')
        : (slug + '/index.mjs');
    }
    const url = 'https://noklyr.local/__packages/js/' + rel;
    if (rel.toLowerCase().endsWith('.wasm')) {
      const resp = await fetch(url);
      if (!resp.ok) throw new Error('Failed to load WASM package ' + key + ' (HTTP ' + resp.status + ')');
      const bytes = await resp.arrayBuffer();
      return await WebAssembly.instantiate(bytes, {});
    }
    return await import(url);
  };

  const pending = new Map();
  let seq = 1;

  window.__noklyrExtResolve = function(reqId, payload) {
    const entry = pending.get(String(reqId));
    if (!entry) return;
    pending.delete(String(reqId));
    try {
      const parsed = typeof payload === 'string' ? JSON.parse(payload) : payload;
      if (parsed && parsed.ok === false) {
        entry.reject(new Error(String(parsed.error || 'Extension bridge error')));
      } else {
        entry.resolve(parsed ? parsed.data : null);
      }
    } catch (e) {
      entry.reject(e);
    }
  };

  function rpc(action, args) {
    const reqId = 'ext_' + (seq++);
    return new Promise((resolve, reject) => {
      if (typeof NoklyrExtNative === 'undefined') {
        reject(new Error('NoklyrExtNative bridge unavailable'));
        return;
      }
      pending.set(reqId, { resolve, reject });
      try {
        NoklyrExtNative.postMessage(JSON.stringify({
          type: 'rpc',
          reqId: reqId,
          action: action,
          args: args || {}
        }));
      } catch (e) {
        pending.delete(reqId);
        reject(e);
      }
    });
  }

  window.NoklyrExt = {
    slug: $safeSlug,
    name: $safeName,
    version: $safeVersion,
    permissions: $safePerms,
    theme: $safeTheme,
    haptics: {
      light: () => rpc('haptics', { style: 'light' }),
      medium: () => rpc('haptics', { style: 'medium' }),
      heavy: () => rpc('haptics', { style: 'heavy' }),
      selection: () => rpc('haptics', { style: 'selection' })
    },
    haptic: (style = 'light') => rpc('haptics', { style: String(style) }),
    copy: (text) => rpc('copy', { text: String(text == null ? '' : text) }),
    toast: (message) => rpc('toast', { message: String(message == null ? '' : message) }),
    storage: {
      get: (key) => rpc('storage.get', { key: String(key) }),
      set: (key, value) => rpc('storage.set', { key: String(key), value: value }),
      remove: (key) => rpc('storage.remove', { key: String(key) }),
      keys: () => rpc('storage.keys', {}),
      clear: () => rpc('storage.clear', {}),
      readFile: (path) => rpc('storage.readFile', { path: String(path) }),
      writeFile: (path, content) => rpc('storage.writeFile', { path: String(path), content: String(content) }),
      deleteFile: (path) => rpc('storage.deleteFile', { path: String(path) }),
      list: () => rpc('storage.list', {})
    },
    callTool: (name, args) => rpc('callTool', { name: String(name), args: args || {} }),
    ai: {
      ask: (prompt, opts) => rpc('ai.ask', { prompt: String(prompt || ''), opts: opts || {} }),
      askJson: (prompt, opts) => rpc('ai.askJson', { prompt: String(prompt || ''), opts: opts || {} })
    },
    fs: {
      ls: (path = '/', opts) => rpc('fs.ls', Object.assign({ path: String(path || '/') }, opts || {})),
      read: (path, opts) => rpc('fs.read', Object.assign({ path: String(path || '') }, opts || {})),
      write: (path, content) => rpc('fs.write', { path: String(path || ''), content: String(content == null ? '' : content) }),
      edit: (path, oldText, newText, replaceAll = false) => rpc('fs.edit', {
        path: String(path || ''),
        oldText: String(oldText == null ? '' : oldText),
        newText: String(newText == null ? '' : newText),
        replaceAll: Boolean(replaceAll)
      })
    },
    http: {
      fetch: (url, opts) => rpc('http.fetch', Object.assign({ url: String(url || '') }, opts || {}))
    },
    invokeNoklyrTool: (name, args) => rpc('invokeNoklyrTool', { name: String(name), args: args || {} })
  };
})();
</script>''';

    final injection = '$cspMeta\n$cssVars\n$bridgeScript';
    final headMatch =
        RegExp(r'<head\b[^>]*>', caseSensitive: false).firstMatch(rawHtml);
    if (headMatch != null) {
      return '${rawHtml.substring(0, headMatch.end)}\n$injection\n${rawHtml.substring(headMatch.end)}';
    }
    return '<!doctype html><html><head><meta charset="utf-8">$injection</head><body>$rawHtml</body></html>';
  }

  static String _hex(Color c) {
    final argb = c.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    return '#$rgb';
  }
}

/// Dart-side RPC bridge powering `window.NoklyrExt` inside `ExtensionPlayerView`.
class ExtensionBridge {
  ExtensionBridge({
    required this.extension,
    required this.extensionsService,
    this.vfs,
    this.scriptRunner,
    this.aiBridge,
    this.toolsRegistry,
    this.sandboxService,
    this.activeEndpointProvider,
    this.onConfirmTool,
    this.onHaptic,
    this.onCopy,
    this.onToast,
    http.Client? httpClient,
    this.maxHttpRequestBytes = defaultMaxHttpRequestBytes,
    this.maxHttpResponseBytes = defaultMaxHttpResponseBytes,
  }) : _http = httpClient ?? http.Client();

  static const int defaultMaxHttpRequestBytes = 1024 * 1024;
  static const int defaultMaxHttpResponseBytes = 2 * 1024 * 1024;

  final NoklyrExtension extension;
  final ExtensionsService extensionsService;
  final NoklyrVfs? vfs;
  final ScriptRunnerService? scriptRunner;
  final MiniGameAiBridge? aiBridge;
  final LocalToolsRegistry? toolsRegistry;
  final SandboxService? sandboxService;
  final AgentEndpoint? Function()? activeEndpointProvider;
  final ExtensionToolConfirmCallback? onConfirmTool;
  final Future<void> Function(String style)? onHaptic;
  final Future<void> Function(String text)? onCopy;
  final Future<void> Function(String message)? onToast;
  final http.Client _http;
  final int maxHttpRequestBytes;
  final int maxHttpResponseBytes;

  String get _storageJsonPath => '${extension.rootVfsPath}/data/storage.json';
  String get _dataDirPath => '${extension.rootVfsPath}/data';

  /// Strictly blocks `/SOUL.md`, `/projects/*/SOUL.md`, `/MEMORY.md` writes,
  /// `/skills/`, `/extensions/.disabled.json`, sibling `/extensions/<other>/data/`,
  /// and secret files (`.env`, `*.pem`, `*.key`, `id_rsa*`, `.ssh/`, `*secret*`,
  /// `*token*`, `*credential*`, keystores).
  static bool isProtectedVfsPath(
    String rawNormalizedPath, {
    required String ownSlug,
    required bool isWrite,
  }) {
    final parsed = VfsPath.parse(rawNormalizedPath);
    final norm = parsed.normalized;
    final lower = norm.toLowerCase();
    final segs = parsed.segments;
    final lowerSegs = [for (final s in segs) s.toLowerCase()];

    if (lower == '/soul.md') return true;
    if (segs.length == 3 &&
        lowerSegs.first == 'projects' &&
        lowerSegs.last == 'soul.md') {
      return true;
    }
    if (lower == '/memory.md' && isWrite) return true;
    if (lowerSegs.isNotEmpty && lowerSegs.first == 'skills' && isWrite) {
      return true;
    }
    if (lower == '/extensions/.disabled.json' || lower == '/skills/.disabled.json') {
      return true;
    }
    if (segs.length >= 3 &&
        lowerSegs.first == 'extensions' &&
        lowerSegs[1] != ownSlug.toLowerCase() &&
        lowerSegs[2] == 'data') {
      return true;
    }

    for (final seg in lowerSegs) {
      if (seg == '.ssh' ||
          seg == '.env' ||
          seg.startsWith('.env.') ||
          seg.endsWith('.pem') ||
          seg.endsWith('.key') ||
          seg.endsWith('.p12') ||
          seg.endsWith('.pfx') ||
          seg.endsWith('.jks') ||
          seg.endsWith('.keystore') ||
          seg.startsWith('id_rsa') ||
          seg.startsWith('id_ed25519') ||
          seg.contains('secret') ||
          seg.contains('credential') ||
          RegExp(r'(?:^|[._-])tokens?(?:$|[._-])').hasMatch(seg)) {
        return true;
      }
    }
    return false;
  }

  /// Processes a single JSON RPC call from `NoklyrExtNative.postMessage`.
  Future<Map<String, dynamic>> handleAction(
    String action,
    Map<String, dynamic> args,
  ) async {
    try {
      final data = await _dispatch(action, args);
      return {'ok': true, 'data': data};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  Future<dynamic> _dispatch(String action, Map<String, dynamic> args) async {
    switch (action) {
      case 'haptics':
        final style = args['style']?.toString() ?? 'light';
        await onHaptic?.call(style);
        return true;
      case 'copy':
        final text = args['text']?.toString() ?? '';
        await onCopy?.call(text);
        return true;
      case 'toast':
        final msg = args['message']?.toString() ?? '';
        await onToast?.call(msg);
        return true;
      case 'storage.get':
        final key = args['key']?.toString() ?? '';
        if (key.isEmpty) throw ArgumentError('storage key is required.');
        final map = await _readStorageMap();
        return map[key];
      case 'storage.set':
        final key = args['key']?.toString() ?? '';
        if (key.isEmpty) throw ArgumentError('storage key is required.');
        final map = await _readStorageMap();
        map[key] = args['value'];
        await _writeStorageMap(map);
        return true;
      case 'storage.remove':
        final key = args['key']?.toString() ?? '';
        final map = await _readStorageMap();
        final removed = map.remove(key) != null;
        if (removed) await _writeStorageMap(map);
        return removed;
      case 'storage.keys':
        final map = await _readStorageMap();
        return map.keys.toList()..sort();
      case 'storage.clear':
        await _writeStorageMap(<String, dynamic>{});
        return true;
      case 'storage.readFile':
        final p = _resolveOwnDataPath(args['path']?.toString() ?? '');
        final read = await extensionsService.workspace.read(p);
        return read.content;
      case 'storage.writeFile':
        final p = _resolveOwnDataPath(args['path']?.toString() ?? '');
        await extensionsService.workspace.write(
          p,
          args['content']?.toString() ?? '',
        );
        return true;
      case 'storage.deleteFile':
        final p = _resolveOwnDataPath(args['path']?.toString() ?? '');
        return extensionsService.workspace.delete(p);
      case 'storage.list':
        await extensionsService.workspace.ensureInitialized();
        try {
          final list = await extensionsService.workspace.list(
            VfsPath.parse(_dataDirPath),
            depth: 3,
          );
          return [for (final e in list) e.path.substring(_dataDirPath.length)];
        } on VfsException catch (e) {
          if (e.code == VfsErrorCode.notFound) return const <String>[];
          rethrow;
        }
      case 'callTool':
        return _handleCallTool(args);
      case 'ai.ask':
        return _handleAi('ask', args);
      case 'ai.askJson':
        return _handleAi('askJson', args);
      case 'fs.ls':
        return _handleFsLs(args);
      case 'fs.read':
        return _handleFsRead(args);
      case 'fs.write':
        return _handleFsWrite(args);
      case 'fs.edit':
        return _handleFsEdit(args);
      case 'http.fetch':
        return _handleHttpFetch(args);
      case 'invokeNoklyrTool':
        return _handleInvokeNoklyrTool(args);
      default:
        throw UnsupportedError('Unknown NoklyrExt action: $action');
    }
  }

  Future<Map<String, dynamic>> _readStorageMap() async {
    await extensionsService.workspace.ensureInitialized();
    try {
      final read = await extensionsService.workspace.read(
        VfsPath.parse(_storageJsonPath),
      );
      final decoded = jsonDecode(read.content);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on VfsException catch (e) {
      if (e.code != VfsErrorCode.notFound) rethrow;
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _writeStorageMap(Map<String, dynamic> map) async {
    await extensionsService.workspace.write(
      VfsPath.parse(_storageJsonPath),
      jsonEncode(map),
    );
  }

  VfsPath _resolveOwnDataPath(String rawRel) {
    final cleaned = rawRel.trim().replaceAll('\\', '/');
    if (cleaned.isEmpty) throw ArgumentError('storage file path is required.');
    final rel = cleaned.startsWith('/') ? cleaned.substring(1) : cleaned;
    final parsed = VfsPath.parse('$_dataDirPath/$rel');
    if (!parsed.normalized.startsWith('$_dataDirPath/')) {
      throw VfsException(
        VfsErrorCode.pathTraversal,
        'Storage path escapes extension data directory.',
        path: parsed.normalized,
      );
    }
    return parsed;
  }

  Future<Map<String, dynamic>> _handleCallTool(
    Map<String, dynamic> args,
  ) async {
    final runner = scriptRunner;
    if (runner == null) {
      throw StateError('ScriptRunnerService unavailable.');
    }
    final rawName = args['name']?.toString().trim() ?? '';
    if (rawName.isEmpty) throw ArgumentError('Tool name is required.');
    final prefix = 'ext__${extension.slug}__';
    final shortName = rawName.startsWith(prefix)
        ? rawName.substring(prefix.length)
        : rawName;

    final toolDef = extension.manifest.tools
        .where((t) => t.name == shortName)
        .firstOrNull;
    if (toolDef == null) {
      throw ArgumentError(
        'Tool "$rawName" is not declared by extension "${extension.slug}".',
      );
    }
    final rawArgs = args['args'];
    final toolArgs = rawArgs is Map
        ? Map<String, dynamic>.from(rawArgs)
        : const <String, dynamic>{};
    final script = await extensionsService.readToolScript(extension, toolDef);
    return runner.run(
      runtime: toolDef.runtime,
      script: script,
      args: toolArgs,
      cwd: extension.rootVfsPath,
    );
  }

  Future<Map<String, dynamic>> _handleAi(
    String kind,
    Map<String, dynamic> args,
  ) async {
    _requirePermission('ai');
    final bridge = aiBridge;
    if (bridge == null) {
      throw StateError('AI bridge unavailable.');
    }
    final opts = args['opts'] is Map
        ? Map<String, dynamic>.from(args['opts'] as Map)
        : const <String, dynamic>{};
    return bridge.handleRequest({
      'kind': kind,
      'prompt': args['prompt']?.toString() ?? '',
      'system': opts['system'],
      'fallback': opts['fallback'],
      'maxTokens': opts['maxTokens'],
    });
  }

  NoklyrVfs _requireFsVfs() {
    _requirePermission('fs');
    final v = vfs;
    if (v == null) throw StateError('VFS unavailable.');
    return v;
  }

  void _guardFsPath(String rawPath, {required bool isWrite}) {
    final parsed = VfsPath.parse(rawPath);
    if (isProtectedVfsPath(
      parsed.normalized,
      ownSlug: extension.slug,
      isWrite: isWrite,
    )) {
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'Access denied to protected path "${parsed.normalized}".',
        path: parsed.normalized,
      );
    }
  }

  Future<List<Map<String, dynamic>>> _handleFsLs(
    Map<String, dynamic> args,
  ) async {
    final v = _requireFsVfs();
    final path = args['path']?.toString().trim().isNotEmpty == true
        ? args['path'].toString().trim()
        : '/';
    _guardFsPath(path, isWrite: false);
    final policy = await v.resolvePolicy(path, VfsOperation.list);
    if (policy == ToolPolicy.deny) {
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'VFS list denied by policy.',
        path: path,
      );
    }
    final depth = (args['depth'] as num?)?.toInt() ?? 1;
    final entries = await v.list(path, depth: depth);
    return [
      for (final e in entries)
        if (!isProtectedVfsPath(
          e.path,
          ownSlug: extension.slug,
          isWrite: false,
        ))
          e.toJson(),
    ];
  }

  Future<Map<String, dynamic>> _handleFsRead(Map<String, dynamic> args) async {
    final v = _requireFsVfs();
    final path = args['path']?.toString().trim() ?? '';
    if (path.isEmpty) throw ArgumentError('path is required.');
    _guardFsPath(path, isWrite: false);
    final policy = await v.resolvePolicy(path, VfsOperation.read);
    if (policy == ToolPolicy.deny) {
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'VFS read denied by policy.',
        path: path,
      );
    }
    final res = await v.read(
      path,
      startLine: (args['startLine'] as num?)?.toInt(),
      endLine: (args['endLine'] as num?)?.toInt(),
      maxChars: ((args['maxChars'] as num?)?.toInt() ?? 32000).clamp(256, 128000),
    );
    return res.toJson();
  }

  Future<Map<String, dynamic>> _handleFsWrite(
    Map<String, dynamic> args,
  ) async {
    final v = _requireFsVfs();
    final path = args['path']?.toString().trim() ?? '';
    if (path.isEmpty) throw ArgumentError('path is required.');
    _guardFsPath(path, isWrite: true);
    final policy = await v.resolvePolicy(path, VfsOperation.write);
    if (policy == ToolPolicy.deny) {
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'VFS write denied by policy.',
        path: path,
      );
    }
    final entry = await v.write(path, args['content']?.toString() ?? '');
    return entry.toJson();
  }

  Future<Map<String, dynamic>> _handleFsEdit(Map<String, dynamic> args) async {
    final v = _requireFsVfs();
    final path = args['path']?.toString().trim() ?? '';
    if (path.isEmpty) throw ArgumentError('path is required.');
    _guardFsPath(path, isWrite: true);
    final policy = await v.resolvePolicy(path, VfsOperation.edit);
    if (policy == ToolPolicy.deny) {
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'VFS edit denied by policy.',
        path: path,
      );
    }
    final res = await v.edit(
      path,
      oldText: args['oldText']?.toString() ?? '',
      newText: args['newText']?.toString() ?? '',
      replaceAll: args['replaceAll'] == true,
    );
    return res.toJson();
  }

  Future<Map<String, dynamic>> _handleHttpFetch(
    Map<String, dynamic> args,
  ) async {
    _requirePermission('http');
    final rawUrl = args['url']?.toString().trim() ?? '';
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        (uri.scheme.toLowerCase() != 'https' &&
            uri.scheme.toLowerCase() != 'http') ||
        uri.host.isEmpty) {
      throw ArgumentError('Valid http/https URL required (got "$rawUrl").');
    }

    final method = (args['method']?.toString().trim().toUpperCase() ?? 'GET');
    const allowedMethods = {'GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD'};
    if (!allowedMethods.contains(method)) {
      throw ArgumentError('Unsupported HTTP method: $method');
    }

    final timeoutMs =
        ((args['timeoutMs'] as num?)?.toInt() ?? 15000).clamp(1000, 30000);
    final req = http.Request(method, uri);
    if (args['headers'] is Map) {
      for (final entry in (args['headers'] as Map).entries) {
        final k = entry.key.toString().trim();
        if (k.isNotEmpty) req.headers[k] = entry.value.toString();
      }
    }
    if (args['body'] != null && method != 'GET' && method != 'HEAD') {
      final rawBody = args['body'];
      final bodyText = rawBody is String ? rawBody : jsonEncode(rawBody);
      final bodyBytes = utf8.encode(bodyText);
      if (bodyBytes.length > maxHttpRequestBytes) {
        throw FormatException(
          'HTTP request body exceeds limit ($maxHttpRequestBytes bytes).',
        );
      }
      req.bodyBytes = bodyBytes;
    }

    final streamed = await _http
        .send(req)
        .timeout(Duration(milliseconds: timeoutMs));
    final contentLen = streamed.contentLength;
    if (contentLen != null && contentLen > maxHttpResponseBytes) {
      await streamed.stream.drain<void>().catchError((_) {});
      throw FormatException(
        'HTTP response exceeds limit ($contentLen > $maxHttpResponseBytes bytes).',
      );
    }

    final builder = BytesBuilder(copy: false);
    await for (final chunk
        in streamed.stream.timeout(Duration(milliseconds: timeoutMs))) {
      if (builder.length + chunk.length > maxHttpResponseBytes) {
        throw FormatException(
          'HTTP response exceeds limit ($maxHttpResponseBytes bytes).',
        );
      }
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    final text = utf8.decode(bytes, allowMalformed: true);
    dynamic parsedJson;
    final contentType = streamed.headers['content-type']?.toLowerCase() ?? '';
    if (contentType.contains('json') ||
        text.trimLeft().startsWith('{') ||
        text.trimLeft().startsWith('[')) {
      try {
        parsedJson = jsonDecode(text);
      } catch (_) {}
    }

    return {
      'ok': streamed.statusCode >= 200 && streamed.statusCode < 300,
      'status': streamed.statusCode,
      'statusText': streamed.reasonPhrase ?? '',
      'headers': streamed.headers,
      'text': text,
      'json': ?parsedJson,
    };
  }

  Future<dynamic> _handleInvokeNoklyrTool(Map<String, dynamic> args) async {
    if (!extension.manifest.hasPermission('tools') &&
        !extension.manifest.hasPermission('noklyr_tools')) {
      throw StateError(
        'Permission "tools" required in manifest.json to invoke Noklyr tools.',
      );
    }
    final registry = toolsRegistry;
    if (registry == null) {
      throw StateError('LocalToolsRegistry unavailable.');
    }
    final toolName = args['name']?.toString().trim() ?? '';
    if (toolName.isEmpty) throw ArgumentError('Tool name is required.');
    final toolArgs = args['args'] is Map
        ? Map<String, dynamic>.from(args['args'] as Map)
        : const <String, dynamic>{};

    final activeEp = activeEndpointProvider?.call();
    if (toolName.startsWith('fs_') || toolName.startsWith('sandbox_exec') || toolName == 'sandbox_test_ui') {
      final v = vfs;
      if (v == null) {
        throw StateError('VFS unavailable for $toolName.');
      }
      if (toolName.startsWith('fs_')) {
        final targetPath =
            (toolArgs['path'] ?? toolArgs['base_path'] ?? '/').toString();
        _guardFsPath(
          targetPath,
          isWrite:
              toolName == 'fs_write' ||
              toolName == 'fs_edit' ||
              toolName == 'fs_delete',
        );
      }
      final fileHost = FileDrivenToolHost(
        vfs: v,
        inner: _DummyToolHost(registry),
        sandboxService: sandboxService,
      );
      final ep =
          activeEp ??
          AgentEndpoint(
            id: 'ext_${extension.slug}',
            label: extension.name,
            baseUrl: '',
            kind: AgentBackendKind.localOnDevice,
            executionMode: AgentExecutionMode.policy,
            toolCallingMode: ToolCallingMode.fileDriven,
            enableTools: true,
            createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          );
      final catList = await fileHost.catalog(ep);
      final toolDef = catList.where((t) => t.name == toolName).firstOrNull;
      if (toolDef == null) {
        throw ArgumentError('Noklyr tool "$toolName" is unavailable.');
      }
      final decision = await fileHost.decide(ep, toolDef, toolArgs);
      if (decision == EffectiveToolDecision.deny) {
        throw StateError('Permission denied by Noklyr policy (DENY).');
      }
      if (decision == EffectiveToolDecision.confirm) {
        final confirmed = await _confirmToolInvocation(
          registry: registry,
          tool: toolDef,
          arguments: toolArgs,
        );
        if (!confirmed) {
          throw StateError('Tool execution denied by user.');
        }
      }
      final rawOut = await fileHost.execute(toolDef, toolArgs);
      return _decodeOutputOrString(rawOut);
    }

    final toolDef = await registry.resolveToolByName(
      toolName,
      endpoint: activeEp,
    );
    if (toolDef == null) {
      throw ArgumentError('Unknown Noklyr tool: $toolName');
    }

    final decision = await registry.evaluatePolicy(
      mode: activeEp?.executionMode ?? AgentExecutionMode.policy,
      tool: toolDef,
      arguments: toolArgs,
    );
    if (decision == EffectiveToolDecision.deny) {
      throw StateError('Permission denied by Noklyr policy (DENY).');
    }
    if (decision == EffectiveToolDecision.confirm) {
      final confirmed = await _confirmToolInvocation(
        registry: registry,
        tool: toolDef,
        arguments: toolArgs,
      );
      if (!confirmed) {
        throw StateError('Tool execution denied by user.');
      }
    }

    final rawOut = await registry.executeTool(
      toolDef,
      toolArgs,
      callerEndpoint: activeEp,
    );
    return _decodeOutputOrString(rawOut);
  }

  Future<bool> _confirmToolInvocation({
    required LocalToolsRegistry registry,
    required HarnessToolDefinition tool,
    required Map<String, dynamic> arguments,
  }) async {
    final handler = onConfirmTool;
    if (handler == null) return false;
    final category = registry.categoryFor(tool);
    return handler(
      tool: tool,
      category: category,
      arguments: arguments,
      projectName: registry.activeProjectName,
    );
  }

  void _requirePermission(String perm) {
    if (!extension.manifest.hasPermission(perm)) {
      throw StateError(
        'Permission "$perm" required in /extensions/${extension.slug}/manifest.json.',
      );
    }
  }

  static dynamic _decodeOutputOrString(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }
}

class _DummyToolHost implements ContextualToolHost {
  _DummyToolHost(this.registry);

  final LocalToolsRegistry registry;

  @override
  List<String> get issues => registry.mcpIssues;

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) =>
      registry.buildToolCatalog(endpoint);

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async => null;

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) =>
      registry.evaluatePolicy(
        mode: endpoint.executionMode,
        tool: tool,
        arguments: arguments,
      );

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) =>
      registry.executeTool(tool, arguments);

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) =>
      registry.executeTool(tool, arguments, callerEndpoint: endpoint);
}
