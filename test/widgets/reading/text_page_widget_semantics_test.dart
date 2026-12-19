
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/widgets/reading/text_page_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ReadBookProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final dbService = DatabaseService.instance;
    provider = ReadBookProvider(
      readingStatsRepository: ReadingStatsRepository(
        databaseService: dbService,
      ),
      effectiveReplaceService: EffectiveReplaceService.instance,
      bookmarkService: BookmarkService(
        bookmarkRepository: BookmarkRepository(databaseService: dbService),
      ),
      configService: ReadConfigManager(sharedPreferences: prefs),
      brightnessService: _StubBrightnessControlService(),
      ttsService: TTSService(),
      readingService: BookReadingService(),
    );
  });

  tearDown(() => provider.dispose());

  group('painted page semantics', () {
    testWidgets('announces title once and joins visual lines by paragraph', (
      tester,
    ) async {
      final page = _page(
        title: '第一章 起风',
        lines: const [
          _TestLine('第一章 起风', isTitle: true),
          _TestLine('窗外有风，'),
          _TestLine('书页轻响。', isParagraphEnd: true),
          _TestLine('灯影微微摇晃。', isParagraphEnd: true),
        ],
      );

      final label = await _semanticsLabel(
        tester,
        provider: provider,
        page: page,
        footerMetaText: '80%  22:57',
      );

      expect(
        label,
        '第一章 起风\n'
        '窗外有风，书页轻响。\n'
        '灯影微微摇晃。\n'
        '80%  22:57\n'
        '第 1 页',
      );
      expect(RegExp('第一章 起风').allMatches(label), hasLength(1));
    });

    testWidgets('preserves a real empty paragraph', (tester) async {
      final page = _page(
        title: '第二章',
        lines: const [
          _TestLine('第二章', isTitle: true),
          _TestLine('第一段。', isParagraphEnd: true),
          _TestLine('', isParagraphEnd: true),
          _TestLine('第三段。', isParagraphEnd: true),
        ],
      );

      final label = await _semanticsLabel(
        tester,
        provider: provider,
        page: page,
      );

      expect(label, '第二章\n第一段。\n\n第三段。\n第 1 页');
    });

    testWidgets('preserves an English word boundary across visual lines', (
      tester,
    ) async {
      final page = _page(
        title: 'Chapter One',
        lines: const [
          _TestLine('Chapter One', isTitle: true),
          _TestLine('The quiet '),
          _TestLine('reader waits.', isParagraphEnd: true),
        ],
      );

      final label = await _semanticsLabel(
        tester,
        provider: provider,
        page: page,
      );

      expect(label, 'Chapter One\nThe quiet reader waits.\n第 1 页');
    });

    testWidgets('announces the chapter title on a non-first page', (
      tester,
    ) async {
      final page = _page(
        title: '第三章 远行',
        pageIndex: 1,
        totalPages: 4,
        lines: const [
          _TestLine('承接上一页，'),
          _TestLine('他继续前行。', isParagraphEnd: true),
        ],
      );

      final label = await _semanticsLabel(
        tester,
        provider: provider,
        page: page,
      );

      expect(label, '第三章 远行\n承接上一页，他继续前行。\n第 2 页');
    });

    testWidgets('omits an empty title without a leading pause', (tester) async {
      final page = _page(
        title: '   ',
        pageIndex: 2,
        totalPages: 3,
        lines: const [_TestLine('无标题正文。', isParagraphEnd: true)],
      );

      final label = await _semanticsLabel(
        tester,
        provider: provider,
        page: page,
        footerMetaText: '100%',
      );

      expect(label, '无标题正文。\n100%\n第 3 页');
    });

    testWidgets('does not animate edge body text independently', (tester) async {
      final page = _page(
        title: '第四章 清晨',
        lines: const [
          _TestLine('第四章 清晨', isTitle: true),
          _TestLine('上缘正文。', isParagraphEnd: true),
          _TestLine('中间正文。', isParagraphEnd: true),
        ],
      );

      await _semanticsLabel(tester, provider: provider, page: page);
      final initialPainter = _textPagePainter(tester);
      await tester.pump(const Duration(milliseconds: 180));

      expect(identical(_textPagePainter(tester), initialPainter), isTrue);
    });
  });
}


TextPagePainter _textPagePainter(WidgetTester tester) {
  final customPaint = tester.widget<CustomPaint>(
    find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is TextPagePainter,
    ),
  );
  return customPaint.painter! as TextPagePainter;
}

Future<String> _semanticsLabel(
  WidgetTester tester, {
  required ReadBookProvider provider,
  required TextPage page,
  String footerMetaText = '',
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<ReadBookProvider>.value(
      value: provider,
      child: MaterialApp(
        home: TextPageWidget(
          page: page,
          config: ReadConfig.defaultConfig,
          footerMetaText: footerMetaText,
        ),
      ),
    ),
  );

  return tester.getSemantics(find.byType(TextPageWidget)).label;
}

TextPage _page({
  required String title,
  required List<_TestLine> lines,
  int pageIndex = 0,
  int totalPages = 3,
}) {
  var textOffset = 0;
  var lineTop = 20.0;
  final textLines = lines.map((line) {
    final text = line.text;
    final lineStart = line.isTitle ? -1 : textOffset;
    final lineEnd = line.isTitle ? -1 : textOffset + text.length - 1;
    final textLine = TextLine(
      textSpan: TextSpan(text: text),
      textLayout: const <TextBox>[],
      lineTop: lineTop,
      lineBottom: lineTop + 24,
      lineStart: lineStart,
      lineEnd: lineEnd,
      isTitle: line.isTitle,
      isParagraphEnd: line.isParagraphEnd,
      height: 24,
    );
    if (!line.isTitle) {
      textOffset += text.length;
    }
    lineTop += 28;
    return textLine;
  }).toList();

  return TextPage(
    title: title,
    pageIndex: pageIndex,
    totalPages: totalPages,
    chapterIndex: 0,
    chapterTitle: title,
    width: 320,
    height: 480,
    textStart: 0,
    textEnd: textOffset,
    lines: textLines,
  );
}

class _TestLine {
  final String text;
  final bool isTitle;
  final bool isParagraphEnd;

  const _TestLine(
    this.text, {
    this.isTitle = false,
    this.isParagraphEnd = false,
  });
}

class _StubBrightnessControlService implements BrightnessControlService {
  @override
  Future<void> applyPreset(BrightnessPreset preset) async {}

  @override
  Future<double> getCurrentBrightness() async => 0.5;

  @override
  Future<double> getSystemBrightness() async => 0.5;

  @override
  Future<bool> hasApplicationBrightness() async => false;

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<void> setBrightness(double brightness) async {}

  @override
  Future<void> smoothSetBrightness(
    double targetBrightness, {
    Duration? duration,
  }) async {}
}
