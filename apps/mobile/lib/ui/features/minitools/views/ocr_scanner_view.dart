import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/cockpit/views/translate_view.dart';

/// On-device ML Kit OCR Scanner: capture a photo or pick any image/screenshot,
/// extract text 100% locally, then copy or jump straight into Translate Pro.
class OcrScannerView extends StatefulWidget {
  const OcrScannerView({
    super.key,
    required this.mlKit,
    required this.onDeviceAi,
  });

  final MlKitToolsService mlKit;
  final OnDeviceAiService onDeviceAi;

  @override
  State<OcrScannerView> createState() => _OcrScannerViewState();
}

class _OcrScannerViewState extends State<OcrScannerView> {
  final _textCtrl = TextEditingController();
  String? _imagePath;
  bool _processing = false;
  String? _error;
  int _blockCount = 0;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _captureAndScan() async {
    setState(() {
      _error = null;
      _processing = true;
    });
    try {
      final path = await widget.mlKit.capturePhoto();
      if (path == null) {
        if (mounted) setState(() => _processing = false);
        return;
      }
      await _runOcr(path);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _processing = false;
        });
      }
    }
  }

  Future<void> _pickAndScan() async {
    setState(() {
      _error = null;
      _processing = true;
    });
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (picked.isEmpty || picked.first.path == null) {
        if (mounted) setState(() => _processing = false);
        return;
      }
      await _runOcr(picked.first.path!);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _processing = false;
        });
      }
    }
  }

  Future<void> _runOcr(String path) async {
    final res = await widget.mlKit.ocrFromFile(path);
    if (!mounted) return;
    setState(() {
      _imagePath = path;
      _textCtrl.text = res.text;
      _blockCount = res.blocks.length;
      _processing = false;
      if (res.text.trim().isEmpty) {
        _error = 'No text detected in this image.';
      }
    });
  }

  void _copy() {
    if (_textCtrl.text.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: _textCtrl.text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied OCR text'),
        duration: Duration(milliseconds: 1100),
      ),
    );
  }

  void _openInTranslate() {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TranslateView(
          onDeviceAi: widget.onDeviceAi,
          mlKit: widget.mlKit,
          initialText: text,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OCR Scanner'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _processing ? null : _captureAndScan,
                    icon: const Icon(Icons.camera_alt_outlined, size: 17),
                    label: const Text('Camera'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _processing ? null : _pickAndScan,
                    icon: const Icon(Icons.photo_library_outlined, size: 17),
                    label: const Text('Gallery'),
                  ),
                ),
              ],
            ),
            if (_processing) ...[
              const SizedBox(height: 20),
              const Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              NoklyrErrorBanner(
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
            ],
            if (_imagePath != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 170,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border.all(color: cs.outline),
                  ),
                  child: Image.file(
                    File(_imagePath!),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.outline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: cs.outline)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'EXTRACTED TEXT${_blockCount > 0 ? ' · $_blockCount BLOCKS' : ''}',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10)
                              .copyWith(
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        if (_textCtrl.text.trim().isNotEmpty) ...[
                          InkWell(
                            onTap: _copy,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                'Copy',
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 10.5,
                                ).copyWith(color: cs.onSurface),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: _openInTranslate,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                'Translate →',
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 10.5,
                                ).copyWith(
                                  color: const Color(0xFF4ADE80),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  TextField(
                    controller: _textCtrl,
                    minLines: 6,
                    maxLines: 14,
                    onChanged: (_) => setState(() {}),
                    style: NoklyrTheme.monoStyle(context, fontSize: 12)
                        .copyWith(color: cs.onSurface, height: 1.5),
                    decoration: InputDecoration(
                      hintText:
                          'Take a photo of a terminal, server screen, invoice, or pick a screenshot...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
