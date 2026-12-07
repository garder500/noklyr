import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Full GitHub Flavored Markdown renderer styled for Noklyr's monochrome theme.
///
/// Renders headings, paragraphs, emphasis/bold/strikethrough, inline code, links,
/// fenced/indented code blocks with copy button, GFM tables with horizontal
/// scroll, ordered/unordered/nested/task lists, blockquotes, and dividers.
class EditorialMarkdown extends StatefulWidget {
  const EditorialMarkdown({
    super.key,
    required this.text,
    this.baseFontSize = 14,
    this.textColor,
    this.onTapLink,
  });

  final String text;
  final double baseFontSize;
  final Color? textColor;
  final void Function(String url)? onTapLink;

  @override
  State<EditorialMarkdown> createState() => _EditorialMarkdownState();
}

class _EditorialMarkdownState extends State<EditorialMarkdown> {
  static final _doc = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  static final _brPattern = RegExp(r'<br\s*/?>', caseSensitive: false);

  static const _blockTags = {
    'p',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'pre',
    'ul',
    'ol',
    'blockquote',
    'table',
    'hr',
    'div',
    'section',
  };

  late String _parsedText;
  late List<md.Node> _nodes;
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(covariant EditorialMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != _parsedText || widget.text != _parsedText) {
      _parse();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _parse() {
    _parsedText = widget.text;
    _nodes = _parsedText.trim().isEmpty ? const [] : _doc.parse(_parsedText);
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  void _handleLinkTap(BuildContext context, String href) {
    final cb = widget.onTapLink;
    if (cb != null) {
      cb(href);
      return;
    }
    Clipboard.setData(ClipboardData(text: href));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          context.tr('Lien copié : $href', 'Copied link: $href'),
        ),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    if (_nodes.isEmpty) {
      return const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;
    final defaultColor = widget.textColor ?? cs.onSurface;
    final bodyStyle =
        (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
          color: defaultColor,
          fontSize: widget.baseFontSize,
          height: 1.5,
        );

    return SelectionArea(
      child: _buildMixedNodes(
        context,
        _nodes,
        baseStyle: bodyStyle,
        cs: cs,
        listDepth: 0,
      ),
    );
  }

  Widget _buildMixedNodes(
    BuildContext context,
    List<md.Node> nodes, {
    required TextStyle baseStyle,
    required ColorScheme cs,
    required int listDepth,
  }) {
    final blocks = <Widget>[];
    final inlineBuf = <md.Node>[];

    void flushInline() {
      if (inlineBuf.isEmpty) return;
      final spans = _buildInlineSpans(
        context,
        inlineBuf,
        baseStyle: baseStyle,
        cs: cs,
      );
      inlineBuf.clear();
      if (_hasVisibleInlineContent(spans)) {
        blocks.add(Text.rich(TextSpan(style: baseStyle, children: spans)));
      }
    }

    for (final node in nodes) {
      if (node is md.Element && _blockTags.contains(node.tag)) {
        flushInline();
        blocks.add(
          _buildBlockElement(
            context,
            node,
            baseStyle: baseStyle,
            cs: cs,
            listDepth: listDepth,
          ),
        );
      } else {
        inlineBuf.add(node);
      }
    }
    flushInline();

    final visibleBlocks = blocks.where((w) => w is! SizedBox).toList();
    if (visibleBlocks.isEmpty) return const SizedBox.shrink();
    if (visibleBlocks.length == 1) return visibleBlocks.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < visibleBlocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          visibleBlocks[i],
        ],
      ],
    );
  }

  bool _hasVisibleInlineContent(List<InlineSpan> spans) {
    for (final span in spans) {
      if (span is WidgetSpan) return true;
      if (span is TextSpan) {
        if ((span.text ?? '').trim().isNotEmpty) return true;
        if (span.children != null && _hasVisibleInlineContent(span.children!)) {
          return true;
        }
      }
    }
    return false;
  }

  Widget _buildBlockElement(
    BuildContext context,
    md.Element el, {
    required TextStyle baseStyle,
    required ColorScheme cs,
    required int listDepth,
  }) {
    switch (el.tag) {
      case 'p':
        final spans = _buildInlineSpans(
          context,
          el.children ?? const [],
          baseStyle: baseStyle,
          cs: cs,
        );
        if (!_hasVisibleInlineContent(spans)) {
          return const SizedBox.shrink();
        }
        return Text.rich(TextSpan(style: baseStyle, children: spans));

      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return _buildHeading(context, el, baseStyle: baseStyle, cs: cs);

      case 'pre':
        return _buildCodeBlock(context, el, cs: cs);

      case 'ul':
      case 'ol':
        return _buildList(
          context,
          el,
          baseStyle: baseStyle,
          cs: cs,
          listDepth: listDepth,
        );

      case 'blockquote':
        return _buildBlockquote(
          context,
          el,
          baseStyle: baseStyle,
          cs: cs,
          listDepth: listDepth,
        );

      case 'table':
        return _buildTable(context, el, baseStyle: baseStyle, cs: cs);

      case 'hr':
        return Divider(height: 16, thickness: 1, color: cs.outline);

      default:
        final children = el.children ?? const [];
        if (children.isEmpty) return const SizedBox.shrink();
        return _buildMixedNodes(
          context,
          children,
          baseStyle: baseStyle,
          cs: cs,
          listDepth: listDepth,
        );
    }
  }

  Widget _buildHeading(
    BuildContext context,
    md.Element el, {
    required TextStyle baseStyle,
    required ColorScheme cs,
  }) {
    final (double size, FontWeight weight, Color color, bool underline) =
        switch (el.tag) {
          'h1' => (19.0, FontWeight.w700, baseStyle.color ?? cs.onSurface, true),
          'h2' => (
            16.5,
            FontWeight.w700,
            baseStyle.color ?? cs.onSurface,
            true,
          ),
          'h3' => (
            15.0,
            FontWeight.w600,
            baseStyle.color ?? cs.onSurface,
            false,
          ),
          'h4' => (
            14.0,
            FontWeight.w600,
            baseStyle.color ?? cs.onSurface,
            false,
          ),
          _ => (13.0, FontWeight.w600, cs.onSurfaceVariant, false),
        };

    final headingStyle = baseStyle.copyWith(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.35,
    );
    final spans = _buildInlineSpans(
      context,
      el.children ?? const [],
      baseStyle: headingStyle,
      cs: cs,
    );

    final textWidget = Text.rich(
      TextSpan(style: headingStyle, children: spans),
    );
    if (!underline) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: textWidget,
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outline, width: 0.9)),
      ),
      child: textWidget,
    );
  }

  Widget _buildCodeBlock(
    BuildContext context,
    md.Element el, {
    required ColorScheme cs,
  }) {
    md.Element? codeEl;
    for (final child in el.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'code') {
        codeEl = child;
        break;
      }
    }

    var rawCode = (codeEl ?? el).textContent;
    if (rawCode.endsWith('\n')) {
      rawCode = rawCode.substring(0, rawCode.length - 1);
    }

    String? language;
    final classAttr = codeEl?.attributes['class'];
    if (classAttr != null && classAttr.trim().isNotEmpty) {
      for (final token in classAttr.trim().split(RegExp(r'\s+'))) {
        if (token.startsWith('language-') && token.length > 9) {
          language = token.substring(9);
          break;
        }
      }
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: cs.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionContainer.disabled(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: cs.outline)),
              ),
              child: Row(
                children: [
                  Text(
                    (language ?? 'code').toUpperCase(),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: rawCode));
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        SnackBar(
                          content: Text(
                            context.tr(
                              'Copié dans le presse-papiers',
                              'Copied to clipboard',
                            ),
                          ),
                          duration: const Duration(milliseconds: 1200),
                        ),
                      );
                    },
                    child: Icon(
                      Icons.copy_outlined,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(10),
            child: Text(
              rawCode,
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 11.5,
              ).copyWith(color: cs.onSurface, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlockquote(
    BuildContext context,
    md.Element el, {
    required TextStyle baseStyle,
    required ColorScheme cs,
    required int listDepth,
  }) {
    final quoteStyle = baseStyle.copyWith(color: cs.onSurfaceVariant);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border(
          left: BorderSide(
            color: cs.onSurfaceVariant.withValues(alpha: 0.45),
            width: 3,
          ),
        ),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
      ),
      child: _buildMixedNodes(
        context,
        el.children ?? const [],
        baseStyle: quoteStyle,
        cs: cs,
        listDepth: listDepth,
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    md.Element el, {
    required TextStyle baseStyle,
    required ColorScheme cs,
    required int listDepth,
  }) {
    final isOrdered = el.tag == 'ol';
    final start = int.tryParse(el.attributes['start'] ?? '') ?? 1;
    final items = (el.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((c) => c.tag == 'li')
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();

    const bullets = ['•', '◦', '▪'];

    return Padding(
      padding: EdgeInsets.only(left: listDepth > 0 ? 14 : 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            _buildListItem(
              context,
              items[i],
              isOrdered: isOrdered,
              indexNumber: start + i,
              bulletGlyph: bullets[listDepth % bullets.length],
              baseStyle: baseStyle,
              cs: cs,
              listDepth: listDepth,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildListItem(
    BuildContext context,
    md.Element li, {
    required bool isOrdered,
    required int indexNumber,
    required String bulletGlyph,
    required TextStyle baseStyle,
    required ColorScheme cs,
    required int listDepth,
  }) {
    final extracted = _extractTaskCheckbox(li.children ?? const []);
    final Widget marker;
    if (extracted.hasCheckbox) {
      marker = SelectionContainer.disabled(
        child: Padding(
          padding: const EdgeInsets.only(top: 2, right: 6),
          child: Icon(
            extracted.checked
                ? Icons.check_box_outlined
                : Icons.check_box_outline_blank,
            size: 16,
            color: extracted.checked ? cs.onSurface : cs.onSurfaceVariant,
          ),
        ),
      );
    } else if (isOrdered) {
      marker = SelectionContainer.disabled(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 20),
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              '$indexNumber.',
              style: baseStyle.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    } else {
      marker = SelectionContainer.disabled(
        child: SizedBox(
          width: 14,
          child: Text(
            bulletGlyph,
            style: baseStyle.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        marker,
        Expanded(
          child: _buildMixedNodes(
            context,
            extracted.remainingNodes,
            baseStyle: baseStyle,
            cs: cs,
            listDepth: listDepth + 1,
          ),
        ),
      ],
    );
  }

  ({bool hasCheckbox, bool checked, List<md.Node> remainingNodes})
  _extractTaskCheckbox(List<md.Node> nodes) {
    if (nodes.isEmpty) {
      return (hasCheckbox: false, checked: false, remainingNodes: nodes);
    }

    List<md.Node> stripLeadingSpace(List<md.Node> rest) {
      if (rest.isEmpty) return rest;
      final first = rest.first;
      if (first is md.Text && first.text.startsWith(' ')) {
        return [md.Text(first.text.substring(1)), ...rest.skip(1)];
      }
      return rest;
    }

    bool isCheckbox(md.Node node) =>
        node is md.Element &&
        node.tag == 'input' &&
        node.attributes['type'] == 'checkbox';

    final first = nodes.first;
    if (isCheckbox(first)) {
      final checkbox = first as md.Element;
      final checked =
          checkbox.attributes['checked'] == 'true' ||
          checkbox.attributes.containsKey('checked');
      return (
        hasCheckbox: true,
        checked: checked,
        remainingNodes: stripLeadingSpace(nodes.skip(1).toList()),
      );
    }

    if (first is md.Element &&
        first.tag == 'p' &&
        (first.children?.isNotEmpty ?? false) &&
        isCheckbox(first.children!.first)) {
      final checkbox = first.children!.first as md.Element;
      final checked =
          checkbox.attributes['checked'] == 'true' ||
          checkbox.attributes.containsKey('checked');
      final cleanedP = md.Element(
        'p',
        stripLeadingSpace(first.children!.skip(1).toList()),
      );
      return (
        hasCheckbox: true,
        checked: checked,
        remainingNodes: [cleanedP, ...nodes.skip(1)],
      );
    }

    return (hasCheckbox: false, checked: false, remainingNodes: nodes);
  }

  Widget _buildTable(
    BuildContext context,
    md.Element table, {
    required TextStyle baseStyle,
    required ColorScheme cs,
  }) {
    final headerRows = <List<md.Element>>[];
    final bodyRows = <List<md.Element>>[];

    List<md.Element> cellsOfRow(md.Element tr) => (tr.children ?? const [])
        .whereType<md.Element>()
        .where((c) => c.tag == 'th' || c.tag == 'td')
        .toList();

    for (final section in (table.children ?? const []).whereType<md.Element>()) {
      if (section.tag == 'thead') {
        for (final tr
            in (section.children ?? const []).whereType<md.Element>()) {
          if (tr.tag == 'tr') headerRows.add(cellsOfRow(tr));
        }
      } else if (section.tag == 'tbody') {
        for (final tr
            in (section.children ?? const []).whereType<md.Element>()) {
          if (tr.tag == 'tr') bodyRows.add(cellsOfRow(tr));
        }
      } else if (section.tag == 'tr') {
        bodyRows.add(cellsOfRow(section));
      }
    }

    var colCount = 0;
    for (final row in headerRows) {
      if (row.length > colCount) colCount = row.length;
    }
    for (final row in bodyRows) {
      if (row.length > colCount) colCount = row.length;
    }
    if (colCount == 0) return const SizedBox.shrink();

    final cellFontSize = (widget.baseFontSize - 1).clamp(11.0, 15.0);
    final cellBaseStyle = baseStyle.copyWith(
      fontSize: cellFontSize,
      height: 1.4,
    );

    Widget buildCell(
      md.Element? cell, {
      required bool isHeader,
      required bool constrainWidth,
    }) {
      if (cell == null) {
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: SizedBox.shrink(),
        );
      }
      final alignAttr = cell.attributes['align'];
      final textAlign = switch (alignAttr) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        _ => TextAlign.left,
      };
      final style = cellBaseStyle.copyWith(
        fontWeight: isHeader ? FontWeight.w600 : FontWeight.w400,
      );
      final spans = _buildInlineSpans(
        context,
        cell.children ?? const [],
        baseStyle: style,
        cs: cs,
      );
      final child = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Text.rich(
          TextSpan(style: style, children: spans),
          textAlign: textAlign,
        ),
      );
      if (!constrainWidth) return child;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: child,
      );
    }

    List<TableRow> buildTableRows({required bool constrainWidth}) => <TableRow>[
      for (final row in headerRows)
        TableRow(
          decoration: BoxDecoration(color: cs.surfaceContainerHighest),
          children: [
            for (var c = 0; c < colCount; c++)
              buildCell(
                c < row.length ? row[c] : null,
                isHeader: true,
                constrainWidth: constrainWidth,
              ),
          ],
        ),
      for (var r = 0; r < bodyRows.length; r++)
        TableRow(
          decoration: r.isOdd
              ? BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                )
              : null,
          children: [
            for (var c = 0; c < colCount; c++)
              buildCell(
                c < bodyRows[r].length ? bodyRows[r][c] : null,
                isHeader: false,
                constrainWidth: constrainWidth,
              ),
          ],
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitToWidth =
            colCount <= 3 &&
            constraints.hasBoundedWidth &&
            constraints.maxWidth >= 180;
        if (fitToWidth) {
          final colCharLengths = List.generate(colCount, (_) => <int>[]);
          for (final row in [...headerRows, ...bodyRows]) {
            for (var c = 0; c < colCount; c++) {
              final len = c < row.length ? row[c].textContent.trim().length : 0;
              colCharLengths[c].add(len);
            }
          }
          final columnWidths = <int, TableColumnWidth>{};
          for (var c = 0; c < colCount; c++) {
            final lens = colCharLengths[c]..sort();
            final median = lens.isEmpty ? 12 : lens[lens.length ~/ 2];
            final weight = (median.clamp(6, 42) / 16.0).clamp(1.0, 2.4);
            columnWidths[c] = FlexColumnWidth(weight);
          }
          return Container(
            width: constraints.maxWidth,
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: cs.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Table(
              columnWidths: columnWidths,
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              border: TableBorder.symmetric(
                inside: BorderSide(color: cs.outline, width: 0.8),
              ),
              children: buildTableRows(constrainWidth: false),
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: _HorizontalScrollTable(
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              border: TableBorder.symmetric(
                inside: BorderSide(color: cs.outline, width: 0.8),
              ),
              children: buildTableRows(constrainWidth: true),
            ),
          ),
        );
      },
    );
  }

  List<InlineSpan> _buildInlineSpans(
    BuildContext context,
    List<md.Node> nodes, {
    required TextStyle baseStyle,
    required ColorScheme cs,
    TapGestureRecognizer? linkRecognizer,
  }) {
    final spans = <InlineSpan>[];

    for (final node in nodes) {
      if (node is md.Text) {
        final normalized = node.text.replaceAll(_brPattern, '\n');
        spans.add(
          TextSpan(
            text: normalized,
            style: baseStyle,
            recognizer: linkRecognizer,
          ),
        );
        continue;
      }

      if (node is! md.Element) {
        final raw = node.textContent;
        if (raw.isNotEmpty) {
          spans.add(
            TextSpan(
              text: raw,
              style: baseStyle,
              recognizer: linkRecognizer,
            ),
          );
        }
        continue;
      }

      switch (node.tag) {
        case 'br':
          spans.add(TextSpan(text: '\n', style: baseStyle));

        case 'strong':
        case 'b':
          spans.addAll(
            _buildInlineSpans(
              context,
              node.children ?? const [],
              baseStyle: baseStyle.copyWith(fontWeight: FontWeight.w700),
              cs: cs,
              linkRecognizer: linkRecognizer,
            ),
          );

        case 'em':
        case 'i':
          spans.addAll(
            _buildInlineSpans(
              context,
              node.children ?? const [],
              baseStyle: baseStyle.copyWith(fontStyle: FontStyle.italic),
              cs: cs,
              linkRecognizer: linkRecognizer,
            ),
          );

        case 'del':
        case 's':
          spans.addAll(
            _buildInlineSpans(
              context,
              node.children ?? const [],
              baseStyle: baseStyle.copyWith(
                decoration: TextDecoration.lineThrough,
                color: cs.onSurfaceVariant,
              ),
              cs: cs,
              linkRecognizer: linkRecognizer,
            ),
          );

        case 'code':
          final size = baseStyle.fontSize ?? widget.baseFontSize;
          final codeStyle = NoklyrTheme.monoStyle(
            context,
            fontSize: (size - 1.5).clamp(11.0, 16.0),
          ).copyWith(
            color: linkRecognizer != null
                ? baseStyle.color
                : cs.onSurface,
            backgroundColor: cs.surfaceContainerHighest,
            decoration: baseStyle.decoration,
          );
          spans.add(
            TextSpan(
              text: node.textContent,
              style: codeStyle,
              recognizer: linkRecognizer,
            ),
          );

        case 'a':
          final href = node.attributes['href']?.trim();
          TapGestureRecognizer? nextRecognizer = linkRecognizer;
          if (href != null && href.isNotEmpty) {
            nextRecognizer = TapGestureRecognizer()
              ..onTap = () => _handleLinkTap(context, href);
            _recognizers.add(nextRecognizer);
          }
          final linkColor = NoklyrTheme.semantic(context).info;
          spans.addAll(
            _buildInlineSpans(
              context,
              node.children ?? const [],
              baseStyle: baseStyle.copyWith(
                color: linkColor,
                decoration: TextDecoration.underline,
                decorationColor: linkColor,
              ),
              cs: cs,
              linkRecognizer: nextRecognizer,
            ),
          );

        case 'img':
          final alt = node.attributes['alt']?.trim() ?? '';
          final size = baseStyle.fontSize ?? widget.baseFontSize;
          spans.add(
            TextSpan(
              text: alt.isEmpty ? '[image]' : '[image: $alt]',
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: (size - 1.5).clamp(11.0, 15.0),
              ),
              recognizer: linkRecognizer,
            ),
          );

        default:
          final children = node.children ?? const [];
          if (children.isNotEmpty) {
            spans.addAll(
              _buildInlineSpans(
                context,
                children,
                baseStyle: baseStyle,
                cs: cs,
                linkRecognizer: linkRecognizer,
              ),
            );
          } else {
            final fallback = node.textContent;
            if (fallback.isNotEmpty) {
              spans.add(
                TextSpan(
                  text: fallback,
                  style: baseStyle,
                  recognizer: linkRecognizer,
                ),
              );
            }
          }
      }
    }

    return spans;
  }
}

class _HorizontalScrollTable extends StatefulWidget {
  const _HorizontalScrollTable({required this.child});

  final Widget child;

  @override
  State<_HorizontalScrollTable> createState() => _HorizontalScrollTableState();
}

class _HorizontalScrollTableState extends State<_HorizontalScrollTable> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_updateCue);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateCue());
  }

  @override
  void didUpdateWidget(covariant _HorizontalScrollTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateCue());
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_updateCue);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _updateCue() {
    if (!mounted || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final next = pos.maxScrollExtent > 2 && pos.extentAfter > 2;
    if (next != _canScrollRight) {
      setState(() => _canScrollRight = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _updateCue();
        return false;
      },
      child: Stack(
        children: [
          Scrollbar(
            controller: _scrollCtrl,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              scrollDirection: Axis.horizontal,
              child: widget.child,
            ),
          ),
          if (_canScrollRight)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: 18,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        cs.surface.withValues(alpha: 0),
                        cs.surface.withValues(alpha: 0.9),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
