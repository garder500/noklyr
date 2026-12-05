import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/ui/core/widgets/guarded_action.dart';

void main() {
  testWidgets('runGuarded surfaces the failure in a SnackBar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => runGuarded(
                context,
                () async => throw StateError('boom'),
                errorPrefix: 'Import impossible',
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining('Import impossible'), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
  });

  testWidgets('runGuarded stays silent when the action succeeds',
      (tester) async {
    var ran = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => runGuarded(context, () async {
                ran = true;
              }),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(ran, isTrue);
    expect(find.byType(SnackBar), findsNothing);
  });
}
