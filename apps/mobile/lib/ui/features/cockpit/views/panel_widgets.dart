import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/editorial_markdown.dart';
import 'package:noklyr/ui/features/artifacts/views/artifact_viewer_view.dart';

/// Native monochrome renderer for AI-generated [DashboardPanel]s
/// (`kpi`, `lineChart`, `barChart`, `table`, `statusList`, `keyValue`,
/// `markdown`, `artifact`).
class DashboardPanelCard extends StatelessWidget {
  const DashboardPanelCard({
    super.key,
    required this.panel,
    required this.onDelete,
    this.artifactsRepository,
    this.onRefresh,
    this.onEdit,
    this.isLive = false,
    this.isRefreshing = false,
    this.lastRefreshed,
    this.error,
  });

  final DashboardPanel panel;
  final VoidCallback onDelete;
  final ArtifactsRepository? artifactsRepository;

  /// Pull the source again now (only meaningful for a live panel).
  final Future<void> Function()? onRefresh;
  final VoidCallback? onEdit;
  final bool isLive;
  final bool isRefreshing;
  final DateTime? lastRefreshed;
  final String? error;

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
                        style: Theme.of(context).textTheme.titleSmall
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Text(
                    panel.kind.label,
                    style: NoklyrTheme.monoStyle(context, fontSize: 9),
                  ),
                ),
                if (onRefresh != null)
                  IconButton(
                    tooltip: context.tr(
                      'Actualiser maintenant',
                      'Refresh now',
                    ),
                    icon: isRefreshing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          )
                        : const Icon(Icons.refresh, size: 16),
                    onPressed: isRefreshing ? null : () => onRefresh!(),
                  ),
                if (onEdit != null)
                  IconButton(
                    tooltip: context.tr(
                      'Modifier le panneau',
                      'Edit panel',
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    onPressed: onEdit,
                  ),
                IconButton(
                  tooltip: context.tr('Retirer le panneau', 'Remove panel'),
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: onDelete,
                ),
              ],
            ),
            if (isLive)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Icon(Icons.sensors, size: 11, color: cs.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                      lastRefreshed == null
                          ? context.tr(
                              'En direct · en attente',
                              'Live · waiting',
                            )
                          : context.tr(
                              'En direct · maj ${_hhmm(lastRefreshed!)}',
                              'Live · updated ${_hhmm(lastRefreshed!)}',
                            ),
                      style: NoklyrTheme.monoStyle(context, fontSize: 9.5),
                    ),
                  ],
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  error!,
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 10,
                  ).copyWith(color: cs.error),
                ),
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
              DashboardPanelKind.statusList => _StatusListBody(data: data),
              DashboardPanelKind.keyValue => _KeyValueBody(data: data),
              DashboardPanelKind.markdown => _MarkdownBody(data: data),
              DashboardPanelKind.artifact => _ArtifactBody(
                data: data,
                artifactsRepository: artifactsRepository,
              ),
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
    final declared = data['value'];
    final rawValue = (declared == null || _isBlankScalar(declared))
        ? _firstScalar(data)
        : declared;
    final value = _scalarText(rawValue);
    final rawDelta = data['delta'] ?? data['change'] ?? data['variation'];
    final delta = rawDelta == null ? null : _scalarText(rawDelta);
    final note = data['note']?.toString();
    final isNeg = delta != null && delta.trimLeft().startsWith('-');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: NoklyrTheme.monoFontFamily,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
            ),
            if (delta != null && delta.isNotEmpty && delta != '—') ...[
              const SizedBox(width: 10),
              Text(
                delta,
                style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
                  color: isNeg ? cs.error : cs.onSurface,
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
    final points = _parsePoints(data['points'] ?? data['values']);

    if (points.isEmpty) {
      return Text(
        context.tr('Aucune donnée', 'No data'),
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
          children: [
            for (final p in points.take(6))
              Expanded(
                child: Text(
                  p.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: NoklyrTheme.monoStyle(context, fontSize: 9),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'max : ${maxVal.toStringAsFixed(maxVal.truncateToDouble() == maxVal ? 0 : 1)}$unit',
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
    final rawRows = data['rows'] as List<dynamic>? ?? const <dynamic>[];
    var cols =
        (data['columns'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];

    if (cols.isEmpty) {
      for (final row in rawRows) {
        if (row is Map) {
          cols = row.keys.map((k) => k.toString()).toList();
          break;
        }
      }
    }

    final rows = <List<String>>[];
    for (final row in rawRows) {
      if (row is Map) {
        final source = cols.isEmpty
            ? row.keys.map((k) => k.toString()).toList()
            : cols;
        rows.add([for (final c in source) _cellText(row[c])]);
      } else if (row is List) {
        final width = cols.isNotEmpty ? cols.length : row.length;
        rows.add([
          for (var i = 0; i < width; i++)
            i < row.length ? _cellText(row[i]) : '',
        ]);
      }
    }

    if (rows.isEmpty) {
      return Text(
        context.tr('Aucune ligne', 'No rows'),
        style: NoklyrTheme.monoStyle(context),
      );
    }

    final width = cols.isNotEmpty
        ? cols.length
        : rows.map((r) => r.length).reduce(math.max);

    return Column(
      children: [
        if (cols.isNotEmpty) ...[
          Row(
            children: [
              for (final c in cols)
                Expanded(
                  child: Text(
                    c.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                for (var i = 0; i < width; i++)
                  Expanded(
                    child: Text(
                      i < r.length ? r[i] : '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: cs.onSurface),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One service health row: dot, name, latency, optional detail.
class _StatusListBody extends StatelessWidget {
  const _StatusListBody({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final raw = data['services'] ?? data['items'];
    final services = <_ServiceStatus>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          final name =
              entry['name'] ??
              entry['label'] ??
              entry['service'] ??
              entry['title'];
          if (name == null || name.toString().trim().isEmpty) continue;
          services.add(
            _ServiceStatus(
              name: name.toString(),
              status:
                  '${entry['status'] ?? entry['state'] ?? entry['health'] ?? ''}'
                      .toLowerCase(),
              latency:
                  '${entry['latency'] ?? entry['ms'] ?? entry['ping'] ?? ''}',
              detail:
                  '${entry['detail'] ?? entry['message'] ?? entry['description'] ?? ''}',
            ),
          );
        } else if (entry is String && entry.trim().isNotEmpty) {
          services.add(_ServiceStatus(name: entry.trim(), status: ''));
        }
      }
    }

    if (services.isEmpty) return const _EmptyBody();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < services.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              _StatusDot(status: services[i].status),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  services[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (services[i].latency.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  services[i].latency,
                  style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                ),
              ],
            ],
          ),
          if (services[i].detail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 2),
              child: Text(
                services[i].detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NoklyrTheme.monoStyle(context, fontSize: 9.5),
              ),
            ),
        ],
      ],
    );
  }
}

class _ServiceStatus {
  const _ServiceStatus({
    required this.name,
    required this.status,
    this.latency = '',
    this.detail = '',
  });

  final String name;
  final String status;
  final String latency;
  final String detail;
}

/// Filled dot for `ok`, hairline ring for `degraded`, cross for `down`.
class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});
  final String status;

  static const _okStates = {
    'ok',
    'up',
    'online',
    'healthy',
    'ready',
    'pass',
    'success',
    'running',
  };
  static const _downStates = {
    'down',
    'offline',
    'error',
    'fail',
    'failed',
    'critical',
    'unhealthy',
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final value = status.trim().toLowerCase();
    final Widget mark;
    if (_okStates.contains(value)) {
      mark = Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(shape: BoxShape.circle, color: cs.onSurface),
      );
    } else if (_downStates.contains(value)) {
      mark = Icon(Icons.close, size: 10, color: cs.error);
    } else {
      mark = Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: cs.outline, width: 1.2),
        ),
      );
    }
    return SizedBox(width: 10, height: 10, child: Center(child: mark));
  }
}

/// Aligned key/value rows from `entries` or a flat JSON object.
class _KeyValueBody extends StatelessWidget {
  const _KeyValueBody({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final entries = _parseEntries(data);
    if (entries.isEmpty) return const _EmptyBody();

    final dense = entries.length > 3;
    return Column(
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0 && dense)
            Divider(height: 9, thickness: 0.5, color: cs.outline),
          Padding(
            padding: EdgeInsets.symmetric(vertical: dense ? 3 : 2),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    entries[i].key,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(
                      context,
                      fontSize: 10.5,
                    ).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 5,
                  child: Text(
                    entries[i].value,
                    maxLines: 1,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(
                      context,
                      fontSize: 11,
                    ).copyWith(color: cs.onSurface),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Plain-text body: newlines preserved, mono 11.5, capped at 12 lines.
class _MarkdownBody extends StatelessWidget {
  const _MarkdownBody({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final raw = data['markdown'] ?? data['text'] ?? data['content'];
    final lines = _textLines(raw?.toString() ?? '');
    if (lines.isEmpty) return const _EmptyBody();

    final truncated = lines.length > 12;
    final visible = lines.take(12).join('\n');
    return Text(
      truncated ? '$visible…' : visible,
      style: NoklyrTheme.monoStyle(
        context,
        fontSize: 11.5,
      ).copyWith(color: cs.onSurface, height: 1.5),
    );
  }
}

class _ArtifactBody extends StatefulWidget {
  const _ArtifactBody({required this.data, this.artifactsRepository});

  final Map<String, dynamic> data;
  final ArtifactsRepository? artifactsRepository;

  @override
  State<_ArtifactBody> createState() => _ArtifactBodyState();
}

class _ArtifactBodyState extends State<_ArtifactBody> {
  AppArtifact? _artifact;
  bool _loading = false;

  String get _refName =>
      (widget.data['artifact_name'] ?? widget.data['name'] ?? '')
          .toString()
          .trim();

  String get _refId =>
      (widget.data['artifact_id'] ?? widget.data['id'] ?? '')
          .toString()
          .trim();

  ArtifactScope get _scope =>
      ArtifactScope.fromName(widget.data['scope']?.toString());

  String get _scopeId => (widget.data['scope_id'] ?? '').toString().trim();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _ArtifactBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.artifactsRepository != widget.artifactsRepository) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final repo = widget.artifactsRepository;
    if (repo == null) return;
    if (_refId.isEmpty && _refName.isEmpty) {
      if (mounted) setState(() => _artifact = null);
      return;
    }
    if (mounted) setState(() => _loading = true);
    try {
      AppArtifact? found;
      if (_refId.isNotEmpty) {
        found = await repo.getById(_refId);
      }
      if (found == null && _refName.isNotEmpty) {
        found = await repo.getArtifact(
          scope: _scope,
          scopeId: _scopeId,
          name: _refName,
        );
        if (found == null && _scope != ArtifactScope.global) {
          found = await repo.getArtifact(
            scope: ArtifactScope.global,
            name: _refName,
          );
        }
      }
      if (mounted) {
        setState(() {
          _artifact = found;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final note = widget.data['note']?.toString().trim() ?? '';
    final label = _artifact?.displayTitle ??
        (_refName.isNotEmpty
            ? _refName
            : (_refId.isNotEmpty ? _refId : 'Artifact'));

    if (_loading && _artifact == null) {
      return Text(
        context.tr('Chargement de $label…', 'Loading $label…'),
        style: NoklyrTheme.monoStyle(context, fontSize: 11),
      );
    }

    final art = _artifact;
    Widget? preview;
    if (art != null) {
      if (art.isMarkdown) {
        preview = EditorialMarkdown(text: art.content, baseFontSize: 12.5);
      } else if (art.isRasterImage) {
        try {
          final bytes = base64Decode(
            art.content.replaceAll(RegExp(r'\s+'), ''),
          );
          preview = ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: Image.memory(bytes, fit: BoxFit.contain),
          );
        } catch (_) {}
      } else if (!art.isBase64) {
        final lines = _textLines(art.content);
        final visible = lines.take(6).join('\n');
        preview = Text(
          lines.length > 6 ? '$visible…' : visible,
          style: NoklyrTheme.monoStyle(
            context,
            fontSize: 10.5,
          ).copyWith(color: cs.onSurface, height: 1.4),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.layers_outlined, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoklyrTheme.monoStyle(
                  context,
                  fontSize: 11.5,
                ).copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
              ),
            ),
            if (art != null) ...[
              const SizedBox(width: 6),
              Text(
                art.mimeType,
                style: NoklyrTheme.monoStyle(context, fontSize: 9.5),
              ),
              if (widget.artifactsRepository != null) ...[
                const SizedBox(width: 6),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () async {
                    await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => ArtifactViewerView(
                          artifact: art,
                          repository: widget.artifactsRepository!,
                        ),
                      ),
                    );
                    await _load();
                  },
                  child: Text(
                    context.l10n.actionOpen,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10),
                  ),
                ),
              ],
            ],
          ],
        ),
        if (preview != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: cs.outline),
            ),
            child: preview,
          ),
        ] else if (art == null &&
            widget.artifactsRepository != null &&
            (_refName.isNotEmpty || _refId.isNotEmpty)) ...[
          const SizedBox(height: 4),
          Text(
            context.tr(
              'Artifact introuvable dans le Vault.',
              'Artifact not found in Vault.',
            ),
            style: NoklyrTheme.monoStyle(context, fontSize: 10),
          ),
        ],
        if (note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            note,
            style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
          ),
        ],
      ],
    );
  }
}

class _EmptyBody extends StatelessWidget {
  const _EmptyBody();

  @override
  Widget build(BuildContext context) {
    return Text(
      context.tr('Aucune donnée', 'No data'),
      style: NoklyrTheme.monoStyle(context, fontSize: 11),
    );
  }
}

Object? _firstScalar(Object? node, [int depth = 0]) {
  if (depth > 3 || node == null) return null;
  if (node is String || node is num || node is bool) {
    return _isBlankScalar(node) ? null : node;
  }
  if (node is Map) {
    for (final value in node.values) {
      final found = _firstScalar(value, depth + 1);
      if (found != null) return found;
    }
  } else if (node is Iterable) {
    for (final value in node) {
      final found = _firstScalar(value, depth + 1);
      if (found != null) return found;
    }
  }
  return null;
}

bool _isBlankScalar(Object? value) =>
    value == null || (value is String && value.trim().isEmpty);

String _scalarText(Object? value) {
  if (value == null) return '—';
  if (value is double) {
    if (value.isFinite &&
        value == value.truncateToDouble() &&
        value.abs() < 1e15) {
      return value.toInt().toString();
    }
    return value.toString();
  }
  final text = value.toString().trim();
  return text.isEmpty ? '—' : text;
}

String _cellText(Object? value) {
  if (value == null) return '—';
  if (value is Map || value is Iterable) return jsonEncode(value);
  return _scalarText(value);
}

List<({String label, double value})> _parsePoints(Object? raw) {
  final points = <({String label, double value})>[];
  if (raw is! List) return points;
  for (var i = 0; i < raw.length; i++) {
    final entry = raw[i];
    if (entry is num) {
      points.add((label: '$i', value: entry.toDouble()));
      continue;
    }
    if (entry is! Map) continue;
    final rawValue =
        entry['value'] ?? entry['y'] ?? entry['count'] ?? entry['total'];
    final value = rawValue is num
        ? rawValue.toDouble()
        : double.tryParse('${rawValue ?? ''}');
    if (value == null) continue;
    final rawLabel =
        entry['label'] ?? entry['x'] ?? entry['name'] ?? entry['date'];
    points.add((label: rawLabel?.toString() ?? '$i', value: value));
  }
  return points;
}

List<({String key, String value})> _parseEntries(Map<String, dynamic> data) {
  final entries = <({String key, String value})>[];
  final raw = data['entries'] ?? data['fields'];
  if (raw is List) {
    for (final entry in raw) {
      if (entry is! Map) continue;
      final rawKey =
          entry['key'] ?? entry['name'] ?? entry['label'] ?? entry['field'];
      if (rawKey == null || rawKey.toString().trim().isEmpty) continue;
      final rawValue =
          entry['value'] ?? entry['val'] ?? entry['text'] ?? entry['amount'];
      entries.add((key: rawKey.toString(), value: _cellText(rawValue)));
    }
    return entries;
  }
  if (raw is Map) {
    raw.forEach((key, value) {
      entries.add((key: key.toString(), value: _cellText(value)));
    });
    return entries;
  }
  for (final entry in data.entries) {
    if (entry.key == 'entries' || entry.key == 'fields') continue;
    if (entry.value is Map || entry.value is Iterable) continue;
    entries.add((key: entry.key, value: _cellText(entry.value)));
  }
  return entries;
}

List<String> _textLines(String raw) {
  final lines = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => line.trimRight())
      .toList();
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return lines;
}

String _hhmm(DateTime time) {
  final local = time.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
