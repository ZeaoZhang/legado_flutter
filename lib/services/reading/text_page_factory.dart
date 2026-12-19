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
    final pages = <TextPage>[];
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
    final processedTitle = BookMetadataSanitizer.sanitizeChapterTitle(
      replacedTitle,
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

    // Split content into paragraphs and then into lines using TextPainter
    final paragraphs = processedContent.split('\n'); // Use processedContent
    final allInternalLines =
        <_InternalTextLine>[]; // Use an internal class to hold TextPainter data

    int globalCharIndex = 0;
    for (final paragraph in paragraphs) {
      if (paragraph.isEmpty) {
        // Add an empty line for paragraph spacing or empty lines
        allInternalLines.add(
          _createInternalTextLine(
            '',
            globalCharIndex,
            availableWidth,
            estimatedLineHeight,
            isTitle: false,
            isParagraphStart: false,
            isParagraphEnd: true,
          ),
        );
        globalCharIndex += 1; // Account for the newline character
        continue;
      }

      final textStyle = config.textStyle.copyWith(
        color: config.textColor,
        letterSpacing: config.letterSpacing,
        height: config.lineSpacing,
      );

      final textPainter = TextPainter(
        text: TextSpan(text: paragraph, style: textStyle),
        textDirection: TextDirection.ltr,
        textAlign: config.textAlign,
      );
      try {
        textPainter.layout(maxWidth: availableWidth);

        final lines = textPainter.computeLineMetrics();

        // Track the character offset within the paragraph
        final paragraphExtraHeight = config.paragraphSpacing.clamp(0.0, 40.0);
        int paragraphCharOffset = 0;
        for (int lineIndex = 0; lineIndex < lines.length; lineIndex++) {
          final lineMetric = lines[lineIndex];
          // Use the current character offset to get the line boundary
          final lineRange = textPainter.getLineBoundary(
            TextPosition(offset: paragraphCharOffset),
          );
          final lineText = paragraph.substring(lineRange.start, lineRange.end);

          final isLastLine = lineIndex == lines.length - 1;
          final availableParagraphSpacing = isLastLine
              ? (contentHeight - lineMetric.height).clamp(0.0, double.infinity)
              : 0.0;
          final effectiveHeight =
              lineMetric.height +
              paragraphExtraHeight
                  .clamp(0.0, availableParagraphSpacing)
                  .toDouble();

          allInternalLines.add(
            _createInternalTextLine(
              lineText,
              globalCharIndex + lineRange.start,
              availableWidth,
              effectiveHeight,
              isParagraphStart: lineIndex == 0,
              isParagraphEnd: lineIndex == lines.length - 1,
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
    if (allInternalLines.any((line) => line.height > contentHeight)) {
      return [_buildEmptyPage(chapter, pageSize, processedTitle)];
    }

    // Paginate the lines. The opening paragraph rhythm changes line heights,
    // so apply it while deciding page breaks instead of only after a page has
    // already been selected. Otherwise the first page can overflow its
    // reserved bottom inset after the extra spacing is added.
    List<TextLine> currentPageLines = [];
    int pageIndex = 0;
    int pageTextStart = 0;

    for (int i = 0; i < allInternalLines.length; i++) {
      final internalLine = allInternalLines[i];
      final currentLine = internalLine.toTextLine();
      final candidatePageLines = List<TextLine>.from(currentPageLines);

      if (config.showTitle && pageIndex == 0 && candidatePageLines.isEmpty) {
        final titleLine = _createTitleLine(processedTitle, availableWidth);
        // 额外给标题下方留出少量间距，避免标题与正文贴得太紧
        candidatePageLines.add(
          _copyTextLineWithHeight(titleLine, titleLine.height + 12.0),
        );
      }

      candidatePageLines.add(currentLine);
      final candidateLinesForLayout = pageIndex == 0
          ? _applyOpeningParagraphRhythm(
              candidatePageLines,
              maxLineHeight: contentHeight,
            )
          : candidatePageLines;

      // Check if adding this line exceeds page height, including any opening
      // rhythm that will be present when the page is laid out.
      final candidateExceedsContentHeight =
          _pageLinesHeight(candidateLinesForLayout) > contentHeight;
      if (candidateExceedsContentHeight && currentPageLines.isNotEmpty) {
        final pageLinesToFinalize = pageIndex == 0
            ? _applyOpeningParagraphRhythm(
                currentPageLines,
                maxLineHeight: contentHeight,
              )
            : currentPageLines;
        // Finalize current page
        pages.add(
          _buildTextPage(
            chapter.copyWith(title: processedTitle), // Use processedTitle
            pageSize,
            pageIndex,
            pageLinesToFinalize,
            pageTextStart,
            allInternalLines[i - 1].lineEnd, // End of previous line
            topInset: metrics.topInset,
          ),
        );
        pageIndex++;
        pageTextStart = internalLine.lineStart; // Start of new page
        currentPageLines = [currentLine];
      } else if (candidateExceedsContentHeight &&
          pageIndex == 0 &&
          candidatePageLines.any((line) => line.isTitle)) {
        // On a short viewport the title is optional decoration. Preserve the
        // first body line rather than allowing the title to push it off-page.
        final bodyOnlyLines = _applyOpeningParagraphRhythm([
          currentLine,
        ], maxLineHeight: contentHeight);
        if (_pageLinesHeight(bodyOnlyLines) > contentHeight) {
          return [_buildEmptyPage(chapter, pageSize, processedTitle)];
        }
        currentPageLines = [currentLine];
      } else if (candidateExceedsContentHeight) {
        return [_buildEmptyPage(chapter, pageSize, processedTitle)];
      } else {
        currentPageLines = candidatePageLines;
      }
    }

    // Add the last page if not empty
    if (currentPageLines.isNotEmpty) {
      var lastPageLines = currentPageLines;
      if (pageIndex == 0) {
        lastPageLines = _applyOpeningParagraphRhythm(
          lastPageLines,
          maxLineHeight: contentHeight,
        );
      }
      pages.add(
        _buildTextPage(
          chapter.copyWith(title: processedTitle), // Use processedTitle
          pageSize,
          pageIndex,
          lastPageLines,
          pageTextStart,
          allInternalLines.last.lineEnd, // End of last line
          topInset: metrics.topInset,
        ),
      );
    }

    // 如果没有生成任何页面（内容为空或只有空白），返回一个占位页面
    if (pages.isEmpty) {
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

    // Update totalPages for each page
    final updatedPages = pages.map((page) {
      return TextPage(
        lines: page.lines,
        title: page.title,
        pageIndex: page.pageIndex,
        totalPages: pages.length,
        chapterIndex: chapter.index,
        chapterTitle: chapter.title,
        width: page.width,
        height: page.height,
        textStart: page.textStart,
        textEnd: page.textEnd,
      );
    }).toList();

    return updatedPages;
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

  _InternalTextLine _createInternalTextLine(
    String text,
    int globalCharIndex,
    double availableWidth,
    double lineHeight, {
    bool isTitle = false,
    bool isParagraphStart = false,
    bool isParagraphEnd = false,
    LineMetrics? lineMetric,
  }) {
    final textStyle = config.textStyle.copyWith(
      color: config.textColor,
      letterSpacing: config.letterSpacing,
      fontWeight: isTitle || config.textBold
          ? FontWeight.bold
          : FontWeight.normal,
      fontSize: isTitle
          ? config.textStyle.fontSize! * 1.2
          : config.textStyle.fontSize,
      height: config.lineSpacing,
    );

    final textPainter = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textAlign: isTitle ? TextAlign.center : config.textAlign,
    );
    try {
      textPainter.layout(maxWidth: availableWidth);

      final effectiveLineHeight =
          lineMetric?.height ??
          (lineHeight > 0 ? lineHeight : textPainter.preferredLineHeight);

      return _InternalTextLine(
        textSpan: TextSpan(text: text, style: textStyle),
        textLayout: textPainter.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        ),
        lineTop: 0, // Will be adjusted by TextPagePainter
        lineBottom: effectiveLineHeight, // Will be adjusted
        lineStart: globalCharIndex,
        lineEnd: globalCharIndex + text.length - 1,
        isTitle: isTitle,
        isParagraphStart: isParagraphStart,
        isParagraphEnd: isParagraphEnd,
        height: effectiveLineHeight,
        lineMetric: lineMetric,
      );
    } finally {
      textPainter.dispose();
    }
  }

  TextPage _buildTextPage(
    BookChapter chapter,
    Size pageSize,
    int pageIndex,
    List<TextLine> lines,
    int textStart,
    int textEnd, {
    double topInset = 0,
  }) {
    final positionedLines = _layoutPageLines(lines, topInset: topInset);
    return TextPage(
      lines: positionedLines,
      title: chapter.title,
      pageIndex: pageIndex,
      totalPages: 0, // Will be updated later
      chapterIndex: chapter.index,
      chapterTitle: chapter.title,
      width: pageSize.width,
      height: pageSize.height,
      textStart: textStart,
      textEnd: textEnd,
    );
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

// Internal class to hold TextPainter related data before converting to TextLine
class _InternalTextLine {
  final TextSpan textSpan;
  final List<TextBox> textLayout;
  final double lineTop;
  final double lineBottom;
  final int lineStart;
  final int lineEnd;
  final bool isTitle;
  final bool isParagraphStart;
  final bool isParagraphEnd;
  final double height;
  final LineMetrics?
  lineMetric; // Store LineMetrics for more accurate height/width

  _InternalTextLine({
    required this.textSpan,
    required this.textLayout,
    required this.lineTop,
    required this.lineBottom,
    required this.lineStart,
    required this.lineEnd,
    this.isTitle = false,
    this.isParagraphStart = false,
    this.isParagraphEnd = false,
    required this.height,
    this.lineMetric,
  });

  TextLine toTextLine() {
    return TextLine(
      textSpan: textSpan,
      textLayout: textLayout,
      lineTop: lineTop,
      lineBottom: lineBottom,
      lineStart: lineStart,
      lineEnd: lineEnd,
      isTitle: isTitle,
      isParagraphStart: isParagraphStart,
      isParagraphEnd: isParagraphEnd,
      height: height,
    );
  }
}
