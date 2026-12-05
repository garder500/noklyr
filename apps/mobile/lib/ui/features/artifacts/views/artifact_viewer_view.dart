import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/editorial_markdown.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Full-screen viewer & inline editor for any [AppArtifact]
/// (SVG, interactive HTML, Markdown, base64 images, JSON, CSS/JS, text).
class ArtifactViewerView extends StatefulWidget {
  const ArtifactViewerView({
    super.key,
    required this.artifact,
    required this.repository,
    this.readOnly = false,
  });

  final AppArtifact artifact;
  final ArtifactsRepository repository;
  final bool readOnly;

  @override
  State<ArtifactViewerView> createState() => _ArtifactViewerViewState();
}

class _ArtifactViewerViewState extends State<ArtifactViewerView> {
  late AppArtifact _artifact;
  List<AppArtifact> _globals = const [];
  WebViewController? _webCtrl;
  bool _webUnavailable = false;
  bool _showSource = false;
  bool _loadedOnce = false;

  bool get _hasRichPreview =>
      _artifact.isSvg ||
      _artifact.isHtml ||
      _artifact.isMarkdown ||
      _artifact.isRasterImage;

  @override
  void initState() {
    super.initState();
    _artifact = widget.artifact;
    _initWebControllerIfNeeded();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedOnce) {
      _loadedOnce = true;
      unawaited(_refresh());
    } else if (_artifact.isSvg || _artifact.isHtml) {
      _loadWebPreview();
    }
  }

  void _initWebControllerIfNeeded() {
    if (!(_artifact.isSvg || _artifact.isHtml)) return;
    if (_webCtrl != null || _webUnavailable) return;
    try {
      _webCtrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted);
    } catch (_) {
      _webUnavailable = true;
    }
  }

  Future<void> _refresh() async {
    try {
      final fresh = await widget.repository.getById(_artifact.id);
      final globals = await widget.repository.listGlobal();
      if (!mounted) return;
      setState(() {
        if (fresh != null) _artifact = fresh;
        _globals = globals;
        _initWebControllerIfNeeded();
      });
      _loadWebPreview();
    } catch (_) {
      if (mounted) _loadWebPreview();
    }
  }

  void _loadWebPreview() {
    final ctrl = _webCtrl;
    if (ctrl == null || !(_artifact.isSvg || _artifact.isHtml)) return;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgHex = _colorHex(cs.surface);
    final surfaceHex = _colorHex(
      isDark ? NoklyrColors.darkSurface : NoklyrColors.lightSurface,
    );
    final textHex = _colorHex(cs.onSurface);
    final accentHex = _colorHex(cs.primary);

    final cssVars = '''
<style data-noklyr-artifact-theme>
:root {
  color-scheme: ${isDark ? 'dark' : 'light'};
  --noklyr-bg: $bgHex;
  --noklyr-surface: $surfaceHex;
  --noklyr-text: $textHex;
  --noklyr-accent: $accentHex;
}
</style>''';

    final String htmlToLoad;
    if (_artifact.isSvg) {
      htmlToLoad = '''
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
$cssVars
<style>
  html, body {
    margin: 0; padding: 16px; width: 100%; height: 100%; box-sizing: border-box;
    background: $bgHex; color: $textHex;
    display: flex; align-items: center; justify-content: center;
  }
  svg { max-width: 100%; max-height: 100%; width: auto; height: auto; }
</style>
</head>
<body>${_artifact.content}</body>
</html>''';
    } else {
      final bundled = MiniGameArtifactBundler.bundle(
        _artifact.content,
        _artifact.isGlobal ? const [] : [_artifact],
        globalArtifacts: _globals,
      );
      final headMatch = RegExp(
        r'<head\b[^>]*>',
        caseSensitive: false,
      ).firstMatch(bundled.html);
      if (headMatch != null) {
        htmlToLoad = '${bundled.html.substring(0, headMatch.end)}\n$cssVars\n'
            '${bundled.html.substring(headMatch.end)}';
      } else {
        htmlToLoad = '<!doctype html><html><head>'
            '<meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width, initial-scale=1">'
            '$cssVars</head><body>${bundled.html}</body></html>';
      }
    }

    try {
      ctrl.setBackgroundColor(cs.surface);
      ctrl.loadHtmlString(htmlToLoad);
    } catch (_) {}
  }

  static String _colorHex(Color c) {
    final rgb = c.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes o';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} Ko';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} Mo';
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(label), duration: const Duration(milliseconds: 1300)),
    );
  }

  Future<void> _editArtifact() async {
    if (_artifact.isBase64 || widget.readOnly) return;
    final titleCtrl = TextEditingController(text: _artifact.title);
    final descCtrl = TextEditingController(text: _artifact.description);
    final contentCtrl = TextEditingController(text: _artifact.content);
    String? error;

    final saved = await showDialog<AppArtifact>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Modifier ${_artifact.name}'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Titre (optionnel)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Description (optionnelle)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: contentCtrl,
                    maxLines: 10,
                    minLines: 6,
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 11),
                    decoration: const InputDecoration(
                      labelText: 'Contenu',
                      alignLabelWithHint: true,
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: NoklyrTheme.monoStyle(ctx, fontSize: 10).copyWith(
                        color: Theme.of(ctx).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final next = await widget.repository.upsertArtifact(
                    scope: _artifact.scope,
                    scopeId: _artifact.scopeId,
                    name: _artifact.name,
                    title: titleCtrl.text,
                    description: descCtrl.text,
                    content: contentCtrl.text,
                    mimeType: _artifact.mimeType,
                    isBase64: false,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop(next);
                } catch (e) {
                  setDialogState(() => error = e.toString());
                }
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    descCtrl.dispose();
    contentCtrl.dispose();

    if (saved == null || !mounted) return;
    setState(() => _artifact = saved);
    _loadWebPreview();
  }

  Future<void> _confirmDelete() async {
    if (widget.readOnly) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer l\'artifact ?'),
        content: Text(_artifact.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.repository.deleteById(_artifact.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  String _formattedSource() {
    if (_artifact.isBase64) {
      return '[Binaire Base64 · ${_artifact.mimeType} · ${_formatBytes(_artifact.sizeBytes)}]\n\n'
          '${_artifact.content}';
    }
    if (_artifact.isJson) {
      try {
        final decoded = jsonDecode(_artifact.content);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {}
    }
    return _artifact.content;
  }

  Widget _buildPreviewBody(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_artifact.isMarkdown) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: EditorialMarkdown(text: _artifact.content),
      );
    }
    if (_artifact.isRasterImage) {
      try {
        final bytes = base64Decode(
          _artifact.content.replaceAll(RegExp(r'\s+'), ''),
        );
        return Container(
          color: cs.surface,
          alignment: Alignment.center,
          child: InteractiveViewer(
            minScale: 0.4,
            maxScale: 5.0,
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
        );
      } catch (_) {
        return _buildSourceView(context);
      }
    }
    if ((_artifact.isSvg || _artifact.isHtml) &&
        !_webUnavailable &&
        _webCtrl != null) {
      return WebViewWidget(controller: _webCtrl!);
    }
    return _buildSourceView(context);
  }

  Widget _buildSourceView(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SelectableText(
        _formattedSource(),
        style: NoklyrTheme.monoStyle(context, fontSize: 11.5).copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          height: 1.45,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showRich = _hasRichPreview && !_showSource;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _artifact.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            Text(
              '${_artifact.scope.label} · ${_artifact.mimeType} · ${_formatBytes(_artifact.sizeBytes)}',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          if (_hasRichPreview)
            IconButton(
              tooltip: _showSource ? 'Voir l\'aperçu' : 'Voir le code source',
              icon: Icon(
                _showSource ? Icons.visibility_outlined : Icons.code,
                size: 20,
              ),
              onPressed: () => setState(() => _showSource = !_showSource),
            ),
          IconButton(
            tooltip: 'Copier le contenu',
            icon: const Icon(Icons.copy_outlined, size: 19),
            onPressed: () => _copy(_artifact.content, 'Contenu copié'),
          ),
          if (!widget.readOnly && !_artifact.isBase64)
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit_outlined, size: 19),
              onPressed: _editArtifact,
            ),
          if (!widget.readOnly)
            IconButton(
              tooltip: 'Supprimer',
              icon: const Icon(Icons.delete_outline, size: 19),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(bottom: BorderSide(color: cs.outline)),
            ),
            child: Row(
              children: [
                NoklyrStatusPill(
                  label: _artifact.scope.label.toUpperCase(),
                  tone: _artifact.isGlobal
                      ? NoklyrTone.success
                      : NoklyrTone.neutral,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _copy(
                      _artifact.refUri,
                      'Référence ${_artifact.refUri} copiée',
                    ),
                    child: Text(
                      _artifact.refUri,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Copier la référence',
                  icon: const Icon(Icons.link, size: 16),
                  onPressed: () => _copy(
                    _artifact.refUri,
                    'Référence ${_artifact.refUri} copiée',
                  ),
                ),
              ],
            ),
          ),
          if (_artifact.description.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: cs.outline)),
              ),
              child: Text(
                _artifact.description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          Expanded(
            child: showRich
                ? _buildPreviewBody(context)
                : _buildSourceView(context),
          ),
        ],
      ),
    );
  }
}
