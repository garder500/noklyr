import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/editorial_markdown.dart';
import 'package:noklyr/ui/features/artifacts/views/artifact_editor_view.dart';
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

  static String _formatBytes(BuildContext context, int bytes) {
    if (bytes < 1024) return context.tr('$bytes o', '$bytes B');
    if (bytes < 1024 * 1024) {
      return context.tr(
        '${(bytes / 1024).toStringAsFixed(1)} Ko',
        '${(bytes / 1024).toStringAsFixed(1)} KB',
      );
    }
    return context.tr(
      '${(bytes / (1024 * 1024)).toStringAsFixed(2)} Mo',
      '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB',
    );
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(label), duration: const Duration(milliseconds: 1300)),
    );
  }

  Future<void> _editArtifact() async {
    if (_artifact.isBase64 || widget.readOnly) return;
    final saved = await Navigator.of(context).push<AppArtifact>(
      MaterialPageRoute<AppArtifact>(
        builder: (_) => ArtifactEditorView(
          repository: widget.repository,
          existing: _artifact,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _artifact = saved);
    _loadWebPreview();
  }

  Future<void> _confirmDelete() async {
    if (widget.readOnly) return;
    final ok = await showNoklyrDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ctx.tr("Supprimer l'artifact ?", 'Delete artifact?'),
        ),
        content: Text(_artifact.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionDelete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.repository.deleteById(_artifact.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  String _formattedSource(BuildContext context) {
    if (_artifact.isFileBacked) {
      return '[${context.tr('Fichier binaire', 'Binary file')} · ${_artifact.mimeType} · ${_formatBytes(context, _artifact.sizeBytes)}]\n'
          '${context.tr('Stockage', 'Storage')} : ${_artifact.storagePath}\n'
          'SHA-256 : ${_artifact.sha256}';
    }
    if (_artifact.isBase64) {
      return '[${context.tr('Binaire Base64', 'Base64 binary')} · ${_artifact.mimeType} · ${_formatBytes(context, _artifact.sizeBytes)}]\n\n'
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
      if (_artifact.isFileBacked) {
        final file = File(_artifact.storagePath!);
        if (file.existsSync()) {
          return Container(
            color: cs.surface,
            alignment: Alignment.center,
            child: InteractiveViewer(
              minScale: 0.4,
              maxScale: 5.0,
              child: Image.file(
                file,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => _buildSourceView(context),
              ),
            ),
          );
        }
      }
      final bytes = readArtifactBytesSync(_artifact);
      if (bytes != null) {
        return Container(
          color: cs.surface,
          alignment: Alignment.center,
          child: InteractiveViewer(
            minScale: 0.4,
            maxScale: 5.0,
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _buildSourceView(context),
            ),
          ),
        );
      }
      return _buildSourceView(context);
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
        _formattedSource(context),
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
              '${_artifact.scope.label} · ${_artifact.mimeType} · ${_formatBytes(context, _artifact.sizeBytes)}',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          if (_hasRichPreview)
            IconButton(
              tooltip: _showSource
                  ? context.tr("Voir l'aperçu", 'View preview')
                  : context.tr('Voir le code source', 'View source'),
              icon: Icon(
                _showSource ? Icons.visibility_outlined : Icons.code,
                size: 20,
              ),
              onPressed: () => setState(() => _showSource = !_showSource),
            ),
          IconButton(
            tooltip: _artifact.isFileBacked
                ? context.tr('Copier la référence', 'Copy reference')
                : context.tr('Copier le contenu', 'Copy content'),
            icon: const Icon(Icons.copy_outlined, size: 19),
            onPressed: () => _artifact.isFileBacked
                ? _copy(
                    _artifact.refUri,
                    context.tr(
                      'Référence ${_artifact.refUri} copiée',
                      'Reference ${_artifact.refUri} copied',
                    ),
                  )
                : _copy(
                    _artifact.content,
                    context.tr('Contenu copié', 'Content copied'),
                  ),
          ),
          if (!widget.readOnly && !_artifact.isBase64)
            IconButton(
              tooltip: context.l10n.actionEdit,
              icon: const Icon(Icons.edit_outlined, size: 19),
              onPressed: _editArtifact,
            ),
          if (!widget.readOnly)
            IconButton(
              tooltip: context.l10n.actionDelete,
              icon: const Icon(Icons.delete_outline, size: 19),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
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
                        context.tr(
                          'Référence ${_artifact.refUri} copiée',
                          'Reference ${_artifact.refUri} copied',
                        ),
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
                    tooltip: context.tr(
                      'Copier la référence',
                      'Copy reference',
                    ),
                    icon: const Icon(Icons.link, size: 16),
                    onPressed: () => _copy(
                      _artifact.refUri,
                      context.tr(
                        'Référence ${_artifact.refUri} copiée',
                        'Reference ${_artifact.refUri} copied',
                      ),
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
      ),
    );
  }
}
