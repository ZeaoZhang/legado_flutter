import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/reader_provider.dart'; // Assuming ReadBookProvider is here
import 'package:legado_ios/models/search_result.dart'; // For SearchResult
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/pages/reader/widgets/reading_view.dart';

/// 文本页面渲染组件
///
/// 负责渲染单个TextPage的内容
class TextPageWidget extends StatefulWidget {
  final TextPage page;
  final ReadConfig config;
  final String bookTitle;
  final String bookAuthor;
  final int totalChapters;
  final int? chapterNumber;
  final String footerMetaText;
  final double footerReservedSpace;
  final double horizontalInset;
  final double contentWidth;
  final ValueChanged<Offset>? onPageTap;

  const TextPageWidget({
    super.key,
    required this.page,
    required this.config,
    this.bookTitle = '',
    this.bookAuthor = '',
    this.totalChapters = 0,
    this.chapterNumber,
    this.footerMetaText = '',
    this.footerReservedSpace = 0,
    this.horizontalInset = 0,
    this.contentWidth = 0,
    this.onPageTap,
  });
  @override
  State<TextPageWidget> createState() => _TextPageWidgetState();
}

String _buildPageSemanticsLabel({
  required TextPage page,
  required String footerMetaText,
}) {
  final title = page.title.trim();
  final paragraphs = <String>[];
  var paragraph = StringBuffer();

  for (final line in page.lines) {
    final trimmedText = line.text.trim();
    if (line.isTitle && trimmedText == title) {
      continue;
    }

    if (trimmedText.isEmpty) {
      if (line.isParagraphEnd) {
        if (paragraph.isNotEmpty) {
          paragraphs.add(paragraph.toString());
          paragraph = StringBuffer();
        }
        paragraphs.add('');
      }
      continue;
    }

    // Layout can wrap English at an existing space. Keep the source whitespace
    // so VoiceOver does not announce adjacent visual lines as a fused word.
    paragraph.write(line.text);
    if (line.isParagraphEnd) {
      paragraphs.add(paragraph.toString());
      paragraph = StringBuffer();
    }
  }

  if (paragraph.isNotEmpty) {
    paragraphs.add(paragraph.toString());
  }

  final sections = <String>[
    if (title.isNotEmpty) title,
    ...paragraphs,
    if (footerMetaText.trim().isNotEmpty) footerMetaText.trim(),
    '第 ${page.pageIndex + 1} 页',
  ];
  return sections.join('\n');
}

class _TextPageWidgetState extends State<TextPageWidget> {
  /// Derive shared layout metrics from the widget params already computed
  /// by [ReaderTextLayoutMetrics.resolve] in the parent.
  ReaderTextLayoutMetrics get _layoutMetrics {
    final cw = widget.contentWidth > 0
        ? widget.contentWidth
        : widget.page.width - widget.config.pageMargin.horizontal;
    return ReaderTextLayoutMetrics(
      contentWidth: cw,
      leftInset: widget.contentWidth > 0
          ? widget.horizontalInset
          : widget.config.pageMargin.left,
      rightInset: widget.contentWidth > 0
          ? widget.horizontalInset
          : widget.config.pageMargin.right,
      // topInset / bottomInset are not needed for coordinate transforms.
      topInset: 0,
      bottomInset: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReadBookProvider>();

    return GestureDetector(
      onTapUp: (details) {
        if (provider.hasSelection) {
          provider.clearSelection();
        } else {
          widget.onPageTap?.call(details.globalPosition);
        }
      },
      onLongPressStart: (details) {
        final metrics = _layoutMetrics;
        final contentLocal = metrics.toContentLocalOffset(
          details.localPosition,
        );
        provider.handleSelection(
          widget.page,
          contentLocal,
          contentWidth: metrics.contentWidth,
          textAlign: widget.config.textAlign,
        );
      },
      onLongPressMoveUpdate: (details) {
        final metrics = _layoutMetrics;
        final contentLocal = metrics.toContentLocalOffset(
          details.localPosition,
        );
        provider.updateSelection(
          widget.page,
          contentLocal,
          contentWidth: metrics.contentWidth,
          textAlign: widget.config.textAlign,
        );
      },
      child: Semantics(
        label: _buildPageSemanticsLabel(
          page: widget.page,
          footerMetaText: widget.footerMetaText,
        ),
        readOnly: true,
        child: ReaderBackground(
          config: widget.config,
          // 不在Container上设置padding，而是在CustomPaint绘制时处理
          child: CustomPaint(
            painter: TextPagePainter(
              page: widget.page,
              config: widget.config,
              bookTitle: widget.bookTitle,
              bookAuthor: widget.bookAuthor,
              totalChapters: widget.totalChapters,
              chapterNumber: widget.chapterNumber,
              footerMetaText: widget.footerMetaText,
              footerReservedSpace: widget.footerReservedSpace,
              horizontalInset:
                  widget.horizontalInset > 0 || widget.contentWidth > 0
                  ? widget.horizontalInset
                  : null,
              contentWidth:
                  widget.horizontalInset > 0 || widget.contentWidth > 0
                  ? widget.contentWidth
                  : null,
              selectionStart: provider.hasSelectionOn(widget.page)
                  ? provider.selectionStart
                  : null,
              selectionEnd: provider.hasSelectionOn(widget.page)
                  ? provider.selectionEnd
                  : null,
              highlightedSearchResult: provider.highlightedSearchResult,
              ttsHighlightStart: provider.ttsHighlightStart,
              ttsHighlightEnd: provider.ttsHighlightEnd,
            ),
            size: Size(widget.page.width, widget.page.height),
          ),
        ),
      ),
    );
  }
}

/// 文本页面绘制器
class TextPagePainter extends CustomPainter {
  final TextPage page;
  final ReadConfig config;
  final String bookTitle;
  final String bookAuthor;
  final int totalChapters;
  final int? chapterNumber;
  final String footerMetaText;
  final double footerReservedSpace;
  final int? selectionStart;
  final int? selectionEnd;
  final SearchResult? highlightedSearchResult;
  final int? ttsHighlightStart;
  final int? ttsHighlightEnd;

  /// Horizontal inset for centering content on wide pages.
  /// Defaults to [config.pageMargin.left] for backward compatibility.
  final double horizontalInset;

  /// Content column width for text layout.
  /// Defaults to full page width minus [config.pageMargin.horizontal].
  final double contentWidth;

  TextPagePainter({
    required this.page,
    required this.config,
    this.bookTitle = '',
    this.bookAuthor = '',
    this.totalChapters = 0,
    this.chapterNumber,
    this.footerMetaText = '',
    this.footerReservedSpace = 0,
    this.selectionStart,
    this.selectionEnd,
    this.highlightedSearchResult,
    this.ttsHighlightStart,
    this.ttsHighlightEnd,
    double? horizontalInset,
    double? contentWidth,
  }) : horizontalInset = horizontalInset ?? config.pageMargin.left,
       contentWidth =
           contentWidth ??
           (page.width > 0 ? page.width - config.pageMargin.horizontal : 300.0);
  @override
  void paint(Canvas canvas, Size size) {
    final selectionPaint = Paint()
      ..color = config.textColor.withValues(alpha: 0.3);
    final searchHighlightPaint = Paint()
      ..color = Colors.amber.withValues(alpha: 0.5);
    final ttsHighlightPaint = Paint()
      ..color = Colors.lightBlue.withValues(alpha: 0.5);

    for (int lineIndex = 0; lineIndex < page.lines.length; lineIndex++) {
      final line = page.lines[lineIndex];
      final lineTop = line.lineTop;
      final isOpeningTitleLine = _isOpeningTitleLine(lineIndex);
      final lineContentWidth = contentWidth;

      // The factory already measured the styled title. Never enlarge it
      // after pagination: long CJK titles must ellipsize at the same width.
      final textPainter = TextPainter(
        text: line.textSpan,
        textDirection: TextDirection.ltr,
        textAlign: line.isTitle ? TextAlign.center : config.textAlign,
        maxLines: 1,
        ellipsis: line.isTitle ? '…' : null,
      );
      try {
        // Layout with cached width
        textPainter.layout(maxWidth: lineContentWidth);

        if (!line.isTitle && line.text.isNotEmpty) {
          void drawHighlight(int? start, int? end, Paint paint) {
            if (start == null ||
                end == null ||
                end <= line.lineStart ||
                start > line.lineEnd) {
              return;
            }
            final from = (start - line.lineStart).clamp(0, line.text.length);
            final to = (end - line.lineStart).clamp(0, line.text.length);
            if (from >= to) return;
            for (final box in textPainter.getBoxesForSelection(
              TextSelection(baseOffset: from, extentOffset: to),
            )) {
              canvas.drawRect(
                box.toRect().shift(Offset(horizontalInset, lineTop)),
                paint,
              );
            }
          }

          drawHighlight(ttsHighlightStart, ttsHighlightEnd, ttsHighlightPaint);
          drawHighlight(selectionStart, selectionEnd, selectionPaint);
          final result = highlightedSearchResult;
          if (result != null && result.chapterIndex == page.chapterIndex) {
            drawHighlight(
              result.charIndexInChapter,
              result.charIndexInChapter + result.keyword.length,
              searchHighlightPaint,
            );
          }
        }

        // 计算水平偏移量：标题行居中，普通行左对齐
        double offsetX = horizontalInset;
        if (line.isTitle) {
          // 居中对齐：计算文本在内容区域中的居中位置
          offsetX =
              horizontalInset + (lineContentWidth - textPainter.width) / 2;
        }

        final textOffsetY = isOpeningTitleLine
            ? lineTop + (line.height - textPainter.height).clamp(0.0, 12.0) / 3
            : lineTop;

        textPainter.paint(canvas, Offset(offsetX, textOffsetY));
        if (line.isTitle) {
          _drawTitleDivider(
            canvas,
            size,
            lineTop: textOffsetY,
            lineHeight: textPainter.height,
            isOpeningTitle: isOpeningTitleLine,
          );
        }
      } finally {
        textPainter.dispose();
      }
    }
    _drawFooterMeta(canvas, size);
  }

  void _drawTitleDivider(
    Canvas canvas,
    Size size, {
    required double lineTop,
    required double lineHeight,
    bool isOpeningTitle = false,
  }) {
    if (contentWidth <= 0) return;
    final dividerY = lineTop + lineHeight + 3;
    if (isOpeningTitle) {
      _drawOpeningTitleDivider(canvas, size, dividerY: dividerY);
      return;
    }
    final dividerPaint = Paint()
      ..color = config.textColor.withValues(alpha: config.isDark ? 0.22 : 0.16)
      ..strokeWidth = 1.0;
    final startX = horizontalInset + contentWidth * 0.2;
    final endX = horizontalInset + contentWidth * 0.8;
    canvas.drawLine(
      Offset(startX, dividerY),
      Offset(endX, dividerY),
      dividerPaint,
    );
  }

  bool _isOpeningTitleLine(int lineIndex) {
    if (page.pageIndex != 0 ||
        lineIndex < 0 ||
        lineIndex >= page.lines.length) {
      return false;
    }
    final currentLine = page.lines[lineIndex];
    if (!currentLine.isTitle) {
      return false;
    }
    final firstTitleIndex = page.lines.indexWhere((line) => line.isTitle);
    return firstTitleIndex == lineIndex;
  }

  void _drawOpeningTitleDivider(
    Canvas canvas,
    Size size, {
    required double dividerY,
  }) {
    if (contentWidth <= 0) return;

    final dividerPaint = Paint()
      ..color = config.textColor.withValues(alpha: config.isDark ? 0.18 : 0.14)
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round;

    final startX = horizontalInset + contentWidth * 0.44;
    final endX = horizontalInset + contentWidth * 0.56;
    canvas.drawLine(
      Offset(startX, dividerY),
      Offset(endX, dividerY),
      dividerPaint,
    );
  }

  void _drawFooterMeta(Canvas canvas, Size size) {
    final showProgress = config.showProgress;
    final showMeta = footerMetaText.trim().isNotEmpty;
    if ((!showProgress && !showMeta) || footerReservedSpace <= 0) {
      return;
    }
    final footerStyle = config.textStyle.copyWith(
      fontSize: (config.textSize * 0.52).clamp(9.5, 11.5),
      fontWeight: FontWeight.w600,
      height: 1.0,
      letterSpacing: 0.12,
      color: config.textColor.withValues(alpha: config.isDark ? 0.52 : 0.58),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final progressStyle = footerStyle.copyWith(
      color: config.textColor.withValues(alpha: config.isDark ? 0.72 : 0.76),
      fontWeight: FontWeight.w700,
    );

    if (contentWidth <= 0) return;

    final safeTotalPages = page.totalPages > 0 ? page.totalPages : 1;
    final safeTotalChapters = totalChapters > 0 ? totalChapters : 1;
    final leftText = footerMetaText.trim();
    final centerText = showProgress
        ? '${chapterNumber ?? page.chapterIndex + 1}/$safeTotalChapters 章'
        : '';
    final rightText = showProgress
        ? '${page.pageIndex + 1}/$safeTotalPages 页'
        : '';

    final leftPainter = TextPainter(
      text: TextSpan(text: leftText, style: footerStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
      textAlign: TextAlign.left,
    );

    final centerPainter = TextPainter(
      text: TextSpan(text: centerText, style: progressStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
      textAlign: TextAlign.center,
    );

    final rightPainter = TextPainter(
      text: TextSpan(text: rightText, style: progressStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
      textAlign: TextAlign.right,
    );
    try {
      leftPainter.layout(maxWidth: contentWidth * 0.32);
      centerPainter.layout(maxWidth: contentWidth * 0.34);
      rightPainter.layout(maxWidth: contentWidth * 0.32);

      final maxTextHeight = [
        leftPainter.height,
        centerPainter.height,
        rightPainter.height,
      ].reduce((a, b) => a > b ? a : b);
      final y =
          size.height -
          footerReservedSpace +
          (footerReservedSpace - maxTextHeight) / 2;
      if (y >= size.height - maxTextHeight) return;

      if (showMeta) {
        leftPainter.paint(canvas, Offset(horizontalInset, y));
      }

      if (showProgress) {
        centerPainter.paint(
          canvas,
          Offset(horizontalInset + (contentWidth - centerPainter.width) / 2, y),
        );
        rightPainter.paint(
          canvas,
          Offset(horizontalInset + contentWidth - rightPainter.width, y),
        );
      }
    } finally {
      leftPainter.dispose();
      centerPainter.dispose();
      rightPainter.dispose();
    }
  }

  @override
  bool shouldRepaint(TextPagePainter oldDelegate) {
    return oldDelegate.page != page ||
        oldDelegate.config != config ||
        oldDelegate.bookTitle != bookTitle ||
        oldDelegate.bookAuthor != bookAuthor ||
        oldDelegate.totalChapters != totalChapters ||
        oldDelegate.chapterNumber != chapterNumber ||
        oldDelegate.footerMetaText != footerMetaText ||
        oldDelegate.footerReservedSpace != footerReservedSpace ||
        oldDelegate.horizontalInset != horizontalInset ||
        oldDelegate.contentWidth != contentWidth ||
        oldDelegate.selectionStart != selectionStart ||
        oldDelegate.selectionEnd != selectionEnd ||
        oldDelegate.highlightedSearchResult != highlightedSearchResult ||
        oldDelegate.ttsHighlightStart != ttsHighlightStart ||
        oldDelegate.ttsHighlightEnd != ttsHighlightEnd;
  }
}
