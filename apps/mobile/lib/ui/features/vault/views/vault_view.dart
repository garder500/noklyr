import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';

/// Vault tab: encrypted storage status, SSH keys manager, paired MCP nodes, and settings.
class VaultView extends StatelessWidget {
  const VaultView({
    super.key,
    required this.themeController,
    required this.nodesViewModel,
  });

  final ThemeController themeController;
  final NodesViewModel nodesViewModel;

  Future<void> _showImportKeyDialog(BuildContext context) async {
    final labelCtrl = TextEditingController();
    final pemCtrl = TextEditingController();
    String algorithm = 'Ed25519';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Import SSH Private Key'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Key label',
                    hintText: 'id_ed25519_noklyr',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: algorithm,
                  decoration: const InputDecoration(labelText: 'Algorithm'),
                  items: const [
                    DropdownMenuItem(value: 'Ed25519', child: Text('Ed25519')),
                    DropdownMenuItem(value: 'RSA', child: Text('RSA')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => algorithm = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pemCtrl,
                  maxLines: 5,
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                  decoration: const InputDecoration(
                    labelText: 'Private Key (OpenSSH / PEM)',
                    hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (labelCtrl.text.trim().isEmpty ||
                    pemCtrl.text.trim().isEmpty) {
                  return;
                }
                await nodesViewModel.addKey(
                  label: labelCtrl.text.trim(),
                  algorithm: algorithm,
                  privateKeyPem: pemCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save to Vault'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Vault'),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([themeController, nodesViewModel]),
        builder: (context, _) {
          final keys = nodesViewModel.keys;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.lock_outline,
                            size: 20,
                            color: colorScheme.onSurface,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Local-First Vault',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          Text(
                            'SQLCipher + Keystore',
                            style: NoklyrTheme.monoStyle(context, fontSize: 11),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'All profiles, SSH keys, S3 tokens, and chat logs remain encrypted on this device. Zero central cloud.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              height: 1.4,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.key_outlined),
                      title: const Text('SSH Keys'),
                      subtitle: Text(
                        '${keys.length} key(s) stored in encrypted vault',
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                      trailing: OutlinedButton(
                        onPressed: () => _showImportKeyDialog(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: const Text('+ Import'),
                      ),
                    ),
                    for (final key in keys) ...[
                      const Divider(),
                      ListTile(
                        dense: true,
                        title: Text(
                          key.label,
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: colorScheme.onSurface),
                        ),
                        subtitle: Text(
                          key.algorithm,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => nodesViewModel.deleteKey(key.id),
                        ),
                      ),
                    ],
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.qr_code_scanner_outlined),
                      title: const Text('Paired MCP Nodes'),
                      subtitle: Text(
                        '0 nodes paired · X25519 E2E sync (v0.2)',
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                    ),
                    const Divider(),
                    SwitchListTile(
                      secondary: Icon(
                        themeController.isDark
                            ? Icons.dark_mode_outlined
                            : Icons.light_mode_outlined,
                      ),
                      title: const Text('Dark Mode'),
                      subtitle: Text(
                        themeController.isDark ? '#0B0D10' : '#FAFAFA',
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                      value: themeController.isDark,
                      onChanged: (_) => themeController.toggle(),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
