import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Editorial visual telemetry dashboard for [NodeDetailView]:
/// - 3 smooth animated radial arc gauges (CPU, RAM, Disk /)
/// - 1m / 5m / 15m Load Average bar graph with core capacity reference line
/// - Live rolling dual-series CPU + RAM area sparkline
/// - Non-truncated uptime, core count, cache & swap metadata footer
class NodeMetricsDashboard extends StatelessWidget {
  const NodeMetricsDashboard({
    super.key,
    required this.latest,
    required this.history,
    required this.isProbing,
    required this.isLive,
    required this.error,
    required this.onProbe,
    required this.onToggleLive,
  });

  final NodeMetrics? latest;
  final List<NodeMetrics> history;
  final bool isProbing;
  final bool isLive;
  final String? error;
  final VoidCallback onProbe;
  final VoidCallback onToggleLive;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final metrics = latest;

    final timestampLabel = metrics == null
        ? null
        : '${metrics.fetchedAt.hour.toString().padLeft(2, '0')}:'
            '${metrics.fetchedAt.minute.toString().padLeft(2, '0')}:'
            '${metrics.fetchedAt.second.toString().padLeft(2, '0')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr(
                  'MÉTRIQUES (SSH SANS AGENT)',
                  'METRICS (AGENTLESS SSH)',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
            ),
            if (timestampLabel != null) ...[
              Text(
                timestampLabel,
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(width: 8),
            ],
            NoklyrStatusPill(
              label: isLive
                  ? 'Live 5s'
                  : context.tr('Démarrer le live', 'Start live'),
              tone: isLive ? NoklyrTone.accent : NoklyrTone.neutral,
              showDot: isLive,
              icon: isLive ? null : Icons.play_arrow_rounded,
              onTap: onToggleLive,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (error != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: sem.dangerBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: sem.danger.withValues(alpha: 0.4)),
            ),
            child: Text(
              error!,
              style: NoklyrTheme.monoStyle(context, fontSize: 11)
                  .copyWith(color: sem.danger),
            ),
          ),
          const SizedBox(height: 8),
        ],

        // Primary 3 Radial Gauges Card
        NoklyrSurfaceCard(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _RadialMetricGauge(
                      label: 'CPU',
                      percent: metrics?.effectiveCpuPercent,
                      sublabel: metrics == null
                          ? '—'
                          : (metrics.cpuCores > 0
                              ? '${metrics.cpuCores} vCPU'
                              : '${context.tr('charge', 'load')} ${metrics.loadAvg}'),
                      baseColor: sem.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _RadialMetricGauge(
                      label: 'RAM',
                      percent: metrics?.ramUsedPercent,
                      sublabel: metrics?.ramSummary ?? '—',
                      baseColor: sem.success,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _RadialMetricGauge(
                      label: context.tr('DISQUE /', 'DISK /'),
                      percent: metrics?.diskUsedPercent,
                      sublabel: metrics?.diskSummary ?? '—',
                      baseColor: sem.info,
                    ),
                  ),
                ],
              ),
              if (metrics == null) ...[
                const SizedBox(height: 10),
                InkWell(
                  onTap: isProbing ? null : onProbe,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      isProbing
                          ? context.tr(
                              'Collecte SSH en cours...',
                              'Collecting SSH metrics...',
                            )
                          : context.tr(
                              'Appuyez sur Sonder ou Live 5s pour afficher les graphiques serveur',
                              'Tap Probe or Live 5s to display server charts',
                            ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        if (metrics != null) ...[
          const SizedBox(height: 10),
          NoklyrSurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _LoadAverageSection(metrics: metrics),
                if (history.length >= 2) ...[
                  const SizedBox(height: 12),
                  Divider(color: sem.borderSubtle, height: 1),
                  const SizedBox(height: 12),
                  _LiveHistorySection(history: history),
                ],
                const SizedBox(height: 12),
                Divider(color: sem.borderSubtle, height: 1),
                const SizedBox(height: 10),
                _SystemFooterStrip(metrics: metrics),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _RadialMetricGauge extends StatelessWidget {
  const _RadialMetricGauge({
    required this.label,
    required this.percent,
    required this.sublabel,
    required this.baseColor,
  });

  final String label;
  final int? percent;
  final String sublabel;
  final Color baseColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final pct = percent;
    final fraction = pct == null ? 0.0 : (pct / 100.0).clamp(0.0, 1.0);
    final activeColor = pct == null
        ? cs.onSurfaceVariant
        : pct >= 85
            ? sem.danger
            : pct >= 65
                ? sem.warning
                : baseColor;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 78,
          height: 68,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: fraction),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, animFraction, _) {
              return CustomPaint(
                painter: _RadialGaugePainter(
                  fraction: animFraction,
                  trackColor: sem.surfaceElevated,
                  activeColor: activeColor,
                  hasValue: pct != null,
                ),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pct == null ? '—' : '$pct%',
                          style: NoklyrTheme.monoStyle(context, fontSize: 15)
                              .copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          label,
                          style: NoklyrTheme.monoStyle(context, fontSize: 9)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 15,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              sublabel,
              style: NoklyrTheme.monoStyle(context, fontSize: 10)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ),
      ],
    );
  }
}

class _RadialGaugePainter extends CustomPainter {
  _RadialGaugePainter({
    required this.fraction,
    required this.trackColor,
    required this.activeColor,
    required this.hasValue,
  });

  final double fraction;
  final Color trackColor;
  final Color activeColor;
  final bool hasValue;

  static const _startAngle = (150.0 * math.pi) / 180.0;
  static const _totalSweep = (240.0 * math.pi) / 180.0;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.56);
    final radius = math.min(size.width, size.height) * 0.44;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const strokeW = 7.0;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, _startAngle, _totalSweep, false, trackPaint);

    if (!hasValue || fraction <= 0.005) return;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      _startAngle,
      _totalSweep * fraction.clamp(0.0, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(_RadialGaugePainter old) =>
      old.fraction != fraction ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor ||
      old.hasValue != hasValue;
}

class _LoadAverageSection extends StatelessWidget {
  const _LoadAverageSection({required this.metrics});

  final NodeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final l1 = metrics.load1m ?? double.tryParse(metrics.loadAvg) ?? 0.0;
    final l5 = metrics.load5m ?? l1;
    final l15 = metrics.load15m ?? l5;
    final samples = <(String, double)>[
      ('1m', l1),
      ('5m', l5),
      ('15m', l15),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('CHARGE MOYENNE', 'LOAD AVERAGE'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '${l1.toStringAsFixed(2)} · ${l5.toStringAsFixed(2)} · ${l15.toStringAsFixed(2)}',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                      .copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 80,
          width: double.infinity,
          child: CustomPaint(
            painter: _LoadBarsPainter(
              samples: samples,
              cpuCores: metrics.cpuCores,
              barColor: sem.accent,
              warnColor: sem.warning,
              dangerColor: sem.danger,
              trackColor: sem.surfaceElevated,
              gridColor: cs.outline,
              labelColor: cs.onSurface,
              mutedColor: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _LoadBarsPainter extends CustomPainter {
  _LoadBarsPainter({
    required this.samples,
    required this.cpuCores,
    required this.barColor,
    required this.warnColor,
    required this.dangerColor,
    required this.trackColor,
    required this.gridColor,
    required this.labelColor,
    required this.mutedColor,
  });

  final List<(String, double)> samples;
  final int cpuCores;
  final Color barColor;
  final Color warnColor;
  final Color dangerColor;
  final Color trackColor;
  final Color gridColor;
  final Color labelColor;
  final Color mutedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final maxSample = samples.fold<double>(0.0, (m, s) => math.max(m, s.$2));
    final cap = cpuCores > 0 ? cpuCores.toDouble() : 1.0;
    final ceiling = math.max(1.0, math.max(cap * 1.1, maxSample * 1.25));

    const topReserve = 16.0;
    const bottomReserve = 18.0;
    final chartH = math.max(20.0, size.height - topReserve - bottomReserve);
    final baselineY = topReserve + chartH;

    final basePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      basePaint,
    );

    if (cpuCores > 0) {
      final capY = baselineY - (cap / ceiling) * chartH;
      final dashPaint = Paint()
        ..color = mutedColor.withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(
          Offset(x, capY),
          Offset(math.min(x + 4, size.width), capY),
          dashPaint,
        );
      }
      final capTp = TextPainter(
        text: TextSpan(
          text: '${cpuCores}c max',
          style: TextStyle(
            fontFamily: NoklyrTheme.monoFontFamily,
            fontSize: 9,
            color: mutedColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      capTp.paint(
        canvas,
        Offset(size.width - capTp.width - 2, capY - capTp.height - 1),
      );
    }

    final slot = size.width / samples.length;
    final barW = math.min(44.0, slot * 0.42);

    for (var i = 0; i < samples.length; i++) {
      final (label, val) = samples[i];
      final ratioToCores = val / cap;
      final fillColor = ratioToCores >= 1.0
          ? dangerColor
          : ratioToCores >= 0.75
              ? warnColor
              : barColor;

      final left = i * slot + (slot - barW) / 2;

      // Track background
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, topReserve, barW, chartH),
          const Radius.circular(5),
        ),
        Paint()..color = trackColor,
      );

      final barH = val <= 0
          ? 2.0
          : ((val / ceiling) * chartH).clamp(4.0, chartH);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, baselineY - barH, barW, barH),
          const Radius.circular(5),
        ),
        Paint()..color = fillColor,
      );

      // Value above bar
      final valTp = TextPainter(
        text: TextSpan(
          text: val.toStringAsFixed(2),
          style: TextStyle(
            fontFamily: NoklyrTheme.monoFontFamily,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      valTp.paint(
        canvas,
        Offset(left + (barW - valTp.width) / 2, 0),
      );

      // Window label below baseline
      final lblTp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: NoklyrTheme.monoFontFamily,
            fontSize: 9.5,
            color: mutedColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lblTp.paint(
        canvas,
        Offset(left + (barW - lblTp.width) / 2, baselineY + 4),
      );
    }
  }

  @override
  bool shouldRepaint(_LoadBarsPainter old) =>
      old.samples != samples ||
      old.cpuCores != cpuCores ||
      old.barColor != barColor ||
      old.gridColor != gridColor;
}

class _LiveHistorySection extends StatelessWidget {
  const _LiveHistorySection({required this.history});

  final List<NodeMetrics> history;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final cpuValues = history.map((m) => m.effectiveCpuPercent.toDouble()).toList();
    final ramValues = history.map((m) => m.ramUsedPercent.toDouble()).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('HISTORIQUE LIVE', 'LIVE HISTORY'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
            ),
            const SizedBox(width: 8),
            _LegendDot(color: sem.accent, label: 'CPU'),
            const SizedBox(width: 8),
            _LegendDot(color: sem.success, label: 'RAM'),
            const SizedBox(width: 8),
            Text(
              '${history.length} pts',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 108,
          width: double.infinity,
          child: CustomPaint(
            painter: _LiveHistoryPainter(
              cpuValues: cpuValues,
              ramValues: ramValues,
              cpuColor: sem.accent,
              ramColor: sem.success,
              gridColor: cs.outline,
              mutedColor: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: NoklyrTheme.monoStyle(context, fontSize: 9.5),
        ),
      ],
    );
  }
}

class _LiveHistoryPainter extends CustomPainter {
  _LiveHistoryPainter({
    required this.cpuValues,
    required this.ramValues,
    required this.cpuColor,
    required this.ramColor,
    required this.gridColor,
    required this.mutedColor,
  });

  final List<double> cpuValues;
  final List<double> ramValues;
  final Color cpuColor;
  final Color ramColor;
  final Color gridColor;
  final Color mutedColor;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 30.0;
    const vPad = 6.0;
    final plotW = math.max(10.0, size.width - leftPad - 4);
    final plotH = math.max(10.0, size.height - vPad * 2);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (final pct in [100, 50, 0]) {
      final y = vPad + (1 - pct / 100.0) * plotH;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + plotW, y),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '$pct%',
          style: TextStyle(
            fontFamily: NoklyrTheme.monoFontFamily,
            fontSize: 8.5,
            color: mutedColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    _drawSeries(canvas, ramValues, leftPad, vPad, plotW, plotH, ramColor);
    _drawSeries(canvas, cpuValues, leftPad, vPad, plotW, plotH, cpuColor);
  }

  void _drawSeries(
    Canvas canvas,
    List<double> values,
    double leftPad,
    double vPad,
    double plotW,
    double plotH,
    Color color,
  ) {
    if (values.length < 2) return;
    final path = Path();
    final fillPath = Path();
    final step = plotW / (values.length - 1);

    Offset? lastPt;
    for (var i = 0; i < values.length; i++) {
      final x = leftPad + i * step;
      final norm = (values[i] / 100.0).clamp(0.0, 1.0);
      final y = vPad + (1 - norm) * plotH;
      final pt = Offset(x, y);
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, vPad + plotH);
        fillPath.lineTo(x, y);
      } else {
        final prevX = leftPad + (i - 1) * step;
        final ctrlX = (prevX + x) / 2;
        final prevY = vPad + (1 - (values[i - 1] / 100.0).clamp(0.0, 1.0)) * plotH;
        path.cubicTo(ctrlX, prevY, ctrlX, y, x, y);
        fillPath.cubicTo(ctrlX, prevY, ctrlX, y, x, y);
      }
      lastPt = pt;
    }

    fillPath.lineTo(leftPad + (values.length - 1) * step, vPad + plotH);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.22),
          color.withValues(alpha: 0.01),
        ],
      ).createShader(Rect.fromLTWH(leftPad, vPad, plotW, plotH));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    if (lastPt != null) {
      canvas.drawCircle(lastPt, 3.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_LiveHistoryPainter old) =>
      old.cpuValues != cpuValues ||
      old.ramValues != ramValues ||
      old.cpuColor != cpuColor ||
      old.ramColor != ramColor;
}

class _SystemFooterStrip extends StatelessWidget {
  const _SystemFooterStrip({required this.metrics});

  final NodeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.schedule, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                context.tr(
                  'Disponibilité : ${metrics.uptime}',
                  'Uptime: ${metrics.uptime}',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 11)
                    .copyWith(color: cs.onSurface),
              ),
            ),
          ],
        ),
        if (metrics.ramCachedMb > 0 || metrics.swapTotalMb > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (metrics.ramCachedMb > 0)
                _MetaTag(
                  label:
                      'Cache ${(metrics.ramCachedMb / 1024).toStringAsFixed(1)} GB',
                  bg: sem.surfaceElevated,
                  border: cs.outline,
                  fg: cs.onSurfaceVariant,
                ),
              if (metrics.swapTotalMb > 0)
                _MetaTag(
                  label:
                      'Swap ${metrics.swapUsedPercent}% · ${metrics.swapSummary}',
                  bg: sem.surfaceElevated,
                  border: cs.outline,
                  fg: cs.onSurfaceVariant,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({
    required this.label,
    required this.bg,
    required this.border,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color border;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(color: fg),
      ),
    );
  }
}
