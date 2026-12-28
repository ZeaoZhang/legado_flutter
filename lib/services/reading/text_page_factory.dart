import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';

/// 文本页面工厂
class TextPageFactory {
  final ReadConfig config;
  final EffectiveReplaceService _effectiveReplaceService; // New dependency
  late final TextPainter
  _prototypePainter; // Used for initial line height calculation

  TextPageFactory(this.config, this._effectiveReplaceService) {
    // Add to constructor
    _prototypePainter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: config.textAlign,
      text: TextSpan(
        text: ' ', // Use a single character to get approximate line height
        style: config.textStyle.copyWith(
          color: config.textColor,
          letterSpacing: config.letterSpacing,
          height: config.lineSpacing,
        ),
      ),
    );
    _prototypePainter.layout();
  }

  /// 创建文本页面
  Future<List<TextPage>> createPages(
    BookChapter chapter,
    String content,
    Size pageSize, {
    double bottomSafeArea = 0,
    double bottomOverlayHeight = 0,
    double topOverlayHeight = 0,
  }) async {
    // Snapshot metrics before awaiting rules: a newer layout can dispose
    // the old factory while this pagination pass is suspended.
    final estimatedLineHeight = _prototypePainter.preferredLineHeight;

    final rules = await _effectiveReplaceService.getEffectiveRules(
      bookName: chapter.bookName ?? '',
      bookAuthor: chapter.bookAuthor ?? '',
    );

    // Keep search offsets on the same final text as pagination: replacement
    // rules and the first-paragraph indent are applied in this order.
    final processedContent = _effectiveReplaceService.prepareDisplayContent(
      content,
      rules,
    );
    // 先应用替换规则，再清洗章节标题中的装饰符号
    final replacedTitle = _effectiveReplaceService.applyReplaceRules(
      chapter.title,
      rules,
      isTitle: true,
    );
    final processedTitle = BookChapter.titleWithFallback(
      BookMetadataSanitizer.sanitizeChapterTitle(replacedTitle),
      chapter.index,
    );

    // Calculate available area for text via shared layout metrics.
    final metrics = ReaderTextLayoutMetrics.resolve(
      config,
      pageSize,
      bottomSafeArea: bottomSafeArea,
      bottomOverlayHeight: bottomOverlayHeight,
      topOverlayHeight: topOverlayHeight,
    );
    final availableWidth = metrics.contentWidth;

    final contentHeight =
        pageSize.height - metrics.topInset - metrics.bottomInset;

    if (contentHeight <= 0 || availableWidth <= 0) {
      // There is no drawable content area. Keep a page in the result so the
      // reader can recover after a resize, but do not place text outside it.
      return [_buildEmptyPage(chapter, pageSize, processedTitle)];
    }

    final textStyle = config.textStyle.copyWith(
      color: config.textColor,
      letterSpacing: config.letterSpacing,
      height: config.lineSpacing,
    );
    final paragraphExtraHeight = config.paragraphSpacing.clamp(0.0, 40.0);
    final paragraphs = processedContent.split('\n');
    final lines = <TextLine>[];

    int globalCharIndex = 0;
    for (final paragraph in paragraphs) {
      if (paragraph.isEmpty) {
        lines.add(
          TextLine(
            textSpan: TextSpan(text: '', style: textStyle),
            textLayout: const [],
            lineTop: 0,
            lineBottom: estimatedLineHeight,
            height: estimatedLineHeight,
            lineStart: globalCharIndex,
            lineEnd: globalCharIndex - 1,
            isParagraphEnd: true,
          ),
        );
        globalCharIndex++;
        continue;
      }

      final paragraphSpan = TextSpan(text: paragraph, style: textStyle);
      final textPainter = TextPainter(
        text: paragraphSpan,
        textDirection: TextDirection.ltr,
        textAlign: config.textAlign,
      );
      try {
        textPainter.layout(maxWidth: availableWidth);

        final metrics = textPainter.computeLineMetrics();
        int paragraphCharOffset = 0;
        for (int lineIndex = 0; lineIndex < metrics.length; lineIndex++) {
          final lineMetric = metrics[lineIndex];
          final lineRange = textPainter.getLineBoundary(
            TextPosition(offset: paragraphCharOffset),
          );
          final isLastLine = lineIndex == metrics.length - 1;
          final availableParagraphSpacing = isLastLine
              ? (contentHeight - lineMetric.height).clamp(0.0, double.infinity)
              : 0.0;
          final effectiveHeight =
              lineMetric.height +
              paragraphExtraHeight
                  .clamp(0.0, availableParagraphSpacing)
                  .toDouble();

          // A full single-line paragraph already has the exact layout we need.
          // Wrapped fragments need their own origin and alignment for selection.
          final whole =
              lineRange.start == 0 && lineRange.end == paragraph.length;
          final span = whole
              ? paragraphSpan
              : TextSpan(
                  text: lineRange.textInside(paragraph),
                  style: textStyle,
                );
          final selection = TextSelection(
            baseOffset: 0,
            extentOffset: lineRange.end - lineRange.start,
          );
          final boxes = whole
              ? textPainter.getBoxesForSelection(selection)
              : _measureWrappedLine(span, selection, availableWidth);
          lines.add(
            TextLine(
              textSpan: span,
              textLayout: boxes,
              lineTop: 0,
              lineBottom: effectiveHeight,
              height: effectiveHeight,
              lineStart: globalCharIndex + lineRange.start,
              lineEnd: globalCharIndex + lineRange.end - 1,
              isParagraphStart: lineIndex == 0,
              isParagraphEnd: isLastLine,
            ),
          );

          // Update the offset for the next line
          paragraphCharOffset = lineRange.end;
        }
      } finally {
        textPainter.dispose();
      }
      globalCharIndex += paragraph.length + 1; // +1 for newline character
    }

    // A line taller than the entire content area cannot be laid out without
    // clipping. Return a safe page and let the reader relayout when its
    // viewport becomes large enough.
    if (lines.any((line) => line.height > contentHeight)) {
      return [_buildEmptyPage(chapter, pageSize, processedTitle)];
    }

    if (lines.isEmpty) {
      return [
        _buildPlaceholderPage(
          chapter,
          pageSize,
          processedTitle,
          processedContent.trim().isEmpty ? '本章节暂无内容' : '内容加载失败',
          topInset: metrics.topInset,
          contentWidth: metrics.contentWidth,
        ),
      ];
    }

    // Only the opening page needs to reconsider paragraph spacing as lines
    // arrive. Later pages have fixed line heights, so accumulate each once.
    final pages = <List<TextLine>>[];
    var current = <TextLine>[];
    var height = 0.0;
    if (config.showTitle) {
      final title = _createTitleLine(processedTitle, availableWidth);
      current.add(_copyTextLineWithHeight(title, title.height + 12));
    }
    List<TextLine> opening(List<TextLine> page) =>
        _applyOpeningParagraphRhythm(page, maxLineHeight: contentHeight);

    for (final line in lines) {
      if (pages.isEmpty) {
        final candidate = [...current, line];
        if (_pageLinesHeight(opening(candidate)) <= contentHeight) {
          current = candidate;
          continue;
        }
        // Never leave the first body line on a page by itself after a
        // title-only page. Drop the decorative title on short viewports.
        if (current.length == 1 && current.first.isTitle) {
          current = [line];
          continue;
        }
        if (current.isEmpty) {
          return [_buildEmptyPage(chapter, pageSize, processedTitle)];
        }
        pages.add(opening(current));
        current = [];
      } else if (height + line.height > contentHeight) {
        pages.add(current);
        current = [];
        height = 0;
      }
      current.add(line);
      height += line.height;
    }
    if (current.isNotEmpty) {
      pages.add(pages.isEmpty ? opening(current) : current);
    }

    // Build each page once, after the total page count is known.
    return List.generate(pages.length, (index) {
      final pageLines = pages[index];
      return TextPage(
        lines: _layoutPageLines(pageLines, topInset: metrics.topInset),
        title: processedTitle,
        pageIndex: index,
        totalPages: pages.length,
        chapterIndex: chapter.index,
        chapterTitle: chapter.title,
        width: pageSize.width,
        height: pageSize.height,
        textStart: index == 0 ? 0 : pageLines.first.lineStart,
        textEnd: pageLines.last.lineEnd,
      );
    });
  }

  List<TextLine> _applyOpeningParagraphRhythm(
    List<TextLine> lines, {
    required double maxLineHeight,
  }) {
    if (lines.isEmpty) return lines;
    final firstContentIndex = lines.indexWhere(
      (line) => !line.isTitle && line.text.trim().isNotEmpty,
    );
    if (firstContentIndex < 0) return lines;

    var firstParagraphEndIndex = firstContentIndex;
    for (int i = firstContentIndex; i < lines.length; i++) {
      final line = lines[i];
      if (line.isParagraphEnd || line.text.trim().isEmpty) {
        firstParagraphEndIndex = i;
        break;
      }
    }

    return List<TextLine>.generate(lines.length, (i) {
      final line = lines[i];
      var extra = 0.0;
      if (i == firstContentIndex) {
        extra += 6.0;
      }
      if (i == firstParagraphEndIndex) {
        extra += 4.0;
      }
      final availableExtra = (maxLineHeight - line.height)
          .clamp(0.0, double.infinity)
          .toDouble();
      extra = extra.clamp(0.0, availableExtra).toDouble();
      if (extra <= 0) {
        return line;
      }
      return _copyTextLineWithHeight(line, line.height + extra);
    });
  }

  double _pageLinesHeight(List<TextLine> lines) {
    return lines.fold(0.0, (height, line) => height + line.height);
  }

  TextLine _copyTextLineWithHeight(TextLine line, double height) {
    return TextLine(
      textSpan: line.textSpan,
      textLayout: line.textLayout,
      lineTop: line.lineTop,
      lineBottom: line.lineBottom,
      lineStart: line.lineStart,
      lineEnd: line.lineEnd,
      isTitle: line.isTitle,
      isParagraphStart: line.isParagraphStart,
      isParagraphEnd: line.isParagraphEnd,
      height: height,
    );
  }

  TextLine _createTitleLine(String title, double availableWidth) {
    final safeTitle = title.trim().isEmpty ? '未命名章节' : title.trim();
    final textStyle = config.textStyle.copyWith(
      color: config.textColor.withValues(alpha: config.isDark ? 0.95 : 0.97),
      fontWeight: FontWeight.w700,
      fontSize: (config.textStyle.fontSize! * 1.18).clamp(20.0, 34.0),
      letterSpacing: 0.2,
      height: (config.lineSpacing - 0.15).clamp(1.2, 2.4),
    );
    final textPainter = TextPainter(
      text: TextSpan(text: safeTitle, style: textStyle),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center, // Title is always centered
      maxLines: 1,
      ellipsis: '…',
    );
    try {
      textPainter.layout(maxWidth: availableWidth);
      final textLayout = textPainter.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: safeTitle.length),
      );

      return TextLine(
        textSpan: TextSpan(text: safeTitle, style: textStyle),
        textLayout: textLayout,
        lineTop: 0, // Will be adjusted by TextPagePainter
        lineBottom: textPainter.preferredLineHeight, // Will be adjusted
        lineStart: -1, // Special index for title
        lineEnd: -1, // Special index for title
        isTitle: true,
        isParagraphStart: false,
        isParagraphEnd: false,
        height: textPainter.preferredLineHeight,
      );
    } finally {
      textPainter.dispose();
    }
  }

  List<TextBox> _measureWrappedLine(
    TextSpan span,
    TextSelection selection,
    double availableWidth,
  ) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textAlign: config.textAlign,
    );
    try {
      painter.layout(maxWidth: availableWidth);
      return painter.getBoxesForSelection(selection);
    } finally {
      painter.dispose();
    }
  }

  TextPage _buildEmptyPage(
    BookChapter chapter,
    Size pageSize,
    String processedTitle,
  ) {
    return TextPage(
      lines: const [],
      title: processedTitle,
      pageIndex: 0,
      totalPages: 1,
      chapterIndex: chapter.index,
      chapterTitle: chapter.title,
      width: pageSize.width,
      height: pageSize.height,
      textStart: 0,
      textEnd: 0,
    );
  }

  List<TextLine> _layoutPageLines(List<TextLine> lines, {double topInset = 0}) {
    var lineTop = topInset;
    return lines.map((line) {
      final lineBottom = lineTop + line.height;
      final positionedLine = TextLine(
        textSpan: line.textSpan,
        textLayout: line.textLayout,
        lineTop: lineTop,
        lineBottom: lineBottom,
        lineStart: line.lineStart,
        lineEnd: line.lineEnd,
        isTitle: line.isTitle,
        isParagraphStart: line.isParagraphStart,
        isParagraphEnd: line.isParagraphEnd,
        height: line.height,
      );
      lineTop = lineBottom;
      return positionedLine;
    }).toList();
  }

  /// 创建占位页面（用于空内容或异常情况）
  TextPage _buildPlaceholderPage(
    BookChapter chapter,
    Size pageSize,
    String processedTitle,
    String message, {
    double topInset = 0,
    double contentWidth = 300,
  }) {
    final textStyle = config.textStyle.copyWith(
      color: config.textColor.withValues(alpha: 0.6),
      fontSize: config.textStyle.fontSize,
    );

    final availableWidth = contentWidth;

    final textPainter = TextPainter(
      text: TextSpan(text: message, style: textStyle),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );
    final TextLine placeholderLine;
    try {
      textPainter.layout(maxWidth: availableWidth);

      placeholderLine = TextLine(
        textSpan: TextSpan(text: message, style: textStyle),
        textLayout: textPainter.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: message.length),
        ),
        lineTop: 0,
        lineBottom: textPainter.preferredLineHeight,
        lineStart: 0,
        lineEnd: message.length - 1,
        isTitle: false,
        isParagraphStart: true,
        isParagraphEnd: true,
        height: textPainter.preferredLineHeight,
      );
    } finally {
      textPainter.dispose();
    }

    final lines = <TextLine>[];

    // 添加标题行
    if (config.showTitle) {
      lines.add(_createTitleLine(processedTitle, availableWidth));
    }

    lines.add(placeholderLine);

    final positionedLines = _layoutPageLines(lines, topInset: topInset);

    return TextPage(
      lines: positionedLines,
      title: processedTitle,
      pageIndex: 0,
      totalPages: 1,
      chapterIndex: chapter.index,
      chapterTitle: chapter.title,
      width: pageSize.width,
      height: pageSize.height,
      textStart: 0,
      textEnd: 0,
    );
  }

  void dispose() {
    _prototypePainter.dispose();
  }
}
