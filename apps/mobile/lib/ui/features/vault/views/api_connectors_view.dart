import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Manage encrypted Business & Dev API connectors (GitHub, Stripe, PayPal, Custom REST).
class ApiConnectorsView extends StatefulWidget {
  const ApiConnectorsView({
    super.key,
    required this.repository,
  });

  final ApiConnectorsRepository repository;

  @override
  State<ApiConnectorsView> createState() => _ApiConnectorsViewState();
}

class _ApiConnectorsViewState extends State<ApiConnectorsView> {
  List<ApiConnector> _connectors = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await widget.repository.listConnectors();
    if (mounted) {
      setState(() {
        _connectors = list;
        _loading = false;
      });
    }
  }

  Future<void> _showAddDialog() async {
    ApiConnectorPreset preset = ApiConnectorPreset.github;
    final labelCtrl = TextEditingController(text: 'GitHub');
    final urlCtrl = TextEditingController(text: preset.defaultBaseUrl);
    final tokenCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(
            ctx.tr('Nouveau connecteur API', 'New API Connector'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ApiConnectorPreset.values
                      .map(
                        (p) => ChoiceChip(
                          label: Text(p.label),
                          selected: preset == p,
                          onSelected: (_) {
                            setModalState(() {
                              preset = p;
                              labelCtrl.text = p.label;
                              urlCtrl.text = p.defaultBaseUrl;
                            });
                          },
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: labelCtrl,
                  decoration: InputDecoration(
                    labelText: ctx.tr('Libellé', 'Label'),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                  decoration: const InputDecoration(labelText: 'Base URL'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokenCtrl,
                  obscureText: true,
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: ctx.tr(
                      'Clé API / PAT (chiffrée dans le coffre)',
                      'API Key / PAT (encrypted in Vault)',
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(ctx.l10n.actionCancel),
            ),
            FilledButton(
              onPressed: () async {
                if (labelCtrl.text.trim().isEmpty ||
                    urlCtrl.text.trim().isEmpty) {
                  return;
                }
                await widget.repository.createConnector(
                  label: labelCtrl.text.trim(),
                  preset: preset,
                  baseUrl: urlCtrl.text.trim(),
                  secretToken: tokenCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _reload();
              },
              child: Text(ctx.l10n.actionSave),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('APIs business & dev', 'Business & Dev APIs')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _showAddDialog,
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
              ),
              child: const Text('+ API'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _connectors.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      context.tr(
                        'Connectez GitHub (code + CI), Stripe, PayPal ou toute API REST personnalisée.\nVotre assistant IA peut les interroger et créer des graphiques Cockpit en direct.',
                        'Connect GitHub (code + CI), Stripe, PayPal, or any custom REST API.\nYour AI assistant can query them and build live Cockpit charts.',
                      ),
                      textAlign: TextAlign.center,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _connectors.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final c = _connectors[index];
                    final sem = NoklyrTheme.semantic(context);
                    final policyColor = switch (c.defaultPolicy) {
                      ToolPolicy.auto => sem.success,
                      ToolPolicy.confirm => sem.warning,
                      ToolPolicy.deny => sem.danger,
                    };
                    return Card(
                      child: ListTile(
                        title: Text(c.label),
                        subtitle: Text(
                          '${c.preset.label} · ${c.baseUrl}',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () async {
                                await widget.repository.updateConnector(
                                  c.copyWith(
                                    defaultPolicy: c.defaultPolicy.next,
                                  ),
                                );
                                await _reload();
                              },
                              child: Text(
                                '${c.defaultPolicy.localizedLabel(context.l10n)} ↻',
                                style:
                                    NoklyrTheme.monoStyle(context, fontSize: 11)
                                        .copyWith(
                                  color: policyColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                await widget.repository.deleteConnector(c.id);
                                await _reload();
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
      ),
    );
  }
}