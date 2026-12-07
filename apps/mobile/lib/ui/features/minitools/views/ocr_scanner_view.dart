import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/cockpit/views/translate_view.dart';

enum _LensMode { select, translateAr }

/// Noklyr Lens (Google Lens-style On-Device AR OCR & Overlaid Translation):
/// - Supports Latin & Japanese+Latin ML Kit OCR with exact bounding boxes
/// - `Sélection`: tap detected text blocks directly on the photo to select & copy
/// - `Traduire AR`: translates every block locally via ML Kit and overlays translations on the photo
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
  static const _targetLangs = [
    'French',
    'English',
    'Chinese',
    'Japanese',
    'Spanish',
    'German',
  ];
  static const _scripts = <(String id, String label)>[
    ('latin', 'Latin'),
    ('chinese', 'ZH + Latin'),
    ('japanese', 'JP + Latin'),
    ('korean', 'KO + Latin'),
  ];

  _LensMode _mode = _LensMode.select;
  String _script = 'latin'; // 'latin', 'chinese', 'japanese', 'korean'
  String _targetLang = 'French';

  String? _imagePath;
  OcrResult? _ocr;
  final Set<int> _selectedIndices = {};
  final Map<int, String> _translatedBlocks = {};

  bool _processing = false;
  bool _translatingAr = false;
  String? _error;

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
    final res = await widget.mlKit.ocrFromFile(path, script: _script);
    if (!mounted) return;
    setState(() {
      _imagePath = path;
      _ocr = res;
      _selectedIndices
        ..clear()
        ..addAll(List.generate(res.blockRects.length, (i) => i));
      _translatedBlocks.clear();
      _processing = false;
      if (res.text.trim().isEmpty) {
        _error = context.tr(
          'Aucun texte détecté dans cette image.',
          'No text detected in this image.',
        );
      }
    });
    if (_mode == _LensMode.translateAr && res.blockRects.isNotEmpty) {
      await _translateAllBlocks();
    }
  }

  Future<void> _translateAllBlocks() async {
    final ocr = _ocr;
    if (ocr == null || ocr.blockRects.isEmpty) return;
    setState(() {
      _translatingAr = true;
      _error = null;
    });
    try {
      final map = <int, String>{};
      for (var i = 0; i < ocr.blockRects.length; i++) {
        final raw = ocr.blockRects[i].text.trim();
        if (raw.isEmpty) continue;
        final res = await widget.onDeviceAi.translate(
          text: raw,
          targetLanguage: _targetLang,
          sourceLanguage: 'Auto',
        );
        map[i] = res.output;
      }
      if (!mounted) return;
      setState(() {
        _translatedBlocks
          ..clear()
          ..addAll(map);
        _translatingAr = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _translatingAr = false;
        });
      }
    }
  }

  String _selectedText() {
    final ocr = _ocr;
    if (ocr == null) return '';
    final sorted = _selectedIndices.toList()..sort();
    return sorted
        .where((i) => i < ocr.blockRects.length)
        .map((i) => _mode == _LensMode.translateAr &&
                _translatedBlocks.containsKey(i)
            ? _translatedBlocks[i]!
            : ocr.blockRects[i].text)
        .join('\n\n');
  }

  void _copySelected() {
    final text = _selectedText().trim();
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            '${_selectedIndices.length} bloc(s) copié(s)',
            'Copied ${_selectedIndices.length} block(s)',
          ),
        ),
        duration: const Duration(milliseconds: 1100),
      ),
    );
  }

  void _openInTranslate() {
    final text = _selectedText().trim();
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
    final ocr = _ocr;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Noklyr Lens'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == _script) return;
                setState(() => _script = value);
                if (_imagePath != null) {
                  setState(() => _processing = true);
                  await _runOcr(_imagePath!);
                }
              },
              itemBuilder: (_) => _scripts
                  .map(
                    (s) => PopupMenuItem<String>(
                      value: s.$1,
                      child: Row(
                        children: [
                          Text(s.$2),
                          if (_script == s.$1) ...[
                            const Spacer(),
                            const Icon(Icons.check, size: 16),
                          ],
                        ],
                      ),
                    ),
                  )
                  .toList(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: cs.outline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _scripts
                          .firstWhere(
                            (s) => s.$1 == _script,
                            orElse: () => _scripts.first,
                          )
                          .$2,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                          .copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.keyboard_arrow_down,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            // Camera / Gallery action row
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _processing ? null : _captureAndScan,
                    icon: const Icon(Icons.camera_alt_outlined, size: 17),
                    label: Text(context.tr('Caméra Lens', 'Lens Camera')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _processing ? null : _pickAndScan,
                    icon: const Icon(Icons.photo_library_outlined, size: 17),
                    label: Text(context.tr('Galerie', 'Gallery')),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Mode switch: Sélection | Traduire AR
            SegmentedButton<_LensMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: _LensMode.select,
                  label: Text(
                    context.tr('Sélection Lens', 'Lens Select'),
                    maxLines: 1,
                  ),
                ),
                ButtonSegment(
                  value: _LensMode.translateAr,
                  label: Text(
                    context.tr('Traduire AR', 'AR Translate'),
                    maxLines: 1,
                  ),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (v) async {
                setState(() => _mode = v.first);
                if (_mode == _LensMode.translateAr &&
                    _ocr != null &&
                    _translatedBlocks.isEmpty) {
                  await _translateAllBlocks();
                }
              },
            ),

            if (_mode == _LensMode.translateAr) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 30,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _targetLangs.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) {
                    final lang = _targetLangs[i];
                    final sel = _targetLang == lang;
                    return InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () async {
                        setState(() {
                          _targetLang = lang;
                          _translatedBlocks.clear();
                        });
                        if (_ocr != null) await _translateAllBlocks();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: sel ? cs.primary : cs.surface,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: sel ? cs.primary : cs.outline,
                          ),
                        ),
                        child: Text(
                          '→ $lang',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                              .copyWith(
                            color: sel ? cs.onPrimary : cs.onSurfaceVariant,
                            fontWeight: sel ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],

            if (_processing || _translatingAr) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _translatingAr
                        ? context.tr(
                            'Traduction locale des blocs…',
                            'Translating blocks on-device...',
                          )
                        : context.tr(
                            'Analyse du texte avec ML Kit…',
                            'Scanning text with ML Kit...',
                          ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 11),
                  ),
                ],
              ),
            ],

            if (_error != null) ...[
              const SizedBox(height: 12),
              NoklyrErrorBanner(
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
            ],

            // Interactive Google Lens AR Canvas
            if (_imagePath != null && ocr != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border.all(color: cs.outline),
                  ),
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: AspectRatio(
                      aspectRatio:
                          (ocr.imageWidth / ocr.imageHeight).clamp(0.4, 2.5),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final w = constraints.maxWidth;
                          final h = constraints.maxHeight;
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.file(
                                File(_imagePath!),
                                fit: BoxFit.fill,
                              ),
                              for (var i = 0; i < ocr.blockRects.length; i++)
                                _buildLensBox(
                                  context,
                                  index: i,
                                  block: ocr.blockRects[i],
                                  canvasW: w,
                                  canvasH: h,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Selection action bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: cs.outline),
                ),
                child: Row(
                  children: [
                    Text(
                      context.tr(
                        '${_selectedIndices.length}/${ocr.blockRects.length} blocs',
                        '${_selectedIndices.length}/${ocr.blockRects.length} blocks',
                      ),
                      style: NoklyrTheme.monoStyle(context, fontSize: 11)
                          .copyWith(color: cs.onSurface),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () {
                        setState(() {
                          if (_selectedIndices.length == ocr.blockRects.length) {
                            _selectedIndices.clear();
                          } else {
                            _selectedIndices.addAll(
                              List.generate(ocr.blockRects.length, (i) => i),
                            );
                          }
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          _selectedIndices.length == ocr.blockRects.length
                              ? context.tr('Aucun', 'None')
                              : context.tr('Tout', 'All'),
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed:
                          _selectedIndices.isEmpty ? null : _copySelected,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                      ),
                      child: Text(context.l10n.actionCopy),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed:
                          _selectedIndices.isEmpty ? null : _openInTranslate,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                      ),
                      child: Text(context.tr('Traduire →', 'Translate →')),
                    ),
                  ],
                ),
              ),
              if (_selectedText().trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outline),
                  ),
                  child: SelectableText(
                    _selectedText(),
                    style: NoklyrTheme.monoStyle(context, fontSize: 11.5)
                        .copyWith(color: cs.onSurface, height: 1.45),
                  ),
                ),
              ],
            ] else if (!_processing) ...[
              const SizedBox(height: 36),
              Text(
                context.tr(
                  'Visez un écran, un menu, un terminal ou un document.\nTouchez les blocs directement sur l’image pour copier, ou passez en Traduire AR pour la traduction superposée.',
                  'Point at any screen, menu, terminal, or document.\nTap blocks directly on the image to copy, or switch to AR Translate for overlaid translation.',
                ),
                textAlign: TextAlign.center,
                style: NoklyrTheme.monoStyle(context, fontSize: 11.5),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLensBox(
    BuildContext context, {
    required int index,
    required OcrBlockRect block,
    required double canvasW,
    required double canvasH,
  }) {
    final left = (block.left * canvasW).clamp(0.0, canvasW - 12);
    final top = (block.top * canvasH).clamp(0.0, canvasH - 12);
    final boxW = ((block.right - block.left) * canvasW).clamp(24.0, canvasW - left);
    final boxH = ((block.bottom - block.top) * canvasH).clamp(16.0, canvasH - top);
    final selected = _selectedIndices.contains(index);
    final translated = _translatedBlocks[index];

    return Positioned(
      left: left,
      top: top,
      width: boxW,
      height: boxH,
      child: GestureDetector(
        onTap: () {
          setState(() {
            if (selected) {
              _selectedIndices.remove(index);
            } else {
              _selectedIndices.add(index);
            }
          });
        },
        child: _mode == _LensMode.translateAr && translated != null
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xEE0B0B0D),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: selected
                        ? const Color(0xFF4ADE80)
                        : const Color(0x88F4F4F6),
                    width: 1,
                  ),
                ),
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    translated,
                    style: const TextStyle(
                      color: Color(0xFFF4F4F6),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              )
            : Container(
                decoration: BoxDecoration(
                  color: selected
                      ? const Color(0xFF4ADE80).withValues(alpha: 0.24)
                      : Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: selected
                        ? const Color(0xFF4ADE80)
                        : Colors.white.withValues(alpha: 0.75),
                    width: selected ? 1.6 : 1.0,
                  ),
                ),
              ),
      ),
    );
  }
}
