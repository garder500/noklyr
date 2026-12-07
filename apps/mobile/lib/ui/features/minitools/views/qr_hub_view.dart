import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

enum _QrMode { scan, generate }

/// On-device ML Kit QR / Barcode Scanner & ZXing QR Generator.
class QrHubView extends StatefulWidget {
  const QrHubView({
    super.key,
    required this.mlKit,
  });

  final MlKitToolsService mlKit;

  @override
  State<QrHubView> createState() => _QrHubViewState();
}

class _QrHubViewState extends State<QrHubView> {
  _QrMode _mode = _QrMode.scan;
  final _genCtrl = TextEditingController();
  List<ScannedBarcode> _scanned = const [];
  Uint8List? _qrPng;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _genCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanFromCamera() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final path = await widget.mlKit.capturePhoto();
      if (path == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final results = await widget.mlKit.scanBarcodeFromFile(path);
      if (!mounted) return;
      setState(() {
        _scanned = results;
        _busy = false;
        if (results.isEmpty) {
          _error = 'No QR code or barcode detected in photo.';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  Future<void> _scanFromGallery() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (picked.isEmpty || picked.first.path == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final results = await widget.mlKit.scanBarcodeFromFile(picked.first.path!);
      if (!mounted) return;
      setState(() {
        _scanned = results;
        _busy = false;
        if (results.isEmpty) {
          _error = context.tr(
            'Aucun QR code ou code-barres détecté dans l’image.',
            'No QR code or barcode detected in image.',
          );
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  Future<void> _generateQr() async {
    final text = _genCtrl.text.trim();
    if (text.isEmpty) {
      setState(
        () => _error = context.tr(
          'Saisissez d’abord un texte ou une URL à encoder.',
          'Enter text or a URL to encode first.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await widget.mlKit.generateQrPng(text, size: 512);
      if (!mounted) return;
      setState(() {
        _qrPng = bytes;
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  String _classifyPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return 'URL';
    }
    if (trimmed.startsWith('WIFI:')) return 'WI-FI';
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map &&
            (decoded.containsKey('pubkey') ||
                decoded.containsKey('server_pubkey'))) {
          return 'NOKLYR PAIRING';
        }
        return 'JSON';
      } catch (_) {}
    }
    return 'TEXT';
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('Contenu copié', 'Copied payload')),
        duration: const Duration(milliseconds: 1100),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('QR & Barcode Hub')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
          children: [
            SegmentedButton<_QrMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: _QrMode.scan,
                  label: Text(context.tr('Scanner', 'Scan')),
                ),
                ButtonSegment(
                  value: _QrMode.generate,
                  label: Text(context.tr('Générer', 'Generate')),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (v) => setState(() {
                _mode = v.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              NoklyrErrorBanner(
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
            ],
            if (_mode == _QrMode.scan) ...[
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _scanFromCamera,
                      icon: const Icon(Icons.qr_code_scanner, size: 17),
                      label: Text(
                        context.tr('Scanner caméra', 'Scan Camera'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _scanFromGallery,
                      icon: const Icon(Icons.photo_library_outlined, size: 17),
                      label: Text(
                        context.tr('Depuis une image', 'From Image'),
                      ),
                    ),
                  ),
                ],
              ),
              if (_busy) ...[
                const SizedBox(height: 20),
                const Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ],
              if (_scanned.isNotEmpty) ...[
                const SizedBox(height: 14),
                for (final b in _scanned) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: cs.outline),
                              ),
                              child: Text(
                                _classifyPayload(b.rawValue),
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 10,
                                ).copyWith(
                                  color: const Color(0xFF4ADE80),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Spacer(),
                            InkWell(
                              onTap: () => _copy(b.rawValue),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.copy_outlined,
                                    size: 14,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    context.l10n.actionCopy,
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10.5,
                                    ).copyWith(color: cs.onSurface),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          b.rawValue,
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: cs.onSurface, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ] else if (!_busy) ...[
                const SizedBox(height: 24),
                Text(
                  context.tr(
                    'Scannez tout QR code ou code-barres localement via ML Kit.\nDétecte automatiquement l’appairage noklyr-mcp, les URL, Wi-Fi et JSON.',
                    'Scan any QR code or barcode locally via ML Kit.\nAuto-detects noklyr-mcp pairing payloads, URLs, Wi-Fi, and JSON.',
                  ),
                  textAlign: TextAlign.center,
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                ),
              ],
            ] else ...[
              TextField(
                controller: _genCtrl,
                maxLines: 4,
                style: NoklyrTheme.monoStyle(context, fontSize: 12)
                    .copyWith(color: cs.onSurface),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Texte, URL ou JSON à encoder',
                    'Text, URL, or JSON to encode',
                  ),
                  hintText: 'https://...',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _busy ? null : _generateQr,
                child: Text(
                  context.tr('Générer le QR code', 'Generate QR Code'),
                ),
              ),
              if (_qrPng != null) ...[
                const SizedBox(height: 18),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Image.memory(
                      _qrPng!,
                      width: 240,
                      height: 240,
                      filterQuality: FilterQuality.none,
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
