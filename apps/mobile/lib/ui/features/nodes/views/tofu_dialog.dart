import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Displays a TOFU first-seen host key confirmation dialog.
/// Returns `true` if the user explicitly trusts and saves the fingerprint.
Future<bool> showTofuFirstSeenDialog(
  BuildContext context,
  HostKeyFirstSeenException info,
) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: const Text('Verify SSH Host Key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'First connection to ${info.host}. Confirm this ${info.keyType} fingerprint to trust future connections (TOFU):',
              style: Theme.of(ctx)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.outline),
              ),
              child: SelectableText(
                info.fingerprint,
                style: NoklyrTheme.monoStyle(ctx, fontSize: 11),
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Trust & Connect'),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Displays a blocking MITM alert when a known host's SSH key has changed.
/// Returns `true` only if the user explicitly accepts the new fingerprint.
Future<bool> showTofuMismatchDialog(
  BuildContext context,
  HostKeyMismatchException info,
) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: cs.error, size: 22),
            const SizedBox(width: 8),
            const Expanded(child: Text('Host Key Mismatch')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The SSH host key for ${info.host} has changed! Connection was blocked to protect against a MITM attack (or server reinstall).',
              style: Theme.of(ctx)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.error.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Expected:',
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                  ),
                  SelectableText(
                    info.expectedFingerprint,
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Received:',
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10)
                        .copyWith(color: cs.error),
                  ),
                  SelectableText(
                    info.actualFingerprint,
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10)
                        .copyWith(color: cs.error),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Abort'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Replace Key',
              style: TextStyle(color: cs.error),
            ),
          ),
        ],
      );
    },
  );
  return result ?? false;
}
