import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/widgets/node_metrics_dashboard.dart';

void main() {
  group('SSH Telemetry Parser & Visual Charts Dashboard', () {
    test('parseMetricsOutput extracts 1m/5m/15m load, /proc/stat CPU%, RAM cache, and Swap', () {
      const raw = '''
---UPTIME---
up 6 days, 21 hours, 14 minutes
---LOAD---
0.75 0.62 0.48
---CPU---
4
1000 0 200 8700 100 0 0
1050 0 210 8940 100 0 0
---RAM---
5120 11674 2048
---SWAP---
512 2048
---DISK---
27% 26G 96G
''';

      final metrics = SshService.parseMetricsOutput(raw);
      expect(metrics.uptime, '6 days, 21 hours, 14 minutes');
      expect(metrics.loadAvg, '0.75');
      expect(metrics.load1m, closeTo(0.75, 0.001));
      expect(metrics.load5m, closeTo(0.62, 0.001));
      expect(metrics.load15m, closeTo(0.48, 0.001));
      expect(metrics.cpuCores, 4);
      // delta total = (1050+210+8940+100) - (1000+200+8700+100) = 10300 - 10000 = 300
      // delta idle = (8940+100) - (8700+100) = 240 -> active = 60/300 = 20%
      expect(metrics.cpuUsedPercent, 20);
      expect(metrics.effectiveCpuPercent, 20);
      expect(metrics.ramUsedMb, 5120);
      expect(metrics.ramTotalMb, 11674);
      expect(metrics.ramCachedMb, 2048);
      expect(metrics.swapUsedMb, 512);
      expect(metrics.swapTotalMb, 2048);
      expect(metrics.swapUsedPercent, 25);
      expect(metrics.diskUsedPercent, 27);
      expect(metrics.diskSummary, '26G / 96G');
    });

    test('effectiveCpuPercent falls back to 1m load/cores when /proc/stat unavailable', () {
      final metrics = NodeMetrics(
        uptime: '2 days',
        loadAvg: '1.50',
        load1m: 1.50,
        cpuCores: 2,
        ramUsedMb: 1024,
        ramTotalMb: 4096,
        diskUsedPercent: 40,
        diskSummary: '16G / 40G',
        fetchedAt: DateTime(2026),
      );
      expect(metrics.effectiveCpuPercent, 75);
    });

    testWidgets('NodeMetricsDashboard renders cleanly on 360px phone across empty, single, and live states (Dark & Light)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var liveToggles = 0;

      // 1. Empty state (Dark)
      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: NodeMetricsDashboard(
                latest: null,
                history: const [],
                isProbing: false,
                isLive: false,
                error: null,
                onProbe: () {},
                onToggleLive: () => liveToggles++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MÉTRIQUES (SSH SANS AGENT)'), findsOneWidget);
      expect(find.text('Démarrer le live'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(6));

      await tester.tap(find.text('Démarrer le live'));
      expect(liveToggles, 1);

      // 2. Single probe (Light mode)
      final s1 = NodeMetrics(
        uptime: '6 days, 21 hours, 14 minutes',
        loadAvg: '0.75',
        load1m: 0.75,
        load5m: 0.62,
        load15m: 0.48,
        cpuCores: 4,
        cpuUsedPercent: 34,
        ramUsedMb: 5120,
        ramTotalMb: 11674,
        ramCachedMb: 2048,
        swapUsedMb: 256,
        swapTotalMb: 2048,
        diskUsedPercent: 27,
        diskSummary: '26G / 96G',
        fetchedAt: DateTime(2026, 12, 4, 23, 37, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: NodeMetricsDashboard(
                latest: s1,
                history: [s1],
                isProbing: false,
                isLive: true,
                error: null,
                onProbe: () {},
                onToggleLive: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Live 5s'), findsOneWidget);
      expect(find.text('34%'), findsOneWidget);
      expect(find.text('44%'), findsOneWidget);
      expect(find.text('27%'), findsOneWidget);
      expect(find.text('CHARGE MOYENNE'), findsOneWidget);
      expect(find.text('HISTORIQUE LIVE'), findsNothing);
      expect(
        find.text('Disponibilité : 6 days, 21 hours, 14 minutes'),
        findsOneWidget,
      );
      expect(find.text('4 vCPU'), findsOneWidget);

      // 3. Multi-sample live history (Dark mode) -> shows sparkline + point count
      final s2 = NodeMetrics(
        uptime: '6 days, 21 hours, 14 minutes',
        loadAvg: '1.12',
        load1m: 1.12,
        load5m: 0.70,
        load15m: 0.50,
        cpuCores: 4,
        cpuUsedPercent: 52,
        ramUsedMb: 5600,
        ramTotalMb: 11674,
        ramCachedMb: 2048,
        swapUsedMb: 256,
        swapTotalMb: 2048,
        diskUsedPercent: 27,
        diskSummary: '26G / 96G',
        fetchedAt: DateTime(2026, 12, 4, 23, 37, 15),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: NodeMetricsDashboard(
                latest: s2,
                history: [s1, s2],
                isProbing: false,
                isLive: true,
                error: null,
                onProbe: () {},
                onToggleLive: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('HISTORIQUE LIVE'), findsOneWidget);
      expect(find.text('2 pts'), findsOneWidget);
      expect(find.text('52%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
