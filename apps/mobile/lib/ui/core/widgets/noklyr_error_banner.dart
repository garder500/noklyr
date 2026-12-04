import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Readable, full-text semantic error banner (never truncated to 2 tiny lines).
class NoklyrErrorBanner extends StatelessWidget {
  const NoklyrErrorBanner({
    super.key,
    required this.message,
    this.onDismiss,
  });

  final String message;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: sem.dangerBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: sem.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: sem.danger),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              message,
              style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
                color: sem.danger,
                height: 1.4,
              ),
            ),
          ),
          if (onDismiss != null) ...[
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.close, size: 16, color: sem.danger),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
