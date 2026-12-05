import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Dragging a sheet down used to red-screen the app with
/// `Failed assertion: '_dependents.isEmpty': is not true`.
/// An InheritedElement (Theme/MediaQuery) was deactivated before its dependents
/// — which happens when the sheet is dismissed mid-drag while a TextField inside
/// it still holds focus and the keyboard is closing.
void main() {
  testWidgets('dragging a sheet with a focused field does not assert', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: TextButton(
                onPressed: () => showNoklyrSheet<void>(
                  context: ctx,
                  builder: (_) => const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(autofocus: true, decoration: InputDecoration(labelText: 'Nom')),
                      SizedBox(height: 200, child: Text('contenu')),
                    ],
                  ),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    // Keyboard is up while the user starts dragging the sheet away.
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Drag the sheet down past the dismiss threshold, then let it settle while
    // the keyboard is still closing.
    await tester.drag(find.byType(TextField), const Offset(0, 500));
    await tester.pump(const Duration(milliseconds: 50));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
