import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

enum NoklyrTone { neutral, accent, success, warning, danger, info }

/// Unified hairline surface container used across feature views.
class NoklyrSurfaceCard extends StatelessWidget {
  const NoklyrSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.elevated = false,
    this.borderColor,
    this.onTap,
    this.borderRadius = 12,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool elevated;
  final Color? borderColor;
  final VoidCallback? onTap;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final bg = elevated ? sem.surfaceElevated : cs.surface;
    final radius = BorderRadius.circular(borderRadius);

    final inner = Padding(padding: padding, child: child);
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? cs.outline, width: 1),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? inner
            : InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: inner,
              ),
      ),
    );
  }
}

/// Crisp uppercase section header with optional trailing label or widget.
class NoklyrSectionHeader extends StatelessWidget {
  const NoklyrSectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Compact WCAG AA semantic status pill for Dark & Light modes.
class NoklyrStatusPill extends StatelessWidget {
  const NoklyrStatusPill({
    super.key,
    required this.label,
    this.tone = NoklyrTone.neutral,
    this.icon,
    this.showDot = false,
    this.onTap,
  });

  final String label;
  final NoklyrTone tone;
  final IconData? icon;
  final bool showDot;
  final VoidCallback? onTap;

  (Color fg, Color bg, Color border) _colors(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return switch (tone) {
      NoklyrTone.neutral => (
        cs.onSurfaceVariant,
        cs.surfaceContainerHighest,
        cs.outline,
      ),
      NoklyrTone.accent => (
        sem.accent,
        sem.accentMuted,
        sem.accent.withValues(alpha: 0.35),
      ),
      NoklyrTone.success => (
        sem.success,
        sem.successBg,
        sem.success.withValues(alpha: 0.35),
      ),
      NoklyrTone.warning => (
        sem.warning,
        sem.warningBg,
        sem.warning.withValues(alpha: 0.35),
      ),
      NoklyrTone.danger => (
        sem.danger,
        sem.dangerBg,
        sem.danger.withValues(alpha: 0.35),
      ),
      NoklyrTone.info => (
        sem.info,
        sem.infoBg,
        sem.info.withValues(alpha: 0.35),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = _colors(context);
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: onTap,
      child: child,
    );
  }
}

/// SafeArea- and keyboard-aware modal sheet container so actions never hide
/// behind Android navigation bars or soft keyboards.
class NoklyrModalSheet extends StatelessWidget {
  const NoklyrModalSheet({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 16),
    this.maxHeightFactor = 0.88,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final safeMaxHeight =
        ((screenH - viewInsetsBottom) * maxHeightFactor).clamp(180.0, screenH);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsetsBottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: safeMaxHeight),
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Standardized modal bottom sheet opener guaranteeing `useSafeArea: true` and
/// proper Android inset + soft keyboard handling.
Future<T?> showNoklyrSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  double maxHeightFactor = 0.88,
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 4, 16, 16),
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: isScrollControlled,
    builder: (ctx) => NoklyrModalSheet(
      maxHeightFactor: maxHeightFactor,
      padding: padding,
      child: builder(ctx),
    ),
  );
}
