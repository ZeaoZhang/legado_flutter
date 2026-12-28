import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';

ReadConfig _testConfig({
  required double paragraphSpacing,
  double letterSpacing = 0.0,
  bool showTitle = false,
}) {
  return ReadConfig(
    textSize: 20,
    lineSpacing: 1.8,
    paragraphSpacing: paragraphSpacing,
    letterSpacing: letterSpacing,
    showTitle: showTitle,
    showProgress: false,
    showTime: false,
    showBattery: false,
  );
}

Future<List<TextPage>> _paginate(
  BookChapter chapter,
  String content,
  ReadConfig config, {
  Size pageSize = const Size(360, 620),
  double bottomSafeArea = 0,
  double bottomOverlayHeight = 0,
  double topOverlayHeight = 0,
}) async {
  final factory = TextPageFactory(config, EffectiveReplaceService.instance);
  try {
    return await factory.createPages(
      chapter,
      content,
      pageSize,
      bottomSafeArea: bottomSafeArea,
      bottomOverlayHeight: bottomOverlayHeight,
      topOverlayHeight: topOverlayHeight,
    );
  } finally {
    factory.dispose();
  }
}

class _PaginationScenario {
  const _PaginationScenario({
    required this.config,
    required this.pageSize,
    this.bottomSafeArea = 0,
    this.bottomOverlayHeight = 0,
    this.topOverlayHeight = 0,
  });

  final ReadConfig config;
  final Size pageSize;
  final double bottomSafeArea;
  final double bottomOverlayHeight;
  final double topOverlayHeight;
}

void main() {
  test(
    'short paragraphs, blank lines and wrapped text retain their page offsets and a usable header',
    () async {
      final pages = await _paginate(
        BookChapter(
          bookUrl: 'local',
          url: 'chapter',
          index: 7,
          title: '第 章 夜雨',
        ),
        List.generate(40, (i) => '　　短句$i。\n\n　　清晨的山路有些湿滑，雨还在下。').join('\n'),
        _testConfig(paragraphSpacing: 4, showTitle: true),
        pageSize: const Size(275, 320),
      );
      expect(pages.length, greaterThan(2));
      for (final (i, page) in pages.indexed) {
        expect(page.title, '第8章 夜雨');
        expect(page.pageIndex, i);
        expect(page.totalPages, pages.length);
        expect(
          page.textStart,
          page.lines.firstWhere((line) => !line.isTitle).lineStart,
        );
        expect(page.textEnd, page.lines.last.lineEnd);
        for (final line in page.lines.where(
          (e) => !e.isTitle && e.text.isNotEmpty,
        )) {
          expect(line.textLayout, isNotEmpty);
          expect(line.lineEnd - line.lineStart + 1, line.text.length);
        }
      }
    },
  );

  test(
    'late pagination preserves bold text and Chinese punctuation after a layout change',
    () async {
      const body = '　　「山月」……中文与 English，保留所有标点。';
      final factory = TextPageFactory(
        ReadConfig.defaultConfig.copyWith(textBold: true),
        EffectiveReplaceService.instance,
      );
      final pending = factory.createPages(
        BookChapter(bookUrl: 'local', url: 'chapter', index: 0, title: '第一章'),
        body,
        const Size(280, 360),
      );
      // A new typography selection can dispose this instance before rules load.
      factory.dispose();
      final lines = (await pending)
          .expand((page) => page.lines)
          .where((line) => !line.isTitle);
      expect(lines.map((line) => line.text).join(), body);
      expect(lines.first.textSpan.style?.fontWeight, FontWeight.bold);
    },
  );
  group('TextPageFactory typography — paragraph spacing', () {
    late BookChapter chapter;

    setUp(() {
      chapter = BookChapter(
        bookUrl: 'test://book',
        url: 'test://book/1',
        title: '测试章节',
        index: 0,
        chapterSize: 1000,
      );
    });

    test(
      'paragraphSpacing value continuously affects paragraph-end line height',
      () async {
        // Content where paragraphs have at least one text line so
        // isParagraphEnd is carried by a non-empty line.
        const content =
            '第一段内容：这是第一段文字，用于测试段落间距。'
            '段落由多个文本行组成，每行都有实际文字内容。\n'
            '第二段内容：这是第二段文字，同样包含实际文字内容。'
            '用来验证不同的paragraphSpacing值会产生不同的垂直间距。';

        final configLow = _testConfig(paragraphSpacing: 2.0);
        final configHigh = _testConfig(paragraphSpacing: 18.0);

        final pagesLow = await _paginate(chapter, content, configLow);
        final pagesHigh = await _paginate(chapter, content, configHigh);

        expect(pagesLow, isNotEmpty);
        expect(pagesHigh, isNotEmpty);

        // Collect paragraph-end line heights (non-empty paragraph-end lines)
        double avgParagraphEndHeight(List<TextPage> pages) {
          final heights = <double>[];
          for (final page in pages) {
            for (final line in page.lines) {
              if (line.isParagraphEnd &&
                  !line.isTitle &&
                  line.text.trim().isNotEmpty) {
                heights.add(line.height);
              }
            }
          }
          return heights.isEmpty
              ? 0.0
              : heights.reduce((a, b) => a + b) / heights.length;
        }

        final avgHeightLow = avgParagraphEndHeight(pagesLow);
        final avgHeightHigh = avgParagraphEndHeight(pagesHigh);

        // paragraphSpacing=18 should produce visibly taller paragraph-end lines
        // than paragraphSpacing=2.
        expect(
          avgHeightHigh,
          greaterThan(avgHeightLow),
          reason:
              'paragraphSpacing=18 should produce taller paragraph-end '
              'lines than paragraphSpacing=2',
        );
      },
    );

    test('non-last-page body lines have natural unstretched heights '
        'without bottom-justify stretching', () async {
      // Generate enough content to produce 3+ pages.
      final longContent = List.generate(
        8,
        (i) => '段落${i + 1}：${List.filled(20, '排版测试文本内容。').join()}',
      ).join('\n');

      final config = _testConfig(paragraphSpacing: 16.0);
      final pages = await _paginate(chapter, longContent, config);

      expect(
        pages.length,
        greaterThanOrEqualTo(3),
        reason: 'Content should produce at least 3 pages',
      );

      // 跳过首页（_applyOpeningParagraphRhythm 有意修改首页行高）和末页，
      // 只验证中间页正文行高稳定。
      for (int pi = 1; pi < pages.length - 1; pi++) {
        final page = pages[pi];
        final regularLineHeights = page.lines
            .where(
              (l) =>
                  !l.isTitle && !l.isParagraphEnd && l.text.trim().isNotEmpty,
            )
            .map((l) => l.height)
            .toList();

        if (regularLineHeights.length >= 2) {
          final first = regularLineHeights.first;
          for (final h in regularLineHeights.skip(1)) {
            expect(
              (h - first).abs(),
              lessThanOrEqualTo(2.0),
              reason:
                  'Non-last-page body lines should have natural consistent '
                  'heights (page $pi, first=$first, found=$h)',
            );
          }
        }
      }
    });

    test('real empty paragraphs retain a visible blank line', () async {
      // Two consecutive newlines produce an empty paragraph.
      const content =
          '第一段：有内容的段落。\n'
          '\n'
          '第二段：空行分隔后的段落。';

      final config = _testConfig(paragraphSpacing: 16.0);
      final pages = await _paginate(chapter, content, config);

      expect(pages, isNotEmpty);

      // There should be an empty line between the paragraphs.
      bool foundEmptyLine = false;
      for (final page in pages) {
        for (final line in page.lines) {
          if (line.isEmptyLine) {
            foundEmptyLine = true;
          }
        }
      }
      expect(
        foundEmptyLine,
        isTrue,
        reason: 'Real empty paragraphs must produce a visible empty line',
      );
    });

    test(
      'chapter title is skipped when it would push the first line out',
      () async {
        final config = ReadConfig.defaultConfig.copyWith(
          textSize: 20,
          lineSpacing: 1.8,
          paragraphSpacing: 0,
          showTitle: true,
          showProgress: false,
          showTime: false,
          showBattery: false,
          paddingTop: 20,
          paddingBottom: 20,
        );
        const pageSize = Size(360, 120);

        final pages = await _paginate(
          chapter,
          '正文',
          config,
          pageSize: pageSize,
        );

        expect(pages, hasLength(1));
        expect(pages.single.lines.any((line) => line.isTitle), isFalse);
        expect(pages.single.lines.where((line) => !line.isTitle), isNotEmpty);
        _expectPagesWithinBounds(pages, config, pageSize);
      },
    );

    test(
      'returns an empty page when one body line cannot fit vertically',
      () async {
        final config = ReadConfig.defaultConfig.copyWith(
          textSize: 20,
          lineSpacing: 1.8,
          showTitle: false,
          showProgress: false,
          showTime: false,
          showBattery: false,
          paddingTop: 20,
          paddingBottom: 20,
        );
        const pageSize = Size(360, 60);

        final pages = await _paginate(
          chapter,
          '正文',
          config,
          pageSize: pageSize,
        );

        expect(pages, hasLength(1));
        expect(
          pages.single.lines,
          isEmpty,
          reason: 'A line taller than the content area must not be clipped.',
        );
      },
    );

    test(
      'returns an empty page when page geometry has no content area',
      () async {
        final config = ReadConfig.defaultConfig.copyWith(
          showTitle: true,
          showProgress: false,
          showTime: false,
          showBattery: false,
          paddingTop: 24,
          paddingBottom: 24,
        );
        const pageSize = Size(360, 40);

        final pages = await _paginate(
          chapter,
          '正文',
          config,
          pageSize: pageSize,
        );

        expect(pages, hasLength(1));
        expect(
          pages.single.lines,
          isEmpty,
          reason: 'The abnormal-size fallback must not draw outside the page.',
        );
      },
    );

    test('keeps every generated page inside its layout bounds', () async {
      final content = List.generate(96, (index) {
        if (index % 13 == 0) return '';
        if (index % 5 == 0) {
          final longToken = List.filled(30, 'unbroken').join();
          return 'Latin paragraph $index: $longToken with punctuation.';
        }
        if (index % 7 == 0) {
          return '段落${index + 1}：📚🙂特殊字符和中英混排，用于检查高度边界。';
        }
        return '段落${index + 1}：${List.filled(8 + index % 6, '这是用于分页边界验证的正文内容。').join()}';
      }).join('\n');

      final scenarios = [
        _PaginationScenario(
          config: ReadConfig.defaultConfig.copyWith(
            textSize: 14,
            lineSpacing: 1.2,
            paragraphSpacing: 0,
            showTitle: false,
            showProgress: true,
            showTime: false,
            showBattery: false,
            paddingTop: 8,
            paddingBottom: 16,
            paddingLeft: 8,
            paddingRight: 8,
          ),
          pageSize: const Size(320, 568),
          topOverlayHeight: 18,
          bottomOverlayHeight: 18,
          bottomSafeArea: 16,
        ),
        _PaginationScenario(
          config: ReadConfig.defaultConfig.copyWith(
            textSize: 26,
            lineSpacing: 1.8,
            paragraphSpacing: 20,
            showTitle: true,
            showProgress: true,
            showTime: false,
            showBattery: false,
            paddingTop: 10,
            paddingBottom: 96,
            paddingLeft: 28,
            paddingRight: 28,
          ),
          pageSize: const Size(390, 844),
          topOverlayHeight: 24,
          bottomOverlayHeight: 20,
        ),
        _PaginationScenario(
          config: ReadConfig.defaultConfig.copyWith(
            textSize: 18,
            lineSpacing: 1.45,
            paragraphSpacing: 8,
            showTitle: true,
            showProgress: true,
            showTime: false,
            showBattery: false,
            paddingTop: 12,
            paddingBottom: 16,
            paddingLeft: 20,
            paddingRight: 20,
          ),
          pageSize: const Size(844, 390),
          topOverlayHeight: 44,
          bottomOverlayHeight: 24,
          bottomSafeArea: 20,
        ),
      ];

      for (final scenario in scenarios) {
        final pages = await _paginate(
          chapter,
          content,
          scenario.config,
          pageSize: scenario.pageSize,
          bottomSafeArea: scenario.bottomSafeArea,
          bottomOverlayHeight: scenario.bottomOverlayHeight,
          topOverlayHeight: scenario.topOverlayHeight,
        );

        expect(
          pages.length,
          greaterThan(3),
          reason: 'The stress fixture should exercise multiple pages.',
        );
        _expectPagesWithinBounds(
          pages,
          scenario.config,
          scenario.pageSize,
          bottomSafeArea: scenario.bottomSafeArea,
          bottomOverlayHeight: scenario.bottomOverlayHeight,
          topOverlayHeight: scenario.topOverlayHeight,
        );
      }
    });

    test(
      'paragraph-end extra height zone still maps to valid char index',
      () async {
        const content = '第一段测试内容。\n第二段测试内容。';
        final config = _testConfig(paragraphSpacing: 20.0);
        final pages = await _paginate(chapter, content, config);
        expect(pages, isNotEmpty);

        final page = pages.first;
        final paragraphEndLines = page.lines
            .where(
              (l) => l.isParagraphEnd && !l.isTitle && l.text.trim().isNotEmpty,
            )
            .toList();
        expect(
          paragraphEndLines,
          isNotEmpty,
          reason: 'Should have at least one non-empty paragraph-end line',
        );

        for (final line in paragraphEndLines) {
          expect(line.lineStart, greaterThanOrEqualTo(0));
          expect(
            line.lineEnd,
            greaterThanOrEqualTo(line.lineStart),
            reason:
                'lineEnd (${line.lineEnd}) should be >= '
                'lineStart (${line.lineStart})',
          );

          final paragraphExtraHeight = config.paragraphSpacing.clamp(0.0, 40.0);
          final naturalHeight = line.height - paragraphExtraHeight;
          expect(
            naturalHeight,
            greaterThan(0),
            reason: 'Natural height should be positive',
          );

          // Pick a point in the extra-height zone (midpoint of the extra region)
          final extraZoneMidY =
              line.lineTop + naturalHeight + paragraphExtraHeight / 2;
          // Pick x guaranteed within the line's horizontal text range
          final midX = line.textLayout.isNotEmpty
              ? (line.textLayout.first.left + line.textLayout.last.right) / 2
              : 180.0;

          final charIndex = page.getCharIndexAtPosition(
            Offset(midX, extraZoneMidY),
          );
          expect(
            charIndex,
            isNotNull,
            reason:
                'Extra-height zone at y=$extraZoneMidY should map to '
                'a valid character (lineTop=${line.lineTop}, '
                'lineBottom=${line.lineBottom}, height=${line.height})',
          );
          expect(
            charIndex,
            greaterThanOrEqualTo(line.lineStart),
            reason:
                'Char index $charIndex should be >= '
                'lineStart ${line.lineStart}',
          );
          expect(
            charIndex,
            lessThanOrEqualTo(line.lineEnd),
            reason:
                'Char index $charIndex should be <= '
                'lineEnd ${line.lineEnd}',
          );
        }
      },
    );

    test('multi-page pagination has non-overlapping monotonic ranges', () async {
      // Generate enough content with paragraph breaks to span multiple pages.
      final paragraphs = List.generate(
        6,
        (i) => '段落${i + 1}：${List.filled(25, '排版测试内容。').join()}',
      );
      final content = paragraphs.join('\n');
      final config = _testConfig(paragraphSpacing: 16.0);
      // Use a smaller page height to force pagination with paragraph gaps.
      final pages = await _paginate(
        chapter,
        content,
        config,
        pageSize: const Size(360, 400),
      );

      expect(
        pages.length,
        greaterThanOrEqualTo(2),
        reason: 'Should produce at least 2 pages with small page height',
      );

      // textStart/textEnd should be valid and monotonic.
      for (int i = 0; i < pages.length; i++) {
        final page = pages[i];
        expect(page.textStart, greaterThanOrEqualTo(0));
        expect(
          page.textEnd,
          greaterThanOrEqualTo(page.textStart),
          reason:
              'Page $i: textEnd (${page.textEnd}) should be >= '
              'textStart (${page.textStart})',
        );
      }

      // Adjacent pages MUST NOT overlap.
      for (int i = 0; i < pages.length - 1; i++) {
        expect(
          pages[i].textEnd,
          lessThan(pages[i + 1].textStart),
          reason:
              'Page $i textEnd (${pages[i].textEnd}) should be '
              '< page ${i + 1} textStart (${pages[i + 1].textStart})',
        );
      }

      // Non-title text lines across all pages must have non-overlapping,
      // monotonically increasing character ranges.
      int? prevEnd;
      for (final page in pages) {
        for (final line in page.lines) {
          if (line.isTitle || line.text.trim().isEmpty) continue;
          if (prevEnd != null) {
            expect(
              line.lineStart,
              greaterThan(prevEnd),
              reason:
                  'Text line start ${line.lineStart} should be '
                  '> previous end $prevEnd '
                  '(text="${line.text.substring(0, line.text.length.clamp(0, 20))}")',
            );
          }
          expect(
            line.lineEnd,
            greaterThanOrEqualTo(line.lineStart),
            reason:
                'Text line end (${line.lineEnd}) should be >= '
                'start (${line.lineStart})',
          );
          prevEnd = line.lineEnd;
        }
      }
    });

    test(
      'title letterSpacing is fixed at 0.2 regardless of body letterSpacing',
      () async {
        const content = '测试正文内容。第一段。\n第二段内容。';

        for (final bodyLetterSpacing in [0.0, 2.5]) {
          final config = _testConfig(
            paragraphSpacing: 8.0,
            letterSpacing: bodyLetterSpacing,
            showTitle: true,
          );
          final pages = await _paginate(chapter, content, config);
          expect(pages, isNotEmpty);

          final titleLine = pages.first.lines.firstWhere(
            (l) => l.isTitle,
            orElse: () =>
                throw StateError('Expected a title line when showTitle=true'),
          );

          final titleLetterSpacing = titleLine.textSpan.style?.letterSpacing;
          expect(
            titleLetterSpacing,
            0.2,
            reason:
                'Title letterSpacing should be 0.2 regardless of '
                'body letterSpacing ($bodyLetterSpacing)',
          );
        }
      },
    );
  });

  group('ReaderTextLayoutMetrics — geometry contract', () {
    test('resolve caps content width at 720 on wide page', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingTop: 20,
        paddingRight: 20,
        paddingBottom: 18,
      );
      const pageSize = Size(900, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      expect(
        metrics.contentWidth,
        ReaderTextLayoutMetrics.maxContentWidth,
        reason: 'Content width should be capped at maxContentWidth (720)',
      );

      // horizontalInset = (900 - 720) / 2 = 90
      expect(
        metrics.horizontalInset,
        90.0,
        reason:
            'Horizontal inset should center 720-wide content in 900-wide page',
      );

      // topInset = pageMargin.top (20) + topOverlayHeight (0) = 20
      expect(
        metrics.topInset,
        20.0,
        reason: 'Top inset should be user top margin + top overlay',
      );
    });
    test('resolve respects user margins on narrow page', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 15,
        paddingTop: 15,
        paddingRight: 15,
        paddingBottom: 18,
      );
      const pageSize = Size(400, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      // rawWidth = 400 - 30 = 370, under 720 cap.
      expect(
        metrics.contentWidth,
        370.0,
        reason: 'Content width = pageWidth - pageMargin.horizontal = 370',
      );
      expect(
        metrics.horizontalInset,
        15.0,
        reason: 'Horizontal inset = (400 - 370) / 2 = 15',
      );
      expect(
        metrics.topInset,
        15.0,
        reason: 'Top inset = user top margin only',
      );
    });

    test('resolve bottom inset is user margin when footer hidden', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingBottom: 42,
        showProgress: false,
        showTime: false,
        showBattery: false,
      );
      const pageSize = Size(400, 800);
      final metrics = ReaderTextLayoutMetrics.resolve(
        config,
        pageSize,
        bottomOverlayHeight: 30,
        bottomSafeArea: 20,
      );

      // Footer hidden → bottomInset = user bottom margin only
      expect(
        metrics.bottomInset,
        42.0,
        reason:
            'When footer is hidden, bottomInset should be user bottom margin',
      );
    });

    test(
      'resolve bottom inset is max(user margin, overlay + safe area) when footer visible',
      () {
        // Footer visible, user margin > overlay+safe → use user margin
        final configLargeMargin = ReadConfig(
          textSize: 20,
          lineSpacing: 1.8,
          paragraphSpacing: 0,
          letterSpacing: 0,
          paddingBottom: 60,
          showProgress: true,
          showTime: false,
          showBattery: false,
        );
        const pageSize = Size(400, 800);
        final metricsLarge = ReaderTextLayoutMetrics.resolve(
          configLargeMargin,
          pageSize,
          bottomOverlayHeight: 24,
          bottomSafeArea: 0,
        );
        expect(
          metricsLarge.bottomInset,
          60.0,
          reason: 'Should use max(userMargin=60, overlay=24) = 60',
        );

        // Footer visible, overlay+safe > user margin → use overlay+safe
        final configSmallMargin = ReadConfig(
          textSize: 20,
          lineSpacing: 1.8,
          paragraphSpacing: 0,
          letterSpacing: 0,
          paddingBottom: 12,
          showProgress: true,
          showTime: false,
          showBattery: false,
        );
        final metricsSmall = ReaderTextLayoutMetrics.resolve(
          configSmallMargin,
          pageSize,
          bottomOverlayHeight: 24,
          bottomSafeArea: 10,
        );
        expect(
          metricsSmall.bottomInset,
          34.0,
          reason: 'Should use max(userMargin=12, overlay+safe=34) = 34',
        );
      },
    );

    test('resolve content width never negative', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
      );
      const pageSize = Size(50, 800);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);
      expect(
        metrics.contentWidth,
        greaterThanOrEqualTo(0),
        reason: 'Content width must never be negative',
      );
    });

    test('resolve top inset includes top overlay height', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingTop: 20,
      );
      const pageSize = Size(400, 800);
      final metrics = ReaderTextLayoutMetrics.resolve(
        config,
        pageSize,
        topOverlayHeight: 14,
      );
      expect(
        metrics.topInset,
        34.0,
        reason: 'Top inset = user top margin (20) + top overlay (14)',
      );
    });
    test('resolve preserves user horizontal margins on narrow page', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingTop: 10,
        paddingRight: 20,
        paddingBottom: 18,
      );
      const pageSize = Size(360, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      expect(
        metrics.contentWidth,
        320.0,
        reason: 'Content width = 360 - pageMargin.horizontal (40) = 320',
      );
      expect(
        metrics.horizontalInset,
        20.0,
        reason: 'Horizontal inset = (360 - 320) / 2 = 20',
      );
    });

    test('resolve caps at 720 and centers on wide page', () {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingTop: 10,
        paddingRight: 20,
        paddingBottom: 18,
      );
      const pageSize = Size(900, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      // rawWidth = 900 - 40 = 860, capped at 720
      expect(
        metrics.contentWidth,
        720.0,
        reason: 'Raw width (860) capped at maxContentWidth (720)',
      );
      expect(
        metrics.horizontalInset,
        90.0,
        reason: 'Horizontal inset = (900 - 720) / 2 = 90',
      );

      // Verify top inset still uses user margin.
      expect(
        metrics.topInset,
        10.0,
        reason: 'Top inset = pageMargin.top (10) + overlay (0)',
      );
    });
  });

  group('TextPageFactory — width cap & footer margin', () {
    late BookChapter chapter;

    setUp(() {
      chapter = BookChapter(
        bookUrl: 'test://book',
        url: 'test://book/2',
        title: '宽屏测试',
        index: 0,
        chapterSize: 1000,
      );
    });

    test(
      'footer visible with paddingBottom 90 fits fewer lines than paddingBottom 18',
      () async {
        // Content: many short paragraphs to fill pages.
        final paragraphs = List.generate(40, (i) => '第${i + 1}行：阅读正文测试内容。');
        final content = paragraphs.join('\n');

        Future<int> firstPageLineCount(double paddingBottom) async {
          final config = ReadConfig(
            textSize: 20,
            lineSpacing: 1.8,
            paragraphSpacing: 8,
            letterSpacing: 0,
            paddingBottom: paddingBottom,
            showProgress: true,
            showTime: true,
            showBattery: false,
          );
          final factory = TextPageFactory(
            config,
            EffectiveReplaceService.instance,
          );
          try {
            final pages = await factory.createPages(
              chapter,
              content,
              const Size(360, 620),
              bottomSafeArea: 0,
              bottomOverlayHeight: 24,
              topOverlayHeight: 0,
            );
            return pages.isNotEmpty ? pages.first.lines.length : 0;
          } finally {
            factory.dispose();
          }
        }

        final linesWith90 = await firstPageLineCount(90);
        final linesWith18 = await firstPageLineCount(18);

        expect(
          linesWith90,
          lessThan(linesWith18),
          reason:
              'paddingBottom 90 should reserve more bottom space and fit '
              'fewer lines than paddingBottom 18 (got $linesWith90 vs $linesWith18)',
        );
      },
    );

    test('text lines on 900-wide page use capped layout width', () async {
      const content =
          '测试正文内容：这是一段用于测试宽屏排版上限的文字。'
          '在宽屏幕上正文不应无限制横向扩展，而应在720px内排版并居中。';

      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingRight: 20,
        paddingBottom: 18,
      );
      final factory = TextPageFactory(config, EffectiveReplaceService.instance);
      try {
        final pages = await factory.createPages(
          chapter,
          content,
          const Size(900, 620),
          bottomSafeArea: 0,
          bottomOverlayHeight: 0,
          topOverlayHeight: 0,
        );
        expect(pages, isNotEmpty);

        final firstPage = pages.first;
        // Every text line should have layout boxes whose total width
        // does not exceed maxContentWidth (720).
        for (final line in firstPage.lines) {
          if (line.isTitle || line.text.trim().isEmpty) continue;
          if (line.textLayout.isEmpty) continue;

          final textWidth = line.textLayout.last.right;
          expect(
            textWidth,
            lessThanOrEqualTo(720.0),
            reason: 'Text line layout width ($textWidth) should not exceed 720',
          );
        }

        // Also verify the page width is the original 900 (full page).
        expect(firstPage.width, 900.0);

        // Lines should be horizontally positioned for centered content:
        // horizontalInset = (900 - 720) / 2 = 90
        // But line X positions are relative to the content origin,
        // so textLayout boxes should start near 0 (since TextPainter
        // layouts with maxWidth = contentWidth, and the boxes are
        // relative to the painter's coordinate system).
        // The centering is handled at paint time via horizontalInset.
      } finally {
        factory.dispose();
      }
    });
    test('toContentLocalOffset resolves selection on wide page', () async {
      const content = 'TestABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890';

      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingTop: 10,
        paddingRight: 20,
        paddingBottom: 18,
      );
      const pageSize = Size(900, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      // Sanity: margins applied before cap, result centered on wide page.
      // rawWidth = 900 - 40 = 860 → capped 720, inset = (900-720)/2 = 90.
      expect(metrics.contentWidth, 720.0);
      expect(metrics.horizontalInset, 90.0);

      final factory = TextPageFactory(config, EffectiveReplaceService.instance);
      try {
        final pages = await factory.createPages(
          chapter,
          content,
          pageSize,
          bottomSafeArea: 0,
          bottomOverlayHeight: 0,
          topOverlayHeight: 0,
        );
        expect(pages, isNotEmpty);

        final page = pages.first;
        // Find the first non-title content line.
        TextLine? contentLine;
        for (final line in page.lines) {
          if (!line.isTitle &&
              line.text.trim().isNotEmpty &&
              line.textLayout.isNotEmpty) {
            contentLine = line;
            break;
          }
        }
        expect(
          contentLine,
          isNotNull,
          reason: 'Should have at least one content line',
        );

        // getBoxesForSelection on a single-non-breaking-run TextSpan
        // may return a single box covering the whole run. Use a content-local
        // x inside that box and verify the resolved char is the line's first.
        final firstBox = contentLine!.textLayout.first;
        final contentX = (firstBox.left + firstBox.right) / 2;
        final contentY = (contentLine.lineTop + contentLine.lineBottom) / 2;

        // Compute canvas position as the painter would produce it.
        final canvasPosition = Offset(
          contentX + metrics.horizontalInset,
          contentY,
        );

        // Transform canvas → content-local via the public reusable method.
        final contentLocal = metrics.toContentLocalOffset(canvasPosition);

        // Hit-test should resolve the line's first character.
        final resolved = page.getCharIndexAtPosition(contentLocal);
        expect(
          resolved,
          contentLine.lineStart,
          reason:
              'getCharIndexAtPosition should resolve to lineStart '
              '${contentLine.lineStart} after toContentLocalOffset transform, '
              'got $resolved. contentX=$contentX, canvasPosition=$canvasPosition, '
              'contentLocal=$contentLocal',
        );
      } finally {
        factory.dispose();
      }
    });
  });
}

void _expectPagesWithinBounds(
  List<TextPage> pages,
  ReadConfig config,
  Size pageSize, {
  double bottomSafeArea = 0,
  double bottomOverlayHeight = 0,
  double topOverlayHeight = 0,
}) {
  final metrics = ReaderTextLayoutMetrics.resolve(
    config,
    pageSize,
    bottomSafeArea: bottomSafeArea,
    bottomOverlayHeight: bottomOverlayHeight,
    topOverlayHeight: topOverlayHeight,
  );
  final visibleBottom = pageSize.height - metrics.bottomInset;
  const epsilon = 0.5;

  for (final page in pages) {
    for (final line in page.lines) {
      expect(line.lineTop, greaterThanOrEqualTo(metrics.topInset - epsilon));
      expect(line.lineBottom, lessThanOrEqualTo(visibleBottom + epsilon));
      expect(line.lineBottom, greaterThan(line.lineTop));
      if (!line.isTitle && line.text.trim().isNotEmpty) {
        final painter = TextPainter(
          text: line.textSpan,
          textDirection: TextDirection.ltr,
          textAlign: config.textAlign,
          maxLines: 1,
        )..layout(maxWidth: metrics.contentWidth);
        final paintedLineWidths = painter.computeLineMetrics().map(
          (lineMetric) => lineMetric.width,
        );
        for (final paintedLineWidth in paintedLineWidths) {
          expect(
            paintedLineWidth,
            lessThanOrEqualTo(metrics.contentWidth + epsilon),
            reason:
                'Painted line width $paintedLineWidth exceeds content width '
                '${metrics.contentWidth}: ${line.text}',
          );
        }
        painter.dispose();
      }
    }
  }
}
