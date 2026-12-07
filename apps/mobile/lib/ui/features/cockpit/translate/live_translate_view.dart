import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/cockpit/translate/ocr_script.dart';

/// Live camera translation (Google-Lens style): CameraX preview with the
/// translation painted over each detected text block.
class LiveTranslateView extends StatefulWidget {
  const LiveTranslateView({
    super.key,
    required this.onDeviceAi,
    required this.sourceLanguage,
    required this.targetLanguage,
    this.refineEngine = TranslateEngine.auto,
    this.refineEndpointId,
  });

  final OnDeviceAiService onDeviceAi;
  final String sourceLanguage;
  final String targetLanguage;

  /// Engine used by "Refine" on the paused full text.
  final TranslateEngine refineEngine;
  final String? refineEndpointId;

  @override
  State<LiveTranslateView> createState() => _LiveTranslateViewState();
}

class LiveBlock {
  const LiveBlock(this.text, this.rect, this.lines);

  final String text;

  /// Normalized (0..1) to the preview size.
  final Rect rect;
  final int lines;
}

class _LiveTranslateViewState extends State<LiveTranslateView> {
  static const _events = EventChannel('com.noklyr.app/live_ocr');
  static const _ctl = MethodChannel('com.noklyr.app/live_ocr_ctl');

  static const _targets = [
    'English',
    'French',
    'Spanish',
    'German',
    'Italian',
    'Portuguese',
    'Japanese',
    'Chinese',
    'Korean',
    'Arabic',
    'Russian',
    'Vietnamese',
  ];

  StreamSubscription<dynamic>? _sub;
  bool? _permission;
  bool _paused = false;
  bool _torch = false;
  late String _target = widget.targetLanguage;
  List<LiveBlock> _blocks = const [];

  // Stabilisation + translation cache (key: normalized block text).
  final Map<String, int> _seen = {};
  final Map<String, String> _translations = {};
  final Set<String> _inFlight = {};

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final ok = await _ctl.invokeMethod<bool>('ensureCameraPermission') ?? false;
    if (!mounted) return;
    setState(() => _permission = ok);
    if (!ok) return;
    _sub = _events.receiveBroadcastStream().listen(_onBlocks);
  }

  @override
  void dispose() {
    _sub?.cancel();
    if (_torch) _ctl.invokeMethod('setTorch', {'on': false});
    _ctl.invokeMethod('setPaused', {'paused': false});
    super.dispose();
  }

  static String _key(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  void _onBlocks(dynamic data) {
    if (_paused || data is! List) return;
    final blocks = <LiveBlock>[
      for (final m in data.whereType<Map>())
        LiveBlock(
          _key(m['text'] as String? ?? ''),
          Rect.fromLTRB(
            (m['l'] as num).toDouble(),
            (m['t'] as num).toDouble(),
            (m['r'] as num).toDouble(),
            (m['b'] as num).toDouble(),
          ),
          (m['lines'] as num?)?.toInt() ?? 1,
        ),
    ].where((b) => b.text.isNotEmpty).toList();

    for (final b in blocks) {
      final n = (_seen[b.text] ?? 0) + 1;
      _seen[b.text] = n;
      // Seen twice = stable text (not a half-focused frame): translate it.
      if (n >= 2 && !_translations.containsKey(b.text)) _translate(b.text);
    }
    if (_seen.length > 400) _seen.clear();
    setState(() => _blocks = blocks);
  }

  Future<void> _translate(String text) async {
    if (_inFlight.contains(text) || _inFlight.length >= 3) return;
    _inFlight.add(text);
    try {
      final res = await widget.onDeviceAi.translate(
        text: text,
        sourceLanguage: widget.sourceLanguage,
        targetLanguage: _target,
        engine: TranslateEngine.mlKit, // fast + offline for live frames
      );
      if (!mounted) return;
      setState(() => _translations[text] = res.output);
    } catch (e) {
      debugPrint('NoklyrLiveOcr translate failed: $e');
    } finally {
      _inFlight.remove(text);
    }
  }

  void _setTarget(String t) {
    setState(() {
      _target = t;
      _translations.clear();
    });
  }

  Future<void> _togglePause() async {
    setState(() => _paused = !_paused);
    await _ctl.invokeMethod('setPaused', {'paused': _paused});
    if (_paused && _blocks.isNotEmpty) _showFullText();
  }

  Future<void> _toggleTorch() async {
    setState(() => _torch = !_torch);
    await _ctl.invokeMethod('setTorch', {'on': _torch});
  }

  void _showFullText() {
    final original = _blocks.map((b) => b.text).join('\n');
    final translated = _blocks
        .map((b) => _translations[b.text] ?? b.text)
        .join('\n');
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FullTextSheet(
        original: original,
        translated: translated,
        onRefine: () async {
          final res = await widget.onDeviceAi.translate(
            text: original,
            sourceLanguage: widget.sourceLanguage,
            targetLanguage: _target,
            engine: widget.refineEngine,
            assistantEndpointId: widget.refineEndpointId,
          );
          return '${res.output}\n\n— ${res.engine}';
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final script = ocrScriptsFor(widget.sourceLanguage).first;

    // SafeArea-exempt: apercu camera plein ecran volontaire
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          context.tr('Traduction en direct', 'Live translate'),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: context.tr('Traduire vers', 'Translate to'),
            onSelected: _setTarget,
            itemBuilder: (_) => [
              for (final t in _targets)
                CheckedPopupMenuItem(
                  value: t,
                  checked: t == _target,
                  child: Text(t),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  const Icon(Icons.translate, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    _target,
                    style: NoklyrTheme.monoStyle(context, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: context.tr('Torche', 'Torch'),
            onPressed: _permission == true ? _toggleTorch : null,
            icon: Icon(
              _torch ? Icons.flashlight_on : Icons.flashlight_off,
              size: 20,
            ),
          ),
        ],
      ),
      body: switch (_permission) {
        null => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        false => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              context.tr(
                'La permission caméra est requise pour la traduction en direct.',
                'Camera permission is needed for live translation.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurface),
            ),
          ),
        ),
        true => Stack(
          fit: StackFit.expand,
          children: [
            AndroidView(
              viewType: 'noklyr/live_ocr_view',
              creationParams: {'script': script},
              creationParamsCodec: const StandardMessageCodec(),
              gestureRecognizers:
                  const <Factory<OneSequenceGestureRecognizer>>{},
            ),
            IgnorePointer(
              child: CustomPaint(
                painter: _OverlayPainter(_blocks, _translations),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _togglePause,
                      icon: Icon(
                        _paused ? Icons.play_arrow : Icons.pause,
                        size: 18,
                      ),
                      label: Text(
                        _paused
                            ? context.tr('Reprendre', 'Resume')
                            : context.tr('Pause', 'Pause'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _blocks.isEmpty ? null : _showFullText,
                      icon: const Icon(Icons.notes, size: 18),
                      label: Text(context.tr('Texte complet', 'Full text')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      },
    );
  }
}

/// Paints each translated block over its source text, shrinking the font
/// until it fits the block (the box may grow a little downward).
class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.blocks, this.translations);

  final List<LiveBlock> blocks;
  final Map<String, String> translations;

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xE6101014);
    for (final b in blocks) {
      final t = translations[b.text];
      if (t == null) continue;
      final r = Rect.fromLTRB(
        b.rect.left * size.width,
        b.rect.top * size.height,
        b.rect.right * size.width,
        b.rect.bottom * size.height,
      ).inflate(3);
      if (r.width < 12 || r.height < 8) continue;

      var fs = math.max(9.0, r.height / math.max(1, b.lines) * 0.78);
      late TextPainter tp;
      for (var i = 0; i < 12; i++) {
        tp = TextPainter(
          text: TextSpan(
            text: t,
            style: TextStyle(fontSize: fs, color: Colors.white, height: 1.15),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: r.width - 6);
        if (tp.height <= r.height * 1.25 || fs <= 9) break;
        fs *= 0.88;
      }
      final box = Rect.fromLTWH(
        r.left,
        r.top,
        r.width,
        math.max(r.height, tp.height + 4),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(4)),
        bg,
      );
      tp.paint(canvas, Offset(box.left + 3, box.top + 2));
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.blocks != blocks || old.translations.length != translations.length;
}

class _FullTextSheet extends StatefulWidget {
  const _FullTextSheet({
    required this.original,
    required this.translated,
    required this.onRefine,
  });

  final String original;
  final String translated;
  final Future<String> Function() onRefine;

  @override
  State<_FullTextSheet> createState() => _FullTextSheetState();
}

class _FullTextSheetState extends State<_FullTextSheet> {
  late String _translated = widget.translated;
  bool _refining = false;

  Future<void> _refine() async {
    setState(() => _refining = true);
    try {
      final out = await widget.onRefine();
      if (mounted) setState(() => _translated = out);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _refining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.75,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      context.tr('TRADUCTION', 'TRANSLATION'),
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: context.l10n.actionCopy,
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: _translated)),
                    ),
                    TextButton.icon(
                      onPressed: _refining ? null : _refine,
                      icon: _refining
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome, size: 16),
                      label: Text(context.tr('Affiner', 'Refine')),
                    ),
                  ],
                ),
                SelectableText(
                  _translated,
                  style: const TextStyle(fontSize: 15, height: 1.4),
                ),
                const Divider(height: 24),
                Text(
                  context.tr('ORIGINAL', 'ORIGINAL'),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  widget.original,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
