import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/local_model_download_manager.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_fields.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One downloadable on-device model: name, file name, size hint, URL.
class LocalModelCatalogItem {
  const LocalModelCatalogItem(
    this.name,
    this.fileName,
    this.sizeHint,
    this.url,
  );

  final String name, fileName, sizeHint, url;
}

const localModelCatalog = <LocalModelCatalogItem>[
  LocalModelCatalogItem(
    'Gemma 4 E2B IT (Google)',
    'gemma-4-E2B-it.litertlm',
    '~2.6 GB · 8 GB+ RAM · LiteRT-LM',
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
  ),
  LocalModelCatalogItem(
    'Gemma 4 E4B IT (Google)',
    'gemma-4-E4B-it.litertlm',
    '~3.6 GB · 12 GB+ RAM · LiteRT-LM',
    'https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/main/gemma-4-E4B-it.litertlm',
  ),
  LocalModelCatalogItem(
    'Qwen 2.5 0.5B Q8 (Rapide)',
    'Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
    '~500 MB · INT8 · sans jeton',
    'https://huggingface.co/litert-community/Qwen2.5-0.5B-Instruct/resolve/main/Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
  ),
  LocalModelCatalogItem(
    'Qwen 2.5 1.5B Q8 (Intelligent)',
    'Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
    '~1.5 GB · INT8 · sans jeton',
    'https://huggingface.co/litert-community/Qwen2.5-1.5B-Instruct/resolve/main/Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
  ),
];

/// On-device model block: HuggingFace token, background downloads and the
/// `.task` file backing the assistant. No URL or API key is exposed.
class LocalModelsSection extends StatefulWidget {
  const LocalModelsSection({
    super.key,
    required this.urlCtrl,
    required this.modelCtrl,
    required this.hfTokenCtrl,
    required this.labelCtrl,
  });

  final TextEditingController urlCtrl;
  final TextEditingController modelCtrl;
  final TextEditingController hfTokenCtrl;
  final TextEditingController labelCtrl;

  @override
  State<LocalModelsSection> createState() => _LocalModelsSectionState();
}

class _LocalModelsSectionState extends State<LocalModelsSection> {
  final _manager = LocalModelDownloadManager.instance;

  @override
  void initState() {
    super.initState();
    widget.urlCtrl.addListener(_onPathChanged);
    _manager.refreshInstalled();
  }

  @override
  void dispose() {
    widget.urlCtrl.removeListener(_onPathChanged);
    super.dispose();
  }

  void _onPathChanged() {
    if (mounted) setState(() {});
  }
  Future<void> _pickFile() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty || picked.first.path == null) return;
    final src = File(picked.first.path!);
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'models'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final dst = File(p.join(dir.path, picked.first.name));
    if (src.path != dst.path) await src.copy(dst.path);
    await _manager.refreshInstalled();
    if (!mounted) return;
    setState(() {
      widget.urlCtrl.text = dst.path;
      widget.modelCtrl.text = picked.first.name;
      if (widget.labelCtrl.text.trim().isEmpty) {
        widget.labelCtrl.text = 'Local · ${picked.first.name}';
      }
    });
  }

  void _useModel(String path, String name) {
    setState(() {
      widget.urlCtrl.text = path;
      widget.modelCtrl.text = name;
      if (widget.labelCtrl.text.trim().isEmpty) widget.labelCtrl.text = name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        providerTextField(
          context,
          controller: widget.hfTokenCtrl,
          label: context.tr(
            'Jeton HuggingFace (facultatif)',
            'HuggingFace token (optional)',
          ),
          hint: context.tr(
            'Inutile pour Gemma 4 / Qwen LiteRT-LM',
            'Not needed for Gemma 4 / Qwen LiteRT-LM',
          ),
          obscure: true,
        ),
        const SizedBox(height: 10),
        ListenableBuilder(
          listenable: _manager,
          builder: (context, _) {
            final active = _manager.active;
            final installed = _manager.installed;
            final error = _manager.lastError;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (error != null) ...[
                  NoklyrErrorBanner(
                    message: error,
                    onDismiss: _manager.clearError,
                  ),
                  const SizedBox(height: 8),
                ],
                for (final item in localModelCatalog)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _catalogRow(item, active, installed[item.fileName]),
                  ),
              ],
            );
          },
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.outline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.urlCtrl.text.trim().isEmpty
                      ? context.tr(
                          'Aucun fichier de modèle sélectionné',
                          'No model file selected',
                        )
                      : widget.urlCtrl.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 10.5,
                  ).copyWith(color: cs.onSurface),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _pickFile,
                child: Text(context.tr('Choisir un fichier', 'Choose file')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _catalogRow(
    LocalModelCatalogItem item,
    ActiveModelDownload? active,
    String? path,
  ) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final downloading = active?.fileName == item.fileName;
    final buttonStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      minimumSize: Size.zero,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: path != null && widget.urlCtrl.text == path
              ? sem.success
              : cs.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                    Text(
                      item.sizeHint,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                  ],
                ),
              ),
              if (path != null) ...[
                FilledButton(
                  onPressed: () => _useModel(path, item.name),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                  ),
                  child: Text(context.tr('Utiliser', 'Use')),
                ),
                IconButton(
                  tooltip: context.tr('Supprimer le fichier', 'Delete file'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () async {
                    await _manager.deleteModel(path);
                    if (widget.urlCtrl.text == path && mounted) {
                      setState(widget.urlCtrl.clear);
                    }
                  },
                ),
              ] else if (downloading)
                OutlinedButton(
                  onPressed: _manager.cancelActive,
                  style: buttonStyle,
                  child: Text(context.l10n.actionCancel),
                )
              else
                OutlinedButton(
                  onPressed: active != null
                      ? null
                      : () => _manager.startBackgroundDownload(
                          url: item.url,
                          fileName: item.fileName,
                          modelName: item.name,
                          hfToken: widget.hfTokenCtrl.text.trim(),
                        ),
                  style: buttonStyle,
                  child: Text(context.tr('Télécharger', 'Download')),
                ),
            ],
          ),
          if (downloading) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: active!.progress > 0 ? active.progress : null,
            ),
            const SizedBox(height: 4),
            Text(
              active.progressLabel,
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }
}
