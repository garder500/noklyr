import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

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

/// Editorial On-Device Quick Translate utility powered by:
/// 1. Android AICore (Gemini Nano) when provisioned
/// 2. ML Kit On-Device Neural Translation (offline, zero-latency local)
/// 3. User's configured AI Assistant LLM as fallback
class TranslateView extends StatefulWidget {
  const TranslateView({
    super.key,
    required this.onDeviceAi,
  });

  final OnDeviceAiService onDeviceAi;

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

  final _inputCtrl = TextEditingController();
  final List<_TranslationHistoryItem> _history = [];

  Timer? _debounce;
  String _sourceLang = 'Auto';
  String _targetLang = 'English';
  String? _result;
  String? _engineUsed;
  int? _elapsedMs;
  String? _error;
  bool _translating = false;
  bool _liveMode = true;
  int _requestSeq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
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
      // Smart swap: if target is English, switch to French; otherwise switch to English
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

  Future<void> _pickLanguage({required bool isSource}) async {
    final current = isSource ? _sourceLang : _targetLang;
    final options = isSource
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
                      isSource ? 'Source Language' : 'Target Language',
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
                              setState(() {
                                if (isSource) {
                                  _sourceLang = opt.name;
                                } else {
                                  _targetLang = opt.name;
                                }
                              });
                              if (_inputCtrl.text.trim().isNotEmpty) {
                                _translate(recordHistory: false);
                              }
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
    final charCount = _inputCtrl.text.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick Translate'),
        actions: [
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
                        color: _liveMode ? cs.onSurface : cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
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
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
          children: [
            // 1. Sleek Obsidian Language Bar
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
                      onTap: () => _pickLanguage(isSource: true),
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
                        child: Icon(
                          Icons.swap_horiz,
                          size: 18,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _LangPillButton(
                      code: _codeFor(_targetLang),
                      label: _targetLang,
                      onTap: () => _pickLanguage(isSource: false),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // 2. Quick 1-Tap Target Language Pills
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? cs.primary
                            : cs.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: selected ? cs.primary : cs.outline,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          '${opt.code} · ${opt.name}',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                              .copyWith(
                            color: selected
                                ? cs.onPrimary
                                : cs.onSurfaceVariant,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 12),

            // 3. Editorial Source Card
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
                          style: NoklyrTheme.monoStyle(context, fontSize: 10)
                              .copyWith(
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
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 10.5,
                                  ).copyWith(color: cs.onSurface),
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
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: cs.onSurface,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Type or paste text to translate...',
                      hintStyle: TextStyle(
                        fontSize: 14.5,
                        color: cs.onSurfaceVariant,
                      ),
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

            // 4. Primary Action Row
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

            // 5. Editorial Translation Output Card
            if (_result != null) ...[
              const SizedBox(height: 14),
              Container(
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
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 10.5)
                                      .copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => _copy(_result!),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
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
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10.5,
                                    ).copyWith(color: cs.onSurface),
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
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.55,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // 6. Session History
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
              for (final item in _history) ...[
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
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 10,
                                ).copyWith(fontWeight: FontWeight.w600),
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
                            style: TextStyle(
                              fontSize: 12.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.output,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: cs.onSurface,
                            ),
                          ),
                        ],
                      ),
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
