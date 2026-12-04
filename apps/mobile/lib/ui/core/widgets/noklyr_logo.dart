import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Crisp geometric Noklyr monogram (4 Nodes + precision `N` link + live signal pulse).
class NoklyrLogoMark extends StatelessWidget {
  const NoklyrLogoMark({
    super.key,
    this.size = 88,
    this.progress = 1.0,
    this.pulsePhase = 0.0,
  });

  final double size;

  /// Trace animation progress from `0.0` to `1.0`.
  final double progress;

  /// Signal pulse position along the `N` path (`0.0` to `1.0`).
  final double pulsePhase;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _NoklyrLogoPainter(
          strokeColor: cs.onSurface,
          mutedColor: cs.onSurfaceVariant,
          borderColor: cs.outline,
          progress: progress,
          pulsePhase: pulsePhase,
        ),
      ),
    );
  }
}

class _NoklyrLogoPainter extends CustomPainter {
  _NoklyrLogoPainter({
    required this.strokeColor,
    required this.mutedColor,
    required this.borderColor,
    required this.progress,
    required this.pulsePhase,
  });

  final Color strokeColor;
  final Color mutedColor;
  final Color borderColor;
  final double progress;
  final double pulsePhase;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Outer subtle rounded square frame
    final frameRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.06, h * 0.06, w * 0.88, h * 0.88),
      Radius.circular(w * 0.22),
    );
    canvas.drawRRect(
      frameRect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final bl = Offset(w * 0.28, h * 0.72);
    final tl = Offset(w * 0.28, h * 0.28);
    final br = Offset(w * 0.72, h * 0.72);
    final tr = Offset(w * 0.72, h * 0.28);

    // Subtle secondary cross-link
    final crossOpacity = ((progress - 0.35) / 0.65).clamp(0.0, 1.0);
    if (crossOpacity > 0) {
      canvas.drawLine(
        bl,
        tr,
        Paint()
          ..color = mutedColor.withValues(alpha: 0.35 * crossOpacity)
          ..strokeWidth = w * 0.02
          ..strokeCap = StrokeCap.round,
      );
    }

    // Main N path traced progressively
    final fullPath = Path()
      ..moveTo(bl.dx, bl.dy)
      ..lineTo(tl.dx, tl.dy)
      ..lineTo(br.dx, br.dy)
      ..lineTo(tr.dx, tr.dy);

    final metrics = fullPath.computeMetrics().toList();
    if (metrics.isNotEmpty) {
      final metric = metrics.first;
      final drawLen = metric.length * progress.clamp(0.0, 1.0);
      final extracted = metric.extractPath(0, drawLen);

      canvas.drawPath(
        extracted,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.068
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      // Glowing signal pulse traveling along the link
      if (progress > 0.75) {
        final tangent =
            metric.getTangentForOffset(metric.length * pulsePhase.clamp(0.0, 1.0));
        if (tangent != null) {
          canvas.drawCircle(
            tangent.position,
            w * 0.065,
            Paint()
              ..color = const Color(0xFF4ADE80).withValues(alpha: 0.28)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
          canvas.drawCircle(
            tangent.position,
            w * 0.032,
            Paint()..color = const Color(0xFF4ADE80),
          );
        }
      }
    }

    // 4 geometric node vertices scaling in
    final nodeScale = Curves.easeOutBack.transform(progress.clamp(0.0, 1.0));
    final nodePaint = Paint()..color = strokeColor;
    final activeNodePaint = Paint()..color = const Color(0xFF4ADE80);

    canvas.drawCircle(bl, w * 0.052 * nodeScale, nodePaint);
    canvas.drawCircle(tl, w * 0.062 * nodeScale, nodePaint);
    canvas.drawCircle(br, w * 0.062 * nodeScale, nodePaint);
    canvas.drawCircle(tr, w * 0.055 * nodeScale, activeNodePaint);
  }

  @override
  bool shouldRepaint(covariant _NoklyrLogoPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.pulsePhase != pulsePhase ||
      oldDelegate.strokeColor != strokeColor;
}

/// Sleek animated Noklyr splash overlay shown briefly on launch before revealing [child].
class NoklyrSplashGate extends StatefulWidget {
  const NoklyrSplashGate({
    super.key,
    required this.child,
    this.skipSplash = false,
  });

  final Widget child;
  final bool skipSplash;

  @override
  State<NoklyrSplashGate> createState() => _NoklyrSplashGateState();
}

class _NoklyrSplashGateState extends State<NoklyrSplashGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _traceAnim;
  late final Animation<double> _pulseAnim;
  late final Animation<double> _textFadeAnim;
  late final Animation<double> _overlayFadeAnim;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    if (widget.skipSplash) {
      _done = true;
      return;
    }

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );

    _traceAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );
    _pulseAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.45, 0.88, curve: Curves.easeInOut),
    );
    _textFadeAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.35, 0.72, curve: Curves.easeOut),
    );
    _overlayFadeAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.80, 1.0, curve: Curves.easeInOut),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    if (!widget.skipSplash) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;

    final bg = Theme.of(context).scaffoldBackgroundColor;
    final cs = Theme.of(context).colorScheme;

    return Stack(
      children: [
        widget.child,
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Opacity(
              opacity: 1.0 - _overlayFadeAnim.value,
              child: ColoredBox(
                color: bg,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NoklyrLogoMark(
                        size: 104,
                        progress: _traceAnim.value,
                        pulsePhase: _pulseAnim.value,
                      ),
                      const SizedBox(height: 24),
                      Opacity(
                        opacity: _textFadeAnim.value,
                        child: Transform.translate(
                          offset: Offset(0, lerpDouble(10, 0, _textFadeAnim.value)!),
                          child: Column(
                            children: [
                              Text(
                                'NOKLYR',
                                style: TextStyle(
                                  fontFamily: NoklyrTheme.monoFontFamily,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 6.0,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'LOCAL-FIRST COCKPIT · VAULT READY',
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 10,
                                ).copyWith(letterSpacing: 1.6),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
