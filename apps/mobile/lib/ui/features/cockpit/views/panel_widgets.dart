import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Native monochrome renderer for AI-generated [DashboardPanel]s
/// (`kpi`, `lineChart`, `barChart`, `table`).
class DashboardPanelCard extends StatelessWidget {
  const DashboardPanelCard({
    super.key,
    required this.panel,
    required this.onDelete,
  });

  final DashboardPanel panel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Map<String, dynamic> data = const {};
    try {
      final decoded = jsonDecode(panel.payloadJson);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {
      data = const {};
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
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
                        panel.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (panel.subtitle != null && panel.subtitle!.isNotEmpty)
                        Text(
                          panel.subtitle!,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Text(
                    panel.kind.label,
                    style: NoklyrTheme.monoStyle(context, fontSize: 9),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove panel',
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: onDelete,
                ),
              ],
            ),
            const SizedBox(height: 12),
            switch (panel.kind) {
              DashboardPanelKind.kpi => _KpiBody(data: data),
              DashboardPanelKind.lineChart => _ChartBody(
                  data: data,
                  isBar: false,
                ),
              DashboardPanelKind.barChart => _ChartBody(
                  data: data,
                  isBar: true,
                ),
              DashboardPanelKind.table => _TableBody(data: data),
            },
          ],
        ),
      ),
    );
  }
}

class _KpiBody extends StatelessWidget {
  const _KpiBody({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final value = data['value']?.toString() ?? '—';
    final delta = data['delta']?.toString();
    final note = data['note']?.toString();
    final isNeg = delta != null && delta.startsWith('-');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                fontFamily: NoklyrTheme.monoFontFamily,
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
            if (delta != null && delta.isNotEmpty) ...[
              const SizedBox(width: 10),
              Text(
                delta,
                style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
                  color: isNeg
                      ? const Color(0xFFF87171)
                      : const Color(0xFF4ADE80),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
        if (note != null && note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(note, style: NoklyrTheme.monoStyle(context, fontSize: 11)),
        ],
      ],
    );
  }
}

class _ChartBody extends StatelessWidget {
  const _ChartBody({required this.data, required this.isBar});
  final Map<String, dynamic> data;
  final bool isBar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rawPoints = data['points'];
    final points = <({String label, double value})>[];
    if (rawPoints is List) {
      for (final p in rawPoints.whereType<Map<String, dynamic>>()) {
        final v = (p['value'] as num?)?.toDouble();
        if (v != null) {
          points.add((label: p['label']?.toString() ?? '', value: v));
        }
      }
    }

    if (points.isEmpty) {
      return Text(
        'No chart data points',
        style: NoklyrTheme.monoStyle(context, fontSize: 11),
      );
    }

    final unit = data['unit']?.toString() ?? '';
    final maxVal = points.map((p) => p.value).reduce(math.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 130,
          width: double.infinity,
          child: CustomPaint(
            painter: _MonochromeChartPainter(
              values: points.map((p) => p.value).toList(),
              isBar: isBar,
              strokeColor: cs.onSurface,
              gridColor: cs.outline,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final p in points.take(6))
              Text(
                p.label,
                style: NoklyrTheme.monoStyle(context, fontSize: 9),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'max: ${maxVal.toStringAsFixed(maxVal.truncateToDouble() == maxVal ? 0 : 1)}$unit',
          style: NoklyrTheme.monoStyle(context, fontSize: 10),
        ),
      ],
    );
  }
}

class _MonochromeChartPainter extends CustomPainter {
  _MonochromeChartPainter({
    required this.values,
    required this.isBar,
    required this.strokeColor,
    required this.gridColor,
  });

  final List<double> values;
  final bool isBar;
  final Color strokeColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // 3 horizontal hairline guides
    for (final frac in [0.0, 0.5, 1.0]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final maxV = values.reduce(math.max);
    final minV = isBar ? 0.0 : values.reduce(math.min);
    final span = (maxV - minV).abs() < 1e-6 ? 1.0 : (maxV - minV);

    if (isBar) {
      final barPaint = Paint()..color = strokeColor;
      final slot = size.width / values.length;
      final barW = math.max(6.0, slot * 0.55);
      for (var i = 0; i < values.length; i++) {
        final norm = ((values[i] - minV) / span).clamp(0.05, 1.0);
        final h = norm * (size.height - 8);
        final left = i * slot + (slot - barW) / 2;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, size.height - h, barW, h),
          const Radius.circular(3),
        );
        canvas.drawRRect(rect, barPaint);
      }
      return;
    }

    // Line chart
    final linePaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    final stepX = values.length == 1 ? 0.0 : size.width / (values.length - 1);
    for (var i = 0; i < values.length; i++) {
      final x = i * stepX;
      final norm = ((values[i] - minV) / span).clamp(0.0, 1.0);
      final y = size.height - 8 - norm * (size.height - 16);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, linePaint);

    // Subtle area fill
    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final fillPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _MonochromeChartPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.isBar != isBar ||
      oldDelegate.strokeColor != strokeColor;
}

class _TableBody extends StatelessWidget {
  const _TableBody({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cols = (data['columns'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final rows = (data['rows'] as List<dynamic>?)
            ?.whereType<List<dynamic>>()
            .toList() ??
        const <List<dynamic>>[];

    if (rows.isEmpty) {
      return Text('Empty table', style: NoklyrTheme.monoStyle(context));
    }

    return Column(
      children: [
        if (cols.isNotEmpty) ...[
          Row(
            children: [
              for (final c in cols)
                Expanded(
                  child: Text(
                    c.toUpperCase(),
                    style: NoklyrTheme.monoStyle(context, fontSize: 9),
                  ),
                ),
            ],
          ),
          const Divider(height: 12),
        ],
        for (final r in rows.take(8))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                for (final cell in r)
                  Expanded(
                    child: Text(
                      cell.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 11)
                          .copyWith(color: cs.onSurface),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
