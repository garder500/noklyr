import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/project_approval_card.dart';

/// Carte d'approbation : badge de catégorie et « Toujours autoriser … » avec
/// une portée explicite (projet actif ou global).
void main() {
  AgentMessage approval() => AgentMessage(
    id: 'approval-1',
    endpointId: 'ep-1',
    conversationId: 'conv-1',
    role: AgentMessageRole.approval,
    content: 'Approve fs_write?',
    toolName: 'fs_write',
    toolInput: '{"path":"/notes.md"}',
    approvalId: 'live-1',
    approvalStatus: ApprovalStatus.pending,
    createdAt: DateTime(2026, 1, 2, 12),
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child,
  ) async {
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: child,
          ),
        ),
      ),
    );
  }

  testWidgets('affiche le badge Écriture et autorise sur le projet', (
    tester,
  ) async {
    var decided = <bool>[];
    var always = 0;
    await pump(
      tester,
      ProjectApprovalCard(
        message: approval(),
        category: ToolAccessCategory.write,
        projectName: 'Refonte Éclair',
        onDecide: decided.add,
        onAlwaysAllow: () async => always++,
      ),
    );

    expect(find.text('Écriture'), findsOneWidget);
    expect(
      find.text('Toujours autoriser Écriture sur ce projet'),
      findsOneWidget,
    );
    expect(find.text('Portée : projet Refonte Éclair'), findsOneWidget);

    await tester.tap(
      find.text('Toujours autoriser Écriture sur ce projet'),
    );
    await tester.pumpAndSettle();

    expect(always, 1);
    expect(decided, isEmpty);
  });

  testWidgets('sans projet actif, la portée devient globale', (tester) async {
    await pump(
      tester,
      ProjectApprovalCard(
        message: approval(),
        category: ToolAccessCategory.exec,
        onDecide: (_) {},
        onAlwaysAllow: () async {},
      ),
    );

    expect(find.text('Exécution'), findsOneWidget);
    expect(
      find.text('Toujours autoriser Exécution (global)'),
      findsOneWidget,
    );
  });

  testWidgets('le bouton Autoriser tranche l\'approbation', (tester) async {
    final decided = <bool>[];
    await pump(
      tester,
      ProjectApprovalCard(
        message: approval(),
        category: ToolAccessCategory.read,
        projectName: 'Alpha',
        onDecide: decided.add,
        onAlwaysAllow: () async {},
      ),
    );

    expect(find.text('Lecture'), findsOneWidget);
    await tester.tap(find.text('Autoriser'));
    await tester.pump();

    expect(decided, [true]);
  });
}
