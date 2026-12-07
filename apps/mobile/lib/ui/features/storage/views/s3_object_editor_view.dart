import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Inline text/YAML/JSON editor and image previewer for an S3 object.
class S3ObjectEditorView extends StatefulWidget {
  const S3ObjectEditorView({
    super.key,
    required this.entry,
    required this.viewModel,
    this.initialContent,
  });

  final S3ObjectEntry entry;
  final StorageViewModel viewModel;

  /// When non-null, skips initial GET (used when creating a brand new text file).
  final String? initialContent;

  @override
  State<S3ObjectEditorView> createState() => _S3ObjectEditorViewState();
}

class _S3ObjectEditorViewState extends State<S3ObjectEditorView> {
  final _textCtrl = TextEditingController();
  Uint8List? _rawBytes;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialContent != null) {
      _textCtrl.text = widget.initialContent!;
      _loading = false;
      _dirty = true;
    } else {
      _loadObject();
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadObject() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await widget.viewModel.getObjectBytes(widget.entry.key);
      if (!mounted) return;
      _rawBytes = bytes;
      if (!widget.entry.isImage) {
        _textCtrl.text = utf8.decode(bytes, allowMalformed: true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.viewModel.putTextFile(widget.entry.key, _textCtrl.text);
      if (!mounted) return;
      setState(() => _dirty = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Enregistré sur S3 (PUT Object SigV4)',
              'Saved to S3 (PUT Object SigV4)',
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyPresignedUrl() async {
    final uri = widget.viewModel.generatePresignedUrl(widget.entry.key);
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            'URL présignée GET (15 min) copiée',
            'Presigned GET URL (15m) copied',
          ),
        ),
      ),
    );
  }

  Future<void> _downloadLocally() async {
    try {
      final bytes =
          _rawBytes ?? await widget.viewModel.getObjectBytes(widget.entry.key);
      final dir = await getApplicationDocumentsDirectory();
      final outPath = p.join(dir.path, widget.entry.name);
      await File(outPath).writeAsBytes(bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Enregistré localement dans $outPath',
              'Saved locally to $outPath',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Échec du téléchargement : $e', 'Download failed: $e'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final canEditText = widget.initialContent != null ||
        widget.entry.isTextEditable ||
        !widget.entry.isImage;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.entry.name,
              style: NoklyrTheme.monoStyle(context, fontSize: 14)
                  .copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
            ),
            Text(
              widget.viewModel.activeBucket ??
                  widget.viewModel.selectedProfile?.label ??
                  '',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: context.tr(
              'Copier URL présignée (15 min)',
              'Copy Presigned URL (15m)',
            ),
            onPressed: _copyPresignedUrl,
            icon: const Icon(Icons.link, size: 20),
          ),
          IconButton(
            tooltip: context.tr('Télécharger', 'Download'),
            onPressed: _downloadLocally,
            icon: const Icon(Icons.download_outlined, size: 20),
          ),
          if (canEditText)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: (_saving || !_dirty) ? null : _save,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                ),
                child: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(context.l10n.actionSave),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      style: NoklyrTheme.monoStyle(context)
                          .copyWith(color: cs.error),
                    ),
                  ),
                )
              : widget.entry.isImage && _rawBytes != null
                  ? Center(
                      child: InteractiveViewer(
                        child: Image.memory(_rawBytes!),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: _textCtrl,
                        expands: true,
                        maxLines: null,
                        minLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(color: cs.onSurface, height: 1.45),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: cs.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: cs.outline),
                          ),
                        ),
                        onChanged: (_) {
                          if (!_dirty) setState(() => _dirty = true);
                        },
                      ),
                    ),
      ),
    );
  }
}
