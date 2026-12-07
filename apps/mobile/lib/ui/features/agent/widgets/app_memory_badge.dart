import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Live app memory (model included) vs free device RAM, polled every 2 s.
/// Green / orange / red reflect the risk of being killed by Android (LMKD).
class AppMemoryBadge extends StatefulWidget {
  const AppMemoryBadge({super.key});

  @override
  State<AppMemoryBadge> createState() => _AppMemoryBadgeState();
}

class _AppMemoryBadgeState extends State<AppMemoryBadge> {
  static const _ch = MethodChannel('com.noklyr.app/local_llm');
  Timer? _timer;
  Map<String, dynamic>? _info;
  double _peakPss = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.isAndroid) return;
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_busy) return;
    _busy = true;
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('memoryInfo');
      if (!mounted || r == null || r['error'] != null) return;
      final pss = (r['appPssMb'] as num?)?.toDouble() ?? 0;
      setState(() {
        _info = r;
        if (pss > _peakPss) _peakPss = pss;
      });
    } catch (_) {
      // Native side unavailable: keep last value.
    } finally {
      _busy = false;
    }
  }

  double _d(String k) => (_info?[k] as num?)?.toDouble() ?? 0;

  static String _fmt(double mb) =>
      mb >= 1024 ? '${(mb / 1024).toStringAsFixed(2)}G' : '${mb.round()}M';

  /// 0 = ok, 1 = watch, 2 = danger.
  int get _risk {
    final avail = _d('deviceAvailMb');
    final threshold = _d('lowMemoryThresholdMb');
    if (_info?['lowMemory'] == true || avail < threshold + 300) return 2;
    if (avail < threshold + 1000) return 1;
    return 0;
  }

  void _showDetails() {
    final i = _info;
    if (i == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final style = NoklyrTheme.monoStyle(ctx, fontSize: 12);
        Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(child: Text(k, style: style)),
              Text(v, style: style),
            ],
          ),
        );
        return AlertDialog(
          title: Text(ctx.tr('Mémoire de l’app', 'App memory')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row(ctx.tr('Total app (PSS)', 'App total (PSS)'), _fmt(_d('appPssMb'))),
              row(ctx.tr('Pic sur la session', 'Peak this session'), _fmt(_peakPss)),
              row(ctx.tr('Mémoire privée (app)', 'App private dirty'), _fmt(_d('appPrivateDirtyMb'))),
              row(ctx.tr('Tas natif (C++)', 'Native heap'), _fmt(_d('nativeHeapMb'))),
              row(ctx.tr('Tas Java', 'Java heap'), _fmt(_d('javaHeapMb'))),
              const Divider(),
              row(
                ctx.tr('Modèle chargé', 'Model loaded'),
                i['modelLoaded'] == true ? ctx.tr('oui', 'yes') : ctx.tr('non', 'no'),
              ),
              if (i['modelFile'] != null)
                row(i['modelFile'].toString(), _fmt(_d('modelFileMb'))),
              const Divider(),
              row(ctx.tr('RAM libre appareil', 'Device free'), _fmt(_d('deviceAvailMb'))),
              row(ctx.tr('RAM totale appareil', 'Device total'), _fmt(_d('deviceTotalMb'))),
              row(ctx.tr('Seuil mémoire faible', 'Low-memory threshold'), _fmt(_d('lowMemoryThresholdMb'))),
              row(
                ctx.tr('Mémoire faible Android', 'Android low memory'),
                i['lowMemory'] == true ? ctx.tr('OUI', 'YES') : ctx.tr('non', 'no'),
              ),
              const SizedBox(height: 8),
              Text(
                ctx.tr(
                  'PSS mesure les pages du modèle réellement en RAM (les poids sont mappés sur fichier, donc souvent sous la taille du fichier). Android tue les apps quand la RAM libre approche le seuil.',
                  'PSS counts the model pages actually in RAM (weights are '
                      'memory-mapped, so it can stay below the file size). Android '
                      'starts killing apps when free RAM nears the threshold.',
                ),
                style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_info == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final color = switch (_risk) {
      2 => cs.error,
      1 => Colors.orange,
      _ => cs.onSurfaceVariant,
    };
    return InkWell(
      onTap: _showDetails,
      child: Text(
        '${context.tr('RAM', 'RAM')} app:${_fmt(_d('appPssMb'))} · '
        '${context.tr('pic', 'peak')}:${_fmt(_peakPss)} · '
        '${context.tr('libre', 'free')}:${_fmt(_d('deviceAvailMb'))}'
        '${_info?['modelLoaded'] == true ? context.tr(' · modèle', ' · model') : ''}',
        style: NoklyrTheme.monoStyle(
          context,
          fontSize: 10,
        ).copyWith(color: color),
      ),
    );
  }
}
