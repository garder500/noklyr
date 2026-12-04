import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

enum _TranslateMode { text, voice, photo }

class _LangOption {
  const _LangOption(this.name, this.code);
  final String name;
  final String code;
}

class _TranslationHistoryItem {
  const _TranslationHistoryItem({
    required this.source,
    required this.target,
    required this.input,
    required this.output,
    required this.engine,
    required this.elapsedMs,
  });

  final String source;
  final String target;
  final String input;
  final String output;
  final String engine;
  final int elapsedMs;
}

class _VoiceTurn {
  const _VoiceTurn({
    required this.speakerIsA,
    required this.fromLang,
    required this.toLang,
    required this.original,
    required this.translated,
  });

  final bool speakerIsA;
  final String fromLang;
  final String toLang;
  final String original;
  final String translated;
}

/// Editorial Translate Pro powered by On-Device ML Kit, Android Native STT/TTS, & OCR:
/// - `Texte`: Live debounced translation, quick target pills, paste/copy, session history
/// - `Vocal`: Conversational 2-way voice mode (STT + ML Kit + Auto-TTS + 180° Face-to-Face)
/// - `Photo`: Camera or screenshot -> ML Kit OCR -> instant translation
class TranslateView extends StatefulWidget {
  const TranslateView({
    super.key,
    required this.onDeviceAi,
    this.mlKit,
    this.initialText,
  });

  final OnDeviceAiService onDeviceAi;
  final MlKitToolsService? mlKit;
  final String? initialText;

  @override
  State<TranslateView> createState() => _TranslateViewState();
}

class _TranslateViewState extends State<TranslateView> {
  static const _languages = <_LangOption>[
    _LangOption('English', 'EN'),
    _LangOption('French', 'FR'),
    _LangOption('Spanish', 'ES'),
    _LangOption('German', 'DE'),
    _LangOption('Japanese', 'JA'),
    _LangOption('Chinese', 'ZH'),
    _LangOption('Italian', 'IT'),
    _LangOption('Portuguese', 'PT'),
    _LangOption('Dutch', 'NL'),
    _LangOption('Korean', 'KO'),
    _LangOption('Arabic', 'AR'),
    _LangOption('Russian', 'RU'),
    _LangOption('Polish', 'PL'),
    _LangOption('Turkish', 'TR'),
  ];

  static const _quickTargets = <_LangOption>[
    _LangOption('English', 'EN'),
    _LangOption('French', 'FR'),
    _LangOption('Spanish', 'ES'),
    _LangOption('German', 'DE'),
    _LangOption('Japanese', 'JA'),
    _LangOption('Chinese', 'ZH'),
  ];

  late final MlKitToolsService _mlKit;
  final _inputCtrl = TextEditingController();
  final List<_TranslationHistoryItem> _history = [];
  final List<_VoiceTurn> _voiceTurns = [];

  _TranslateMode _mode = _TranslateMode.text;
  Timer? _debounce;
  String _sourceLang = 'Auto';
  String _targetLang = 'English';
  String _voiceLangA = 'French';
  String _voiceLangB = 'English';

  String? _result;
  String? _engineUsed;
  int? _elapsedMs;
  String? _error;
  bool _translating = false;
  bool _liveMode = true;
  bool _autoSpeak = true;
  bool _faceToFace = false;
  bool _autoConversation = false;
  String? _listeningFor; // 'A', 'B', or 'AUTO'
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    _mlKit = widget.mlKit ?? MlKitToolsService();
    if (widget.initialText != null && widget.initialText!.trim().isNotEmpty) {
      _inputCtrl.text = widget.initialText!.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _translate(recordHistory: true);
      });
    }
  }

  @override
  void dispose() {
    _autoConversation = false;
    _debounce?.cancel();
    _mlKit.stopListening();
    _mlKit.stopSpeaking();
    _inputCtrl.dispose();
    super.dispose();
  }

  void _onInputChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    if (!_liveMode) return;
    if (value.trim().isEmpty) {
      setState(() {
        _result = null;
        _engineUsed = null;
        _elapsedMs = null;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _translate(recordHistory: false);
    });
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _inputCtrl.text = text;
    _inputCtrl.selection = TextSelection.collapsed(offset: text.length);
    setState(() {});
    await _translate(recordHistory: true);
  }

  void _clearInput() {
    _debounce?.cancel();
    _inputCtrl.clear();
    setState(() {
      _result = null;
      _engineUsed = null;
      _elapsedMs = null;
      _error = null;
    });
  }

  void _swapLanguages() {
    if (_sourceLang == 'Auto') {
      setState(() {
        _targetLang = _targetLang == 'English' ? 'French' : 'English';
      });
    } else {
      setState(() {
        final tmp = _sourceLang;
        _sourceLang = _targetLang;
        _targetLang = tmp;
      });
    }
    if (_result != null && _result!.isNotEmpty) {
      _inputCtrl.text = _result!;
      _inputCtrl.selection = TextSelection.collapsed(offset: _result!.length);
    }
    if (_inputCtrl.text.trim().isNotEmpty) {
      _translate(recordHistory: false);
    }
  }

  Future<void> _pickLanguage({
    required String title,
    required String current,
    required bool allowAuto,
    required ValueChanged<String> onSelected,
  }) async {
    final options = allowAuto
        ? [const _LangOption('Auto', 'AUTO'), ..._languages]
        : _languages;
    String query = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = query.isEmpty
              ? options
              : options
                  .where(
                    (o) =>
                        o.name.toLowerCase().contains(query.toLowerCase()) ||
                        o.code.toLowerCase().contains(query.toLowerCase()),
                  )
                  .toList();

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: SizedBox(
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(ctx)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (v) => setModalState(() => query = v),
                      decoration: const InputDecoration(
                        hintText: 'Search language...',
                        prefixIcon: Icon(Icons.search, size: 18),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (ctx, i) {
                          final opt = filtered[i];
                          final selected = opt.name == current;
                          return ListTile(
                            dense: true,
                            selected: selected,
                            leading: SizedBox(
                              width: 40,
                              child: Text(
                                opt.code,
                                style: NoklyrTheme.monoStyle(ctx, fontSize: 11)
                                    .copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            title: Text(opt.name),
                            trailing: selected
                                ? const Icon(Icons.check, size: 18)
                                : null,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onSelected(opt.name);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _translate({bool recordHistory = true}) async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    final seq = ++_requestSeq;
    final sw = Stopwatch()..start();

    setState(() {
      _translating = true;
      _error = null;
    });

    try {
      final res = await widget.onDeviceAi.translate(
        text: text,
        sourceLanguage: _sourceLang,
        targetLanguage: _targetLang,
      );
      sw.stop();
      if (!mounted || seq != _requestSeq) return;

      setState(() {
        _result = res.output;
        _engineUsed = res.engine;
        _elapsedMs = sw.elapsedMilliseconds;
        if (recordHistory) {
          _history.removeWhere(
            (h) => h.input == text && h.target == _targetLang,
          );
          _history.insert(
            0,
            _TranslationHistoryItem(
              source: _sourceLang,
              target: _targetLang,
              input: text,
              output: res.output,
              engine: res.engine,
              elapsedMs: sw.elapsedMilliseconds,
            ),
          );
          if (_history.length > 10) _history.removeLast();
        }
      });
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted && seq == _requestSeq) {
        setState(() => _translating = false);
      }
    }
  }

  // ── Conversational Voice Mode ──────────────────────────────────────────────

  Future<void> _toggleAutoConversation() async {
    if (_autoConversation) {
      setState(() {
        _autoConversation = false;
        _listeningFor = null;
      });
      await _mlKit.stopListening();
      await _mlKit.stopSpeaking();
      return;
    }

    setState(() {
      _autoConversation = true;
      _error = null;
    });

    while (mounted && _autoConversation) {
      final localeA = MlKitToolsService.localeForLanguage(_voiceLangA);
      final localeB = MlKitToolsService.localeForLanguage(_voiceLangB);
      final codeA = _codeFor(_voiceLangA).toLowerCase();
      final codeB = _codeFor(_voiceLangB).toLowerCase();

      setState(() => _listeningFor = 'AUTO');
      try {
        final spoken = await _mlKit.listenOnce(
          locale: localeA,
          allowedLocales: [localeA, localeB],
        );
        if (!mounted || !_autoConversation) break;
        if (spoken.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          continue;
        }

        setState(() {
          _listeningFor = null;
          _translating = true;
        });

        final detected = await _mlKit.identifyLanguage(spoken);
        final speakerIsA = detected == codeB
            ? false
            : (detected == codeA ? true : !spoken.runes.any((r) => r > 0x2E80));
        final fromLang = speakerIsA ? _voiceLangA : _voiceLangB;
        final toLang = speakerIsA ? _voiceLangB : _voiceLangA;

        final res = await widget.onDeviceAi.translate(
          text: spoken,
          sourceLanguage: fromLang,
          targetLanguage: toLang,
        );
        if (!mounted || !_autoConversation) break;

        setState(() {
          _voiceTurns.insert(
            0,
            _VoiceTurn(
              speakerIsA: speakerIsA,
              fromLang: fromLang,
              toLang: toLang,
              original: spoken,
              translated: res.output,
            ),
          );
          _translating = false;
        });

        if (_autoSpeak) {
          await _mlKit.speak(
            res.output,
            locale: MlKitToolsService.localeForLanguage(toLang),
            waitForCompletion: true,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      } catch (e) {
        if (!mounted) break;
        setState(() {
          _autoConversation = false;
          _listeningFor = null;
          _translating = false;
          _error = e.toString();
        });
        break;
      }
    }

    if (mounted) {
      setState(() {
        _listeningFor = null;
        _translating = false;
      });
    }
  }

  Future<void> _listenAndTranslate({required bool speakerIsA}) async {
    if (_autoConversation) {
      await _toggleAutoConversation();
    }
    if (_listeningFor != null) {
      await _mlKit.stopListening();
      setState(() => _listeningFor = null);
      return;
    }

    final fromLang = speakerIsA ? _voiceLangA : _voiceLangB;
    final toLang = speakerIsA ? _voiceLangB : _voiceLangA;

    setState(() {
      _listeningFor = speakerIsA ? 'A' : 'B';
      _error = null;
    });

    try {
      final spoken = await _mlKit.listenOnce(
        locale: MlKitToolsService.localeForLanguage(fromLang),
      );
      if (!mounted) return;
      setState(() => _listeningFor = null);
      if (spoken.isEmpty) return;

      setState(() => _translating = true);
      final res = await widget.onDeviceAi.translate(
        text: spoken,
        sourceLanguage: fromLang,
        targetLanguage: toLang,
      );
      if (!mounted) return;

      final turn = _VoiceTurn(
        speakerIsA: speakerIsA,
        fromLang: fromLang,
        toLang: toLang,
        original: spoken,
        translated: res.output,
      );
      setState(() {
        _voiceTurns.insert(0, turn);
        _translating = false;
      });

      if (_autoSpeak) {
        await _mlKit.speak(
          res.output,
          locale: MlKitToolsService.localeForLanguage(toLang),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _listeningFor = null;
          _translating = false;
          _error = e.toString();
        });
      }
    }
  }

  // ── Photo OCR Translate Mode ───────────────────────────────────────────────

  Future<void> _scanPhotoAndTranslate({required bool fromCamera}) async {
    setState(() {
      _translating = true;
      _error = null;
    });
    try {
      String? path;
      if (fromCamera) {
        path = await _mlKit.capturePhoto();
      } else {
        final picked = await FilePicker.pickFiles(type: FileType.image);
        path = picked.isNotEmpty ? picked.first.path : null;
      }
      if (path == null) {
        if (mounted) setState(() => _translating = false);
        return;
      }
      final ocr = await _mlKit.ocrFromFile(path);
      if (!mounted) return;
      if (ocr.text.trim().isEmpty) {
        setState(() {
          _translating = false;
          _error = 'No text detected in image.';
        });
        return;
      }
      _inputCtrl.text = ocr.text.trim();
      await _translate(recordHistory: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _translating = false;
          _error = e.toString();
        });
      }
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied translation'),
        duration: Duration(milliseconds: 1100),
      ),
    );
  }

  String _codeFor(String name) {
    if (name == 'Auto') return 'AUTO';
    return _languages
            .where((l) => l.name == name)
            .map((l) => l.code)
            .firstOrNull ??
        name.substring(0, 2).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Translate Pro'),
        actions: [
          if (_mode == _TranslateMode.text)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _liveMode = !_liveMode),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: _liveMode
                        ? cs.surfaceContainerHighest
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _liveMode
                              ? const Color(0xFF4ADE80)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Live',
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(
                          color:
                              _liveMode ? cs.onSurface : cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (_mode == _TranslateMode.voice) ...[
            IconButton(
              tooltip: _autoSpeak ? 'Auto-speak ON' : 'Auto-speak OFF',
              icon: Icon(
                _autoSpeak ? Icons.volume_up_outlined : Icons.volume_off_outlined,
                size: 20,
                color: _autoSpeak ? const Color(0xFF4ADE80) : cs.onSurfaceVariant,
              ),
              onPressed: () => setState(() => _autoSpeak = !_autoSpeak),
            ),
            IconButton(
              tooltip: 'Face-to-Face split mode',
              icon: Icon(
                Icons.screen_rotation_alt,
                size: 20,
                color: _faceToFace ? const Color(0xFF4ADE80) : cs.onSurfaceVariant,
              ),
              onPressed: () => setState(() => _faceToFace = !_faceToFace),
            ),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // Mode Switcher: Texte | Vocal | Photo
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<_TranslateMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: _TranslateMode.text,
                      label: Text('Texte', maxLines: 1),
                    ),
                    ButtonSegment(
                      value: _TranslateMode.voice,
                      label: Text('Vocal', maxLines: 1),
                    ),
                    ButtonSegment(
                      value: _TranslateMode.photo,
                      label: Text('Photo OCR', maxLines: 1),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (v) => setState(() {
                    _mode = v.first;
                    _error = null;
                  }),
                ),
              ),
            ),

            Expanded(
              child: switch (_mode) {
                _TranslateMode.text => _buildTextMode(context),
                _TranslateMode.voice => _buildVoiceMode(context),
                _TranslateMode.photo => _buildPhotoMode(context),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextMode(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final charCount = _inputCtrl.text.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
      children: [
        // Language Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.outline),
          ),
          child: Row(
            children: [
              Expanded(
                child: _LangPillButton(
                  code: _codeFor(_sourceLang),
                  label: _sourceLang,
                  onTap: () => _pickLanguage(
                    title: 'Source Language',
                    current: _sourceLang,
                    allowAuto: true,
                    onSelected: (v) {
                      setState(() => _sourceLang = v);
                      if (_inputCtrl.text.trim().isNotEmpty) {
                        _translate(recordHistory: false);
                      }
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: _swapLanguages,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Icon(Icons.swap_horiz, size: 18, color: cs.onSurface),
                  ),
                ),
              ),
              Expanded(
                child: _LangPillButton(
                  code: _codeFor(_targetLang),
                  label: _targetLang,
                  onTap: () => _pickLanguage(
                    title: 'Target Language',
                    current: _targetLang,
                    allowAuto: false,
                    onSelected: (v) {
                      setState(() => _targetLang = v);
                      if (_inputCtrl.text.trim().isNotEmpty) {
                        _translate(recordHistory: false);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Quick target pills
        SizedBox(
          height: 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _quickTargets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final opt = _quickTargets[index];
              final selected = _targetLang == opt.name;
              return InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () {
                  setState(() => _targetLang = opt.name);
                  if (_inputCtrl.text.trim().isNotEmpty) {
                    _translate(recordHistory: false);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: selected ? cs.primary : cs.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: selected ? cs.primary : cs.outline),
                  ),
                  child: Center(
                    child: Text(
                      '${opt.code} · ${opt.name}',
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
                        color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Source Card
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
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: cs.outline)),
                ),
                child: Row(
                  children: [
                    Text(
                      'SOURCE',
                      style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                        letterSpacing: 0.9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$charCount chars',
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: _pasteFromClipboard,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.content_paste_outlined,
                              size: 13,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Paste',
                              style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                                  .copyWith(color: cs.onSurface),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_inputCtrl.text.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: _clearInput,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            size: 15,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              TextField(
                controller: _inputCtrl,
                minLines: 4,
                maxLines: 8,
                onChanged: _onInputChanged,
                style: TextStyle(fontSize: 15, height: 1.5, color: cs.onSurface),
                decoration: InputDecoration(
                  hintText: 'Type or paste text to translate...',
                  hintStyle: TextStyle(fontSize: 14.5, color: cs.onSurfaceVariant),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.all(14),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _translating || _inputCtrl.text.trim().isEmpty
                ? null
                : () => _translate(recordHistory: true),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_translating) ...[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  const Text('Translating on-device...'),
                ] else ...[
                  const Icon(Icons.translate, size: 16),
                  const SizedBox(width: 8),
                  Text('Translate to $_targetLang'),
                ],
              ],
            ),
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 12),
          NoklyrErrorBanner(
            message: _error!,
            onDismiss: () => setState(() => _error = null),
          ),
        ],

        if (_result != null) ...[
          const SizedBox(height: 14),
          _buildOutputCard(context),
        ],

        if (_history.isNotEmpty) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                'RECENT',
                style: NoklyrTheme.monoStyle(context, fontSize: 10)
                    .copyWith(letterSpacing: 0.9),
              ),
              const Spacer(),
              InkWell(
                onTap: () => setState(() => _history.clear()),
                child: Text(
                  'Clear',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in _history)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.outline),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  _inputCtrl.text = item.input;
                  setState(() {
                    _sourceLang = item.source;
                    _targetLang = item.target;
                    _result = item.output;
                    _engineUsed = item.engine;
                    _elapsedMs = item.elapsedMs;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '${_codeFor(item.source)} → ${_codeFor(item.target)}',
                            style: NoklyrTheme.monoStyle(context, fontSize: 10)
                                .copyWith(fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () => _copy(item.output),
                            child: Icon(
                              Icons.copy_outlined,
                              size: 14,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.input,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.output,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: cs.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildVoiceMode(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final latest = _voiceTurns.firstOrNull;

    return Column(
      children: [
        // Language A <-> B selector
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outline),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _LangPillButton(
                    code: _codeFor(_voiceLangA),
                    label: _voiceLangA,
                    onTap: () => _pickLanguage(
                      title: 'Speaker A Language',
                      current: _voiceLangA,
                      allowAuto: false,
                      onSelected: (v) => setState(() => _voiceLangA = v),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.sync_alt, size: 18, color: cs.onSurfaceVariant),
                ),
                Expanded(
                  child: _LangPillButton(
                    code: _codeFor(_voiceLangB),
                    label: _voiceLangB,
                    onTap: () => _pickLanguage(
                      title: 'Speaker B Language',
                      current: _voiceLangB,
                      allowAuto: false,
                      onSelected: (v) => setState(() => _voiceLangB = v),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: NoklyrErrorBanner(
              message: _error!,
              onDismiss: () => setState(() => _error = null),
            ),
          ),

        // Face-to-face split OR conversational timeline
        if (_faceToFace)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  Expanded(
                    child: Transform.rotate(
                      angle: math.pi,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: cs.outline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _voiceLangB.toUpperCase(),
                              style: NoklyrTheme.monoStyle(context, fontSize: 10),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              latest == null
                                  ? 'Tap a microphone below to start...'
                                  : (latest.speakerIsA
                                      ? latest.translated
                                      : latest.original),
                              style: TextStyle(
                                fontSize: 20,
                                height: 1.4,
                                color: cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: cs.outline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _voiceLangA.toUpperCase(),
                            style: NoklyrTheme.monoStyle(context, fontSize: 10),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            latest == null
                                ? 'Appuie sur un micro ci-dessous pour parler...'
                                : (latest.speakerIsA
                                    ? latest.original
                                    : latest.translated),
                            style: TextStyle(
                              fontSize: 20,
                              height: 1.4,
                              color: cs.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: _voiceTurns.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Conversational Mode\nTap $_voiceLangA or $_voiceLangB below to speak.\nTranslates locally via ML Kit + speaks aloud.',
                        textAlign: TextAlign.center,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11.5),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                    itemCount: _voiceTurns.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final t = _voiceTurns[i];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.speakerIsA
                              ? cs.surface
                              : cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: cs.outline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '${_codeFor(t.fromLang)} → ${_codeFor(t.toLang)}',
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 10,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                                const Spacer(),
                                InkWell(
                                  onTap: () => _mlKit.speak(
                                    t.translated,
                                    locale: MlKitToolsService.localeForLanguage(
                                      t.toLang,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.volume_up_outlined,
                                    size: 16,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                InkWell(
                                  onTap: () => _copy(t.translated),
                                  child: Icon(
                                    Icons.copy_outlined,
                                    size: 15,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              t.original,
                              style: TextStyle(
                                fontSize: 13,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              t.translated,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                height: 1.4,
                                color: cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

        // Triple Microphone Dock: [Lang A] [Auto] [Lang B]
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _translating
                      ? null
                      : () => _listenAndTranslate(speakerIsA: true),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: _listeningFor == 'A'
                          ? const Color(0xFFF87171)
                          : cs.outline,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 14,
                    ),
                  ),
                  icon: Icon(
                    _listeningFor == 'A' ? Icons.stop : Icons.mic_none,
                    size: 17,
                    color: _listeningFor == 'A'
                        ? const Color(0xFFF87171)
                        : cs.onSurface,
                  ),
                  label: Text(
                    _listeningFor == 'A' ? 'Stop' : _codeFor(_voiceLangA),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _toggleAutoConversation,
                  style: FilledButton.styleFrom(
                    backgroundColor: _autoConversation
                        ? const Color(0xFF4ADE80)
                        : cs.primary,
                    foregroundColor: const Color(0xFF0B0B0D),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 14,
                    ),
                  ),
                  icon: Icon(
                    _autoConversation
                        ? Icons.stop_circle_outlined
                        : Icons.auto_awesome,
                    size: 17,
                  ),
                  label: Text(
                    _autoConversation
                        ? (_listeningFor == 'AUTO'
                            ? 'Listening...'
                            : 'Translating...')
                        : 'Auto',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _translating
                      ? null
                      : () => _listenAndTranslate(speakerIsA: false),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: _listeningFor == 'B'
                          ? const Color(0xFFF87171)
                          : cs.outline,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 14,
                    ),
                  ),
                  icon: Icon(
                    _listeningFor == 'B' ? Icons.stop : Icons.mic_none,
                    size: 17,
                    color: _listeningFor == 'B'
                        ? const Color(0xFFF87171)
                        : cs.onSurface,
                  ),
                  label: Text(
                    _listeningFor == 'B' ? 'Stop' : _codeFor(_voiceLangB),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoMode(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.outline),
          ),
          child: Row(
            children: [
              Text(
                'TRANSLATE PHOTO TO',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const Spacer(),
              SizedBox(
                width: 165,
                child: _LangPillButton(
                  code: _codeFor(_targetLang),
                  label: _targetLang,
                  onTap: () => _pickLanguage(
                    title: 'Target Language',
                    current: _targetLang,
                    allowAuto: false,
                    onSelected: (v) {
                      setState(() => _targetLang = v);
                      if (_inputCtrl.text.trim().isNotEmpty) {
                        _translate(recordHistory: false);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _translating
                    ? null
                    : () => _scanPhotoAndTranslate(fromCamera: true),
                icon: const Icon(Icons.camera_alt_outlined, size: 17),
                label: const Text('Camera OCR'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _translating
                    ? null
                    : () => _scanPhotoAndTranslate(fromCamera: false),
                icon: const Icon(Icons.photo_library_outlined, size: 17),
                label: const Text('From Image'),
              ),
            ),
          ],
        ),
        if (_translating) ...[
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
        if (_inputCtrl.text.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DETECTED OCR TEXT',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  _inputCtrl.text,
                  style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
        if (_result != null) ...[
          const SizedBox(height: 12),
          _buildOutputCard(context),
        ],
      ],
    );
  }

  Widget _buildOutputCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: cs.outline)),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF4ADE80),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${_engineUsed ?? 'On-Device'}${_elapsedMs != null ? ' · ${_elapsedMs}ms' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                        .copyWith(color: cs.onSurface, fontWeight: FontWeight.w500),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => _mlKit.speak(
                    _result!,
                    locale: MlKitToolsService.localeForLanguage(_targetLang),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.volume_up_outlined,
                      size: 15,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => _copy(_result!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          Icons.copy_outlined,
                          size: 14,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Copy',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                              .copyWith(color: cs.onSurface),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              _result!,
              style: TextStyle(fontSize: 16, height: 1.55, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _LangPillButton extends StatelessWidget {
  const _LangPillButton({
    required this.code,
    required this.label,
    required this.onTap,
  });

  final String code;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: cs.outline),
              ),
              child: Text(
                code,
                style: NoklyrTheme.monoStyle(context, fontSize: 10)
                    .copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurface,
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
