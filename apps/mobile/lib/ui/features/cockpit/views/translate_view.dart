import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

/// Built-in Quick Translate utility powered by Android AICore (Gemini Nano on S24)
/// with transparent fallback to the active Anthropic/OpenAI assistant.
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
  static const _languages = [
    'French',
    'English',
    'Spanish',
    'German',
    'Japanese',
    'Chinese',
    'Italian',
    'Portuguese',
  ];

  final _inputCtrl = TextEditingController();
  String _sourceLang = 'Auto';
  String _targetLang = 'English';
  String? _result;
  String? _engineUsed;
  String? _error;
  bool _translating = false;

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _translate() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _translating) return;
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
      if (mounted) {
        setState(() {
          _result = res.output;
          _engineUsed = res.engine;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick Translate'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _sourceLang,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'From',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  items: ['Auto', ..._languages]
                      .map(
                        (l) => DropdownMenuItem(
                          value: l,
                          child: Text(l, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _sourceLang = v);
                  },
                ),
              ),
              IconButton(
                tooltip: 'Swap languages',
                visualDensity: VisualDensity.compact,
                onPressed: _sourceLang == 'Auto'
                    ? null
                    : () {
                        setState(() {
                          final tmp = _sourceLang;
                          _sourceLang = _targetLang;
                          _targetLang = tmp;
                        });
                      },
                icon: const Icon(Icons.swap_horiz, size: 20),
              ),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _targetLang,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'To',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  items: _languages
                      .map(
                        (l) => DropdownMenuItem(
                          value: l,
                          child: Text(l, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _targetLang = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _inputCtrl,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: 'Paste or type text to translate...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _translating ? null : _translate,
              child: Text(_translating ? 'Translating...' : 'Translate'),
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
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          _engineUsed ?? 'Translated',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copy translation',
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _result!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Copied')),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      _result!,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
        ),
      ),
    );
  }
}
