import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/timeline_step_card.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_activity_card.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_timeline_grouper.dart';

final _base = DateTime(2026, 12, 6, 12, 0, 0);

AgentMessage _msg({
  required String id,
  required AgentMessageRole role,
  String content = '',
  String? toolName,
  String? toolCallId,
  String? toolTarget,
  String? toolInput,
  String? toolOutput,
  String? stepId,
  String? reasoningText,
  ApprovalStatus? approvalStatus,
  int seconds = 0,
}) {
  return AgentMessage(
    id: id,
    endpointId: 'ep',
    conversationId: 'c1',
    role: role,
    content: content,
    toolName: toolName,
    toolCallId: toolCallId,
    toolTarget: toolTarget,
    toolInput: toolInput,
    toolOutput: toolOutput,
    approvalStatus: approvalStatus,
    stepId: stepId,
    reasoningJson: reasoningText == null
        ? null
        : jsonEncode({'field': 'reasoning_content', 'text': reasoningText}),
    createdAt: _base.add(Duration(seconds: seconds)),
  );
}

/// Thinking + 3 tool calls (ok with diff, error, denied) + final answer.
List<AgentMessage> _toolTurnMessages({bool withNote = false}) => [
  _msg(
    id: 'think',
    role: AgentMessageRole.assistant,
    content: withNote ? 'Je vérifie le plan avant de continuer.' : '',
    reasoningText: 'Je dois écrire le plan puis déployer.',
    stepId: 's0',
    seconds: 1,
  ),
  _msg(
    id: 'call_ok',
    role: AgentMessageRole.tool,
    content: 'noklyr_write_file',
    toolName: 'noklyr_write_file',
    toolCallId: 'call_ok',
    toolTarget: '/notes/plan.md',
    toolInput: '{"path":"/notes/plan.md"}',
    toolOutput: 'fichier écrit (42 octets)',
    stepId: 's1',
    seconds: 2,
  ),
  _msg(
    id: 'call_err',
    role: AgentMessageRole.tool,
    content: 'noklyr_deploy',
    toolName: 'noklyr_deploy',
    toolCallId: 'call_err',
    toolTarget: 'vps-1',
    toolInput: '{"node":"vps-1"}',
    toolOutput: 'Connection refused (111)',
    stepId: 's2',
    seconds: 3,
  ),
  _msg(
    id: 'call_denied',
    role: AgentMessageRole.tool,
    content: 'noklyr_rm',
    toolName: 'noklyr_rm',
    toolCallId: 'call_denied',
    toolTarget: '/data',
    toolInput: '{"path":"/data"}',
    stepId: 's3',
    seconds: 4,
  ),
  _msg(
    id: 'final',
    role: AgentMessageRole.assistant,
    content: 'Plan écrit, déploiement refusé par le serveur.',
    stepId: 's4',
    seconds: 5,
  ),
];

Map<String, ToolExecutionMetadata> _metadata() => {
  'call_ok': const ToolExecutionMetadata(
    toolCallId: 'call_ok',
    toolName: 'noklyr_write_file',
    status: ToolExecutionStatus.ok,
    stepId: 's1',
    target: '/notes/plan.md',
    path: '/notes/plan.md',
    diff:
        '--- a/plan.md\n'
        '+++ b/plan.md\n'
        '@@ -1,2 +1,2 @@\n'
        '-ligne supprimée\n'
        '+ligne ajoutée\n'
        ' contexte inchangé',
    durationMs: 1240,
    truncated: true,
  ),
  'call_err': const ToolExecutionMetadata(
    toolCallId: 'call_err',
    toolName: 'noklyr_deploy',
    status: ToolExecutionStatus.error,
    stepId: 's2',
    target: 'vps-1',
    errorCode: 'E_CONN_REFUSED',
    errorMessage: 'Connexion refusée par le serveur',
    durationMs: 820,
  ),
  'call_denied': const ToolExecutionMetadata(
    toolCallId: 'call_denied',
    toolName: 'noklyr_rm',
    status: ToolExecutionStatus.denied,
    stepId: 's3',
    path: '/data',
    durationMs: 12,
  ),
};

AssistantTurnTimelineItem _turn({bool withNote = false}) {
  final items = TurnTimelineGrouper.group(_toolTurnMessages(withNote: withNote));
  return items.single as AssistantTurnTimelineItem;
}

Future<void> _pump(
  WidgetTester tester,
  AssistantTurnTimelineItem turn, {
  ToolExecutionResolver? resolver,
  Size? screen,
}) async {
  if (screen != null) {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: NoklyrTheme.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: TurnActivityView(
            turn: turn,
            assistantName: 'Noklyr',
            onApprovalDecision: (_, _) {},
            toolExecution: resolver,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('renders one independently collapsible card per step', (
    tester,
  ) async {
    final metadata = _metadata();
    await _pump(tester, _turn(), resolver: (id) => metadata[id]);

    // Thinking + 3 tool calls = 4 step cards.
    expect(find.byType(TimelineStepCard), findsNWidgets(4));
    expect(find.text('Réflexion'), findsOneWidget);
    expect(find.text('noklyr_write_file'), findsOneWidget);
    expect(find.text('noklyr_deploy'), findsOneWidget);
    expect(find.text('noklyr_rm'), findsOneWidget);

    // Everything starts collapsed: no content, only headers.
    expect(find.text('TRACE'), findsNothing);
    expect(find.text('+ligne ajoutée'), findsNothing);
    expect(find.text('E_CONN_REFUSED'), findsNothing);

    // Expanding one card reveals only that card's content.
    await tester.tap(find.text('noklyr_write_file'));
    await tester.pump();
    expect(find.text('+ligne ajoutée'), findsOneWidget);
    expect(find.text('DIFF'), findsOneWidget);
    expect(find.text('E_CONN_REFUSED'), findsNothing);
    expect(find.text('TRACE'), findsNothing);

    // A second card expands independently.
    await tester.tap(find.text('noklyr_deploy'));
    await tester.pump();
    expect(find.text('E_CONN_REFUSED'), findsOneWidget);
    expect(find.text('Connexion refusée par le serveur'), findsOneWidget);

    // Collapsing the first card leaves the second one open.
    await tester.tap(find.text('noklyr_write_file'));
    await tester.pump();
    expect(find.text('+ligne ajoutée'), findsNothing);
    expect(find.text('E_CONN_REFUSED'), findsOneWidget);
  });

  testWidgets('"Tout déplier" reveals every card, "Tout replier" closes them', (
    tester,
  ) async {
    final metadata = _metadata();
    await _pump(tester, _turn(), resolver: (id) => metadata[id]);

    expect(find.text('Tout déplier'), findsOneWidget);
    expect(find.text('Tout replier'), findsNothing);

    await tester.tap(find.text('Tout déplier'));
    await tester.pump();

    expect(find.text('TRACE'), findsOneWidget);
    expect(find.text('Je dois écrire le plan puis déployer.'), findsOneWidget);
    expect(find.text('+ligne ajoutée'), findsOneWidget);
    expect(find.text('-ligne supprimée'), findsOneWidget);
    expect(find.text('E_CONN_REFUSED'), findsOneWidget);
    expect(find.text('{"path":"/data"}'), findsOneWidget);
    expect(find.text('… sortie tronquée'), findsOneWidget);

    expect(find.text('Tout replier'), findsOneWidget);
    await tester.tap(find.text('Tout replier'));
    await tester.pump();

    expect(find.text('TRACE'), findsNothing);
    expect(find.text('+ligne ajoutée'), findsNothing);
    expect(find.text('E_CONN_REFUSED'), findsNothing);
    expect(find.text('{"path":"/data"}'), findsNothing);
    expect(find.text('Tout déplier'), findsOneWidget);
  });

  testWidgets('diff lines are rendered with distinct added/removed colours', (
    tester,
  ) async {
    final metadata = _metadata();
    await _pump(tester, _turn(), resolver: (id) => metadata[id]);

    await tester.tap(find.text('noklyr_write_file'));
    await tester.pump();

    final added = tester.widget<Text>(find.text('+ligne ajoutée'));
    final removed = tester.widget<Text>(find.text('-ligne supprimée'));
    final context = tester.element(find.byType(TimelineStepCard).first);
    final sem = NoklyrTheme.semantic(context);

    expect(added.style?.color, sem.success);
    expect(removed.style?.color, sem.danger);
    expect(added.style?.color, isNot(removed.style?.color));
  });

  testWidgets('lays out on a 360 dp screen without overflow', (tester) async {
    final metadata = _metadata();
    await _pump(
      tester,
      _turn(withNote: true),
      resolver: (id) => metadata[id],
      screen: const Size(1080, 2000),
    );

    await tester.tap(find.text('Tout déplier'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(TimelineStepCard), findsNWidgets(5));
  });

  testWidgets('turn without execution metadata still renders safe cards', (
    tester,
  ) async {
    final messages = [
      ..._toolTurnMessages(),
      _msg(
        id: 'appr',
        role: AgentMessageRole.approval,
        content: 'noklyr_rm /data',
        toolName: 'noklyr_rm',
        toolTarget: '/data',
        toolInput: '{"path":"/data","recursive":true}',
        approvalStatus: ApprovalStatus.approved,
        seconds: 6,
      ),
      _msg(
        id: 'final2',
        role: AgentMessageRole.assistant,
        content: 'Terminé.',
        stepId: 's5',
        seconds: 7,
      ),
    ];
    final turn =
        TurnTimelineGrouper.group(messages).single as AssistantTurnTimelineItem;

    // Map is empty after a restart: the resolver knows nothing.
    await _pump(tester, turn, resolver: (_) => null);

    // Thinking + 3 tools + decided approval (+ the inner note left by the
    // superseded assistant answer).
    expect(find.byType(TimelineStepCard), findsNWidgets(6));
    expect(find.text('APPROUVÉ'), findsOneWidget);

    await tester.tap(find.text('Tout déplier'));
    await tester.pump();

    // Message-carried data is shown…
    expect(find.text('{"path":"/data"}'), findsOneWidget);
    expect(find.text('{"path":"/data","recursive":true}'), findsOneWidget);
    expect(find.text('Connection refused (111)'), findsOneWidget);
    // …but nothing pretends to know a diff, a status or a duration.
    expect(find.text('DIFF'), findsNothing);
    expect(find.text('OK'), findsNothing);
    expect(find.text('ERREUR'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
