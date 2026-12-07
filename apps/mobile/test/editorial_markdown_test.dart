import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/editorial_markdown.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      theme: NoklyrTheme.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: child,
        ),
      ),
    );
  }

  List<TextSpan> collectTextSpans(WidgetTester tester) {
    final out = <TextSpan>[];
    void walk(InlineSpan span) {
      if (span is TextSpan) {
        out.add(span);
        for (final c in span.children ?? const <InlineSpan>[]) {
          walk(c);
        }
      }
    }

    for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
      walk(rt.text);
    }
    return out;
  }

  testWidgets(
    'renders GFM headings, formatting, lists, task items, quotes, and rules',
    (tester) async {
      const md = '''
# System Status
## Summary
Normal text with **bold**, *italic*, ~~deprecated~~, and `ssh_exec`.

> Server load is nominal.

---

- Parent item
  - Nested child
- [x] Database migrated
- [ ] Verify S24 build

1. First step
2. Second step
''';

      await tester.pumpWidget(wrap(const EditorialMarkdown(text: md)));

      final texts = collectTextSpans(tester)
          .map((s) => s.text ?? '')
          .join('');
      expect(texts, contains('System Status'));
      expect(texts, contains('Summary'));
      expect(texts, contains('bold'));
      expect(texts, contains('italic'));
      expect(texts, contains('deprecated'));
      expect(texts, contains('ssh_exec'));
      expect(texts, contains('Server load is nominal.'));
      expect(texts, contains('Parent item'));
      expect(texts, contains('Nested child'));
      expect(texts, contains('Database migrated'));
      expect(texts, contains('Verify S24 build'));
      expect(find.byIcon(Icons.check_box_outlined), findsOneWidget);
      expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
      expect(find.byType(Divider), findsOneWidget);
    },
  );

  testWidgets(
    'renders aligned & wide GFM tables with <br> without overflowing 360px viewport',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const md = '''
| Service | State | CPU | Memory | Uptime | Notes |
| :--- | :---: | ---: | ---: | --- | --- |
| `manager` | **UP** | 12% | 420 MB | 14d | line1<br>line2 |
| `worker` | *IDLE* | 1% | 128 MB | 14d | ok<br/>ready |
''';

      await tester.pumpWidget(wrap(const EditorialMarkdown(text: md)));
      expect(tester.takeException(), isNull);
      expect(find.byType(Table), findsOneWidget);

      final texts = collectTextSpans(tester)
          .map((s) => s.text ?? '')
          .join('');
      expect(texts, contains('Service'));
      expect(texts, contains('manager'));
      expect(texts, contains('line1\nline2'));
      expect(texts, contains('ok\nready'));
    },
  );

  testWidgets(
    'fits 2-column GFM tables within 360px viewport without right clipping',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const md = '''
| Chemin réseau | Résultat |
|---|---|
| `sandbox_exec js` → `fetch()` | ❌ `Failed to fetch` (même sur example.com) — CSP du WebView local bloque toute sortie réseau |
| **SSH node → `curl`** | ✅ OK (c'est mon seul egress) |
''';

      await tester.pumpWidget(wrap(const EditorialMarkdown(text: md)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Table), findsOneWidget);
      // 2-column table fits directly inside width without needing horizontal scroll.
      final hScrolls = tester
          .widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .where((s) => s.scrollDirection == Axis.horizontal);
      expect(hScrolls, isEmpty);
      final tableBox = tester.getSize(find.byType(Table));
      expect(tableBox.width, lessThanOrEqualTo(336));
    },
  );

  testWidgets(
    'renders closed and unclosed code fences without escaping < > &',
    (tester) async {
      const closedAndUnclosed = '''
```html
<script>const ok = a < b && b > 0;</script>
```

```js
console.log("streaming & unclosed");
''';

      await tester.pumpWidget(
        wrap(const EditorialMarkdown(text: closedAndUnclosed)),
      );

      final allText = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .join('\n');
      expect(allText, contains('<script>const ok = a < b && b > 0;</script>'));
      expect(allText, isNot(contains('&lt;')));
      expect(allText, isNot(contains('&amp;')));
      expect(allText, contains('console.log("streaming & unclosed");'));
    },
  );

  testWidgets('invokes onTapLink with exact href and disposes cleanly', (
    tester,
  ) async {
    String? tapped;
    await tester.pumpWidget(
      wrap(
        EditorialMarkdown(
          text: 'Check [**Noklyr Docs**](https://noklyr.local/docs) now.',
          onTapLink: (url) => tapped = url,
        ),
      ),
    );

    final linkSpan = collectTextSpans(tester).firstWhere(
      (s) => s.text == 'Noklyr Docs' && s.recognizer != null,
    );
    (linkSpan.recognizer! as TapGestureRecognizer).onTap?.call();
    expect(tapped, 'https://noklyr.local/docs');

    await tester.pumpWidget(wrap(const SizedBox.shrink()));
    expect(tester.takeException(), isNull);
  });
}
