import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Real crash seen on device when collapsing the "Contexte" sheet:
///
/// ```dart
/// final ctrl = TextEditingController(...);
/// try { await showNoklyrSheet(...); } finally { ctrl.dispose(); }
/// ```
///
/// `showModalBottomSheet`'s future completes at POP time, so `finally` disposed
/// the controllers while the sheet's TextFields were still built during the exit
/// animation → `Failed assertion: '_dependents.isEmpty': is not true` (red
/// screen). `showNoklyrSheet` now waits for `route.completed`.
void main() {
  testWidgets('a controller disposed right after pop survives the exit animation',
      (tester) async {
    final ctrl = TextEditingController(text: '64000');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: TextButton(
                onPressed: () async {
                  try {
                    await showNoklyrSheet<void>(
                      context: ctx,
                      builder: (sheetCtx) => Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: ctrl,
                              autofocus: true,
                              decoration: const InputDecoration(
                                labelText: 'Fenêtre de contexte',
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                              child: const Text('Fermer'),
                            ),
                          ],
                        ),
                      ),
                    );
                  } finally {
                    // Mirrors _showContextSheet: dispose as soon as the await
                    // returns, with no frame to spare.
                    ctrl.dispose();
                  }
                },
                child: const Text('Contexte'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Contexte'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    // The user dismisses the sheet (here: the close button; on device: a drag).
    await tester.tap(find.text('Fermer'));
    await tester.pump(); // future completes, finally disposes the controller
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 400)); // exit animation

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNothing);
  });
}
