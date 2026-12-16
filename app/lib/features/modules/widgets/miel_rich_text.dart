import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/parsers/text_normalizer.dart';
import '../../../core/theme/miel_theme.dart';
import '../module_providers.dart';
import 'module_state_views.dart';

/// Callback al hacer clic en una `@mención` (`strong.tagUsuario`) dentro de un mensaje de Foro.
typedef MentionTapCallback = void Function(
  String mentionedUserId,
  String mentionedMessageId,
);

/// Renderizador nativo de fragmentos HTML de MIeL (`div.contrastify` en Mensajería y Foros)
/// con soporte para tablas, listas, bloques de código, citas, encabezados, enlaces y `@menciones`,
/// adaptable automáticamente a modo claro y oscuro.
class MielRichText extends StatefulWidget {
  const MielRichText({
    super.key,
    required this.htmlContent,
    this.fallbackPlainText = '',
    this.highlightQuery = '',
    this.onTapMention,
    this.baseFontSize = 13.5,
  });

  final String htmlContent;
  final String fallbackPlainText;
  final String highlightQuery;
  final MentionTapCallback? onTapMention;
  final double baseFontSize;

  @override
  State<MielRichText> createState() => _MielRichTextState();
}

class _MielRichTextState extends State<MielRichText> {
  static const Set<String> _blockTags = <String>{
    'p',
    'div',
    'section',
    'article',
    'header',
    'footer',
    'table',
    'ul',
    'ol',
    'blockquote',
    'pre',
    'hr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  };

  final List<GestureRecognizer> _recognizers = <GestureRecognizer>[];

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final palette = MielPalette.of(context);
    final baseStyle = TextStyle(
      fontSize: widget.baseFontSize,
      height: 1.5,
      color: palette.textPrimary,
    );

    if (widget.htmlContent.trim().isEmpty) {
      return SelectionArea(
        child: Text.rich(
          _buildHighlightedTextSpan(
            widget.fallbackPlainText,
            baseStyle,
            palette,
          ),
        ),
      );
    }

    final fragment = html_parser.parseFragment(widget.htmlContent);
    final blocks = _buildBlockWidgets(
      context,
      fragment.nodes,
      baseStyle: baseStyle,
      palette: palette,
    );

    if (blocks.isEmpty) {
      if (widget.fallbackPlainText.trim().isEmpty) {
        return const SizedBox.shrink();
      }
      return SelectionArea(
        child: Text.rich(
          _buildHighlightedTextSpan(
            widget.fallbackPlainText,
            baseStyle,
            palette,
          ),
        ),
      );
    }

    if (blocks.length == 1) {
      return SelectionArea(child: blocks.first);
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            blocks[i],
          ],
        ],
      ),
    );
  }

  bool _containsBlockElement(dom.Element element) {
    for (final child in element.children) {
      final tag = child.localName?.toLowerCase() ?? '';
      if (_blockTags.contains(tag) || _containsBlockElement(child)) {
        return true;
      }
    }
    return false;
  }

  List<Widget> _buildBlockWidgets(
    BuildContext context,
    List<dom.Node> nodes, {
    required TextStyle baseStyle,
    required MielPalette palette,
    int listDepth = 0,
  }) {
    final blocks = <Widget>[];
    final inlineBuffer = <dom.Node>[];

    void flushInlineBuffer() {
      if (inlineBuffer.isEmpty) return;
      final paragraph = _buildInlineRichTextWidget(
        context,
        inlineBuffer,
        baseStyle: baseStyle,
        palette: palette,
      );
      inlineBuffer.clear();
      if (paragraph != null) {
        blocks.add(paragraph);
      }
    }

    for (final node in nodes) {
      if (node is dom.Element) {
        final tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'script' || tag == 'style') continue;

        if (tag == 'table') {
          flushInlineBuffer();
          final tableWidget = _buildTableWidget(
            context,
            node,
            baseStyle: baseStyle,
            palette: palette,
          );
          if (tableWidget != null) {
            blocks.add(tableWidget);
          }
          continue;
        }

        if (tag == 'pre') {
          flushInlineBuffer();
          final codeWidget = _buildCodeBlockWidget(
            node,
            baseStyle: baseStyle,
            palette: palette,
          );
          if (codeWidget != null) {
            blocks.add(codeWidget);
          }
          continue;
        }

        if (tag == 'blockquote') {
          flushInlineBuffer();
          final innerBlocks = _buildBlockWidgets(
            context,
            node.nodes,
            baseStyle: baseStyle.copyWith(color: palette.textSecondary),
            palette: palette,
            listDepth: listDepth,
          );
          if (innerBlocks.isNotEmpty) {
            blocks.add(
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: palette.cardBackground.withValues(alpha: 0.6),
                  border: Border(
                    left: BorderSide(color: palette.primary, width: 3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < innerBlocks.length; i++) ...[
                      if (i > 0) const SizedBox(height: 6),
                      innerBlocks[i],
                    ],
                  ],
                ),
              ),
            );
          }
          continue;
        }

        if (tag == 'ul' || tag == 'ol') {
          flushInlineBuffer();
          final listWidget = _buildListWidget(
            context,
            node,
            ordered: tag == 'ol',
            baseStyle: baseStyle,
            palette: palette,
            depth: listDepth,
          );
          if (listWidget != null) {
            blocks.add(listWidget);
          }
          continue;
        }

        if (tag == 'hr') {
          flushInlineBuffer();
          blocks.add(Divider(color: palette.divider, height: 16, thickness: 1));
          continue;
        }

        if (tag == 'h1' ||
            tag == 'h2' ||
            tag == 'h3' ||
            tag == 'h4' ||
            tag == 'h5' ||
            tag == 'h6') {
          flushInlineBuffer();
          final delta = switch (tag) {
            'h1' => 6.5,
            'h2' => 4.5,
            'h3' => 2.5,
            'h4' => 1.5,
            'h5' => 0.5,
            _ => 0.0,
          };
          final headingStyle = baseStyle.copyWith(
            fontSize: widget.baseFontSize + delta,
            fontWeight: FontWeight.w700,
            height: 1.35,
          );
          final headingWidget = _buildInlineRichTextWidget(
            context,
            node.nodes,
            baseStyle: headingStyle,
            palette: palette,
          );
          if (headingWidget != null) {
            blocks.add(headingWidget);
          }
          continue;
        }

        if (tag == 'p' ||
            tag == 'div' ||
            tag == 'section' ||
            tag == 'article' ||
            tag == 'header' ||
            tag == 'footer') {
          flushInlineBuffer();
          if (_containsBlockElement(node)) {
            blocks.addAll(
              _buildBlockWidgets(
                context,
                node.nodes,
                baseStyle: _applyInlineCssStyle(node, baseStyle),
                palette: palette,
                listDepth: listDepth,
              ),
            );
          } else {
            final pWidget = _buildInlineRichTextWidget(
              context,
              node.nodes,
              baseStyle: _applyInlineCssStyle(node, baseStyle),
              palette: palette,
            );
            if (pWidget != null) {
              blocks.add(pWidget);
            }
          }
          continue;
        }
      }

      inlineBuffer.add(node);
    }

    flushInlineBuffer();
    return blocks;
  }

  Widget? _buildListWidget(
    BuildContext context,
    dom.Element listEl, {
    required bool ordered,
    required TextStyle baseStyle,
    required MielPalette palette,
    required int depth,
  }) {
    final startNum = int.tryParse(listEl.attributes['start'] ?? '') ?? 1;
    final items = <Widget>[];
    var index = startNum;

    for (final child in listEl.children) {
      final tag = child.localName?.toLowerCase() ?? '';
      if (tag != 'li') continue;
      final marker = ordered ? '${index++}.' : (depth % 2 == 0 ? '•' : '◦');
      final itemBlocks = _buildBlockWidgets(
        context,
        child.nodes,
        baseStyle: baseStyle,
        palette: palette,
        listDepth: depth + 1,
      );
      if (itemBlocks.isEmpty) continue;
      items.add(
        Padding(
          padding: EdgeInsets.only(left: depth > 0 ? 14 : 6, bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: ordered ? 24 : 16,
                child: Text(
                  marker,
                  style: baseStyle.copyWith(
                    fontWeight: FontWeight.w600,
                    color: palette.textSecondary,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < itemBlocks.length; i++) ...[
                      if (i > 0) const SizedBox(height: 4),
                      itemBlocks[i],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: items,
    );
  }

  Widget? _buildCodeBlockWidget(
    dom.Element preEl, {
    required TextStyle baseStyle,
    required MielPalette palette,
  }) {
    var rawText = preEl.text.replaceAll('\r\n', '\n');
    rawText = rawText.replaceFirst(RegExp(r'^\n+'), '');
    rawText = rawText.replaceFirst(RegExp(r'\n+$'), '');
    if (rawText.trim().isEmpty) return null;

    final codeStyle = baseStyle.copyWith(
      fontFamily: 'monospace',
      fontSize: (widget.baseFontSize - 1.0).clamp(11.0, 16.0),
      height: 1.45,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: palette.cardBorder),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Text.rich(
          _buildHighlightedTextSpan(rawText, codeStyle, palette),
        ),
      ),
    );
  }

  Widget? _buildTableWidget(
    BuildContext context,
    dom.Element tableEl, {
    required TextStyle baseStyle,
    required MielPalette palette,
  }) {
    final captionEl = tableEl.children
        .where((c) => c.localName?.toLowerCase() == 'caption')
        .firstOrNull;
    final captionText = cleanWhitespace(captionEl?.text ?? '');

    final extractedRows =
        <
          ({
            List<({dom.Element cell, bool isHeader, int colspan})> cells,
            bool inThead,
          })
        >[];

    void collectRowsFrom(dom.Element container, {required bool inThead}) {
      for (final child in container.children) {
        final tag = child.localName?.toLowerCase() ?? '';
        if (tag == 'thead') {
          collectRowsFrom(child, inThead: true);
        } else if (tag == 'tbody' || tag == 'tfoot') {
          collectRowsFrom(child, inThead: false);
        } else if (tag == 'tr') {
          final rowCells = <({dom.Element cell, bool isHeader, int colspan})>[];
          for (final cellEl in child.children) {
            final cellTag = cellEl.localName?.toLowerCase() ?? '';
            if (cellTag == 'td' || cellTag == 'th') {
              final rawSpan = int.tryParse(cellEl.attributes['colspan'] ?? '');
              final colspan = (rawSpan != null && rawSpan > 1 && rawSpan <= 12)
                  ? rawSpan
                  : 1;
              rowCells.add((
                cell: cellEl,
                isHeader: inThead || cellTag == 'th',
                colspan: colspan,
              ));
            }
          }
          if (rowCells.isNotEmpty) {
            extractedRows.add((cells: rowCells, inThead: inThead));
          }
        }
      }
    }

    collectRowsFrom(tableEl, inThead: false);
    if (extractedRows.isEmpty) return null;

    var maxCols = 0;
    for (final row in extractedRows) {
      var colCount = 0;
      for (final c in row.cells) {
        colCount += c.colspan;
      }
      if (colCount > maxCols) maxCols = colCount;
    }
    if (maxCols == 0) return null;

    // Detectar fila de encabezado implícita (p. ej. tablas pegadas desde Google Sheets
    // o Excel en TinyMCE que usan <tbody><tr><td>Columna</td>... sin <thead>/<th>).
    final hasExplicitHeader = extractedRows.any(
      (r) => r.inThead || r.cells.any((c) => c.isHeader),
    );
    final isImplicitFirstRowHeader =
        !hasExplicitHeader &&
        extractedRows.length >= 2 &&
        extractedRows.first.cells.every((c) {
          final txt = cleanWhitespace(c.cell.text);
          if (txt.isEmpty || txt.length > 48) return false;
          return double.tryParse(txt.replaceAll(',', '.')) == null;
        });

    final tableRows = <TableRow>[];
    for (var rowIdx = 0; rowIdx < extractedRows.length; rowIdx++) {
      final row = extractedRows[rowIdx];
      final isHeaderRow =
          row.inThead ||
          row.cells.every((c) => c.isHeader) ||
          (isImplicitFirstRowHeader && rowIdx == 0);

      final rowBg = isHeaderRow
          ? palette.cardBackground
          : (rowIdx.isOdd
                ? palette.pageBackground
                : palette.cardBackground.withValues(alpha: 0.4));

      final cellWidgets = <Widget>[];
      for (final item in row.cells) {
        final isCellHeader = isHeaderRow || item.isHeader;
        final cellStyle = baseStyle.copyWith(
          fontSize: (widget.baseFontSize - 0.5).clamp(11.5, 16.0),
          fontWeight: isCellHeader ? FontWeight.w700 : baseStyle.fontWeight,
          height: 1.4,
        );

        final cellContent = _buildInlineRichTextWidget(
          context,
          item.cell.nodes,
          baseStyle: _applyInlineCssStyle(item.cell, cellStyle),
          palette: palette,
        );

        cellWidgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: cellContent ?? const SizedBox.shrink(),
            ),
          ),
        );

        // Rellenar columnas adicionales si la celda declara colspan > 1
        for (var extra = 1; extra < item.colspan; extra++) {
          cellWidgets.add(const SizedBox.shrink());
        }
      }

      while (cellWidgets.length < maxCols) {
        cellWidgets.add(const SizedBox.shrink());
      }

      tableRows.add(
        TableRow(
          decoration: BoxDecoration(color: rowBg),
          children: cellWidgets,
        ),
      );
    }

    final tableWidget = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: palette.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder.symmetric(
            inside: BorderSide(color: palette.divider, width: 1),
          ),
          children: tableRows,
        ),
      ),
    );

    if (captionText.isEmpty) {
      return Align(alignment: Alignment.centerLeft, child: tableWidget);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            captionText,
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
            ),
          ),
        ),
        tableWidget,
      ],
    );
  }

  Widget? _buildInlineRichTextWidget(
    BuildContext context,
    List<dom.Node> nodes, {
    required TextStyle baseStyle,
    required MielPalette palette,
  }) {
    final spans = <InlineSpan>[];
    _walkInlineNodes(
      context,
      nodes,
      spans: spans,
      currentStyle: baseStyle,
      palette: palette,
    );

    final trimmed = _trimEdgeLineBreaks(spans);
    if (trimmed.isEmpty) return null;

    return Text.rich(TextSpan(style: baseStyle, children: trimmed));
  }

  List<InlineSpan> _trimEdgeLineBreaks(List<InlineSpan> spans) {
    var start = 0;
    var end = spans.length;

    bool isOnlyNewlinesOrSpace(InlineSpan span) {
      if (span is! TextSpan) return false;
      if (span.children != null && span.children!.isNotEmpty) {
        return span.children!.every(isOnlyNewlinesOrSpace);
      }
      final t = span.text ?? '';
      return t.trim().isEmpty;
    }

    while (start < end && isOnlyNewlinesOrSpace(spans[start])) {
      start++;
    }
    while (end > start && isOnlyNewlinesOrSpace(spans[end - 1])) {
      end--;
    }

    if (start >= end) return const <InlineSpan>[];

    // Colapsar secuencias excesivas de saltos de línea (> 2) para evitar huecos enormes
    final result = <InlineSpan>[];
    var consecutiveBreaks = 0;
    for (var i = start; i < end; i++) {
      final span = spans[i];
      if (span is TextSpan &&
          span.text == '\n' &&
          (span.children == null || span.children!.isEmpty)) {
        consecutiveBreaks++;
        if (consecutiveBreaks <= 2) {
          result.add(span);
        }
      } else {
        consecutiveBreaks = 0;
        result.add(span);
      }
    }
    return result;
  }

  TextStyle _applyInlineCssStyle(dom.Element element, TextStyle currentStyle) {
    final styleAttr = (element.attributes['style'] ?? '').toLowerCase();
    if (styleAttr.isEmpty) return currentStyle;
    var next = currentStyle;
    if (RegExp(r'font-weight\s*:\s*(bold|[6-9]00)').hasMatch(styleAttr)) {
      next = next.copyWith(fontWeight: FontWeight.w700);
    }
    if (RegExp(r'font-style\s*:\s*italic').hasMatch(styleAttr)) {
      next = next.copyWith(fontStyle: FontStyle.italic);
    }
    if (RegExp(r'text-decoration[^;]*underline').hasMatch(styleAttr)) {
      next = next.copyWith(decoration: TextDecoration.underline);
    } else if (RegExp(r'text-decoration[^;]*line-through')
        .hasMatch(styleAttr)) {
      next = next.copyWith(decoration: TextDecoration.lineThrough);
    }
    return next;
  }

  void _walkInlineNodes(
    BuildContext context,
    List<dom.Node> nodes, {
    required List<InlineSpan> spans,
    required TextStyle currentStyle,
    required MielPalette palette,
  }) {
    for (final node in nodes) {
      if (node is dom.Text) {
        final raw = node.text
            .replaceAll('\r\n', '\n')
            .replaceAll('\u00A0', ' ')
            .replaceAll(RegExp(r'[ \t\n]+'), ' ');
        if (raw.trim().isEmpty) {
          if (spans.isNotEmpty && raw.contains(' ')) {
            final last = spans.last;
            final alreadyEndsWithSpaceOrBreak =
                last is TextSpan &&
                ((last.text ?? '').endsWith(' ') ||
                    (last.text ?? '').endsWith('\n'));
            if (!alreadyEndsWithSpaceOrBreak) {
              spans.add(TextSpan(text: ' ', style: currentStyle));
            }
          }
          continue;
        }
        spans.add(_buildHighlightedTextSpan(raw, currentStyle, palette));
      } else if (node is dom.Element) {
        final tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'script' || tag == 'style') continue;

        if (tag == 'br') {
          spans.add(const TextSpan(text: '\n'));
          continue;
        }

        // @Mención en Foros (strong.tagUsuario)
        if (node.classes.contains('tagUsuario')) {
          final uid =
              node.attributes['data-idusuario']?.trim() ??
              node.attributes['data-idUsuario']?.trim() ??
              '';
          final msgId =
              node.attributes['data-idmensaje']?.trim() ??
              node.attributes['data-idMensaje']?.trim() ??
              '';
          final label = cleanWhitespace(node.text);
          final mentionStyle = currentStyle.copyWith(
            fontWeight: FontWeight.w700,
            color: palette.linkAccent,
          );
          TapGestureRecognizer? recognizer;
          if (widget.onTapMention != null && msgId.isNotEmpty) {
            recognizer = TapGestureRecognizer()
              ..onTap = () => widget.onTapMention!(uid, msgId);
            _recognizers.add(recognizer);
          }
          spans.add(
            TextSpan(
              text: '$label ',
              style: mentionStyle,
              recognizer: recognizer,
            ),
          );
          continue;
        }

        // Enlaces <a href="...">
        if (tag == 'a') {
          final rawHref = node.attributes['href'] ?? '';
          final url = resolveMielUrl(rawHref);
          final label = cleanWhitespace(node.text);
          final linkStyle = currentStyle.copyWith(
            color: palette.linkAccent,
            decoration: TextDecoration.underline,
            decorationColor: palette.linkAccent,
          );
          TapGestureRecognizer? recognizer;
          if (url.isNotEmpty) {
            recognizer = TapGestureRecognizer()
              ..onTap = () {
                final uri = Uri.tryParse(url);
                if (uri != null) {
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              };
            _recognizers.add(recognizer);
          }
          spans.add(
            TextSpan(
              text: label.isEmpty ? url : label,
              style: linkStyle,
              recognizer: recognizer,
            ),
          );
          continue;
        }

        // Imágenes inline / emoticones dentro del texto HTML
        if (tag == 'img') {
          final alt = cleanWhitespace(node.attributes['alt'] ?? '');
          final rawSrc = (node.attributes['src'] ?? '').trim();
          final resolvedSrc = resolveMielUrl(rawSrc);
          var hasProviderScope = false;
          try {
            ProviderScope.containerOf(context, listen: false);
            hasProviderScope = true;
          } catch (_) {}

          if (hasProviderScope && resolvedSrc.isNotEmpty) {
            final isEmoticon =
                resolvedSrc.contains('/emoticons/') ||
                (int.tryParse(node.attributes['width'] ?? '') ?? 999) <= 32;
            if (isEmoticon) {
              spans.add(
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: MielAuthenticatedImage(
                        imageUrl: resolvedSrc,
                        fileName: alt.isNotEmpty ? alt : 'emoji',
                      ),
                    ),
                  ),
                ),
              );
            } else {
              spans.add(const TextSpan(text: '\n'));
              spans.add(
                WidgetSpan(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: MielAuthenticatedImage(
                      imageUrl: resolvedSrc,
                      fileName: alt.isNotEmpty ? alt : 'imagen',
                    ),
                  ),
                ),
              );
              spans.add(const TextSpan(text: '\n'));
            }
          } else if (alt.isNotEmpty) {
            spans.add(TextSpan(text: alt, style: currentStyle));
          }
          continue;
        }

        var nextStyle = _applyInlineCssStyle(node, currentStyle);
        if (tag == 'strong' || tag == 'b') {
          nextStyle = nextStyle.copyWith(fontWeight: FontWeight.w700);
        } else if (tag == 'em' || tag == 'i') {
          nextStyle = nextStyle.copyWith(fontStyle: FontStyle.italic);
        } else if (tag == 'u' || tag == 'ins') {
          nextStyle = nextStyle.copyWith(decoration: TextDecoration.underline);
        } else if (tag == 's' || tag == 'del' || tag == 'strike') {
          nextStyle = nextStyle.copyWith(
            decoration: TextDecoration.lineThrough,
          );
        } else if (tag == 'mark') {
          nextStyle = nextStyle.copyWith(
            backgroundColor: palette.paleYellowBackground,
          );
        } else if (tag == 'code' || tag == 'kbd' || tag == 'samp') {
          nextStyle = nextStyle.copyWith(
            fontFamily: 'monospace',
            fontSize: (widget.baseFontSize - 1.0).clamp(11.0, 16.0),
            backgroundColor: palette.cardBackground,
          );
        } else if (tag == 'sub' || tag == 'sup') {
          nextStyle = nextStyle.copyWith(
            fontSize: (widget.baseFontSize - 2.5).clamp(10.0, 14.0),
          );
        }

        _walkInlineNodes(
          context,
          node.nodes,
          spans: spans,
          currentStyle: nextStyle,
          palette: palette,
        );
      }
    }
  }

  TextSpan _buildHighlightedTextSpan(
    String text,
    TextStyle style,
    MielPalette palette,
  ) {
    final q = widget.highlightQuery.trim();
    if (q.isEmpty || text.isEmpty) {
      return TextSpan(text: text, style: style);
    }

    final lowerText = text.toLowerCase();
    final lowerQ = q.toLowerCase();
    final children = <InlineSpan>[];
    var start = 0;

    while (true) {
      final index = lowerText.indexOf(lowerQ, start);
      if (index < 0) {
        if (start < text.length) {
          children.add(TextSpan(text: text.substring(start), style: style));
        }
        break;
      }
      if (index > start) {
        children.add(
          TextSpan(text: text.substring(start, index), style: style),
        );
      }
      children.add(
        TextSpan(
          text: text.substring(index, index + q.length),
          style: style.copyWith(
            backgroundColor: palette.paleYellowBackground,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = index + q.length;
    }

    return TextSpan(style: style, children: children);
  }
}

/// Miniatura de imagen adjunta autenticada en Foros (`img.foroImgAdjuntos`)
/// con visor modal de zoom (`InteractiveViewer`) y descarga.
class MielAuthenticatedImage extends ConsumerWidget {
  const MielAuthenticatedImage({
    super.key,
    required this.imageUrl,
    required this.fileName,
  });

  final String imageUrl;
  final String fileName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = MielPalette.of(context);
    final bytesAsync = ref.watch(authenticatedImageBytesProvider(imageUrl));

    return bytesAsync.when(
      loading: () => Container(
        width: 240,
        height: 140,
        decoration: BoxDecoration(
          color: palette.cardBackground,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: palette.cardBorder),
        ),
        alignment: Alignment.center,
        child: const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, _) => OutlinedButton.icon(
        onPressed: () => triggerMielFileDownload(
          context,
          ref,
          url: imageUrl,
          fallbackFileName: fileName,
        ),
        icon: const Icon(Icons.broken_image_outlined, size: 18),
        label: Text('Descargar imagen ($fileName)'),
      ),
      data: (bytes) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => _openZoomDialog(context, ref, bytes, palette),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 310, maxHeight: 260),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: palette.cardBorder),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    fileName,
                    style: TextStyle(fontSize: 12, color: palette.textMuted),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openZoomDialog(
    BuildContext context,
    WidgetRef ref,
    Uint8List bytes,
    MielPalette palette,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: palette.cardBackground,
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960, maxHeight: 740),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: palette.primary,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.image, color: Colors.white, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        fileName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => triggerMielFileDownload(
                        context,
                        ref,
                        url: imageUrl,
                        fallbackFileName: fileName,
                      ),
                      icon: const Icon(
                        Icons.file_download,
                        color: Colors.white,
                        size: 18,
                      ),
                      label: const Text(
                        'Descargar',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4.0,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
