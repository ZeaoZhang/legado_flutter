import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';
import 'package:legado_ios/services/reading/text_page_factory.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/widgets/reading/text_page_widget.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_path_provider.dart';

/// Minimal TTS service stub — only exists so ReadBookProvider can be
/// constructed.  Should NEVER be used for actual TTS testing.
class _StubTTSService extends TTSService {
  final List<TTSServiceDelegate> delegates = <TTSServiceDelegate>[];

  @override
  bool get isSystemTtsAvailable => true;

  @override
  TTSState get state => TTSState.stopped;

  @override
  bool get isPlaying => false;

  @override
  bool get isPaused => false;

  @override
  bool get isStopped => true;

  @override
  void addDelegate(TTSServiceDelegate delegate) {
    delegates.add(delegate);
  }

  @override
  void removeDelegate(TTSServiceDelegate delegate) {
    delegates.remove(delegate);
  }

  @override
  Future<void> setContent(List<String> content) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}
}

/// Minimal brightness-control stub — only exists so ReadBookProvider can be
/// constructed.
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

Future<void> _createReaderMenuSchema(Database db) async {
  await db.execute('''
    CREATE TABLE books (
      book_url TEXT PRIMARY KEY,
      toc_url TEXT NOT NULL DEFAULT '',
      origin TEXT NOT NULL DEFAULT 'local',
      origin_name TEXT NOT NULL DEFAULT '',
      name TEXT NOT NULL DEFAULT '',
      author TEXT NOT NULL DEFAULT '',
      kind TEXT,
      custom_tag TEXT,
      cover_url TEXT,
      custom_cover_url TEXT,
      intro TEXT,
      custom_intro TEXT,
      charset TEXT,
      type INTEGER NOT NULL DEFAULT 0,
      group_id INTEGER NOT NULL DEFAULT 0,
      latest_chapter_title TEXT,
      latest_chapter_time INTEGER NOT NULL DEFAULT 0,
      last_check_time INTEGER NOT NULL DEFAULT 0,
      last_check_count INTEGER NOT NULL DEFAULT 0,
      total_chapter_num INTEGER NOT NULL DEFAULT 0,
      dur_chapter_title TEXT,
      dur_chapter_index INTEGER NOT NULL DEFAULT 0,
      dur_chapter_pos INTEGER NOT NULL DEFAULT 0,
      dur_chapter_time INTEGER NOT NULL DEFAULT 0,
      can_update INTEGER NOT NULL DEFAULT 1,
      order_num INTEGER NOT NULL DEFAULT 0,
      use_replacement INTEGER NOT NULL DEFAULT 1,
      last_sync_time INTEGER NOT NULL DEFAULT 0,
      variable TEXT,
      toc_rule TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE book_chapters (
      book_url TEXT NOT NULL,
      url TEXT NOT NULL,
      title TEXT NOT NULL,
      index_num INTEGER NOT NULL,
      chapter_size INTEGER NOT NULL DEFAULT 0,
      is_cached INTEGER NOT NULL DEFAULT 0,
      is_volume INTEGER NOT NULL DEFAULT 0,
      base_url TEXT NOT NULL DEFAULT '',
      is_vip INTEGER NOT NULL DEFAULT 0,
      is_pay INTEGER NOT NULL DEFAULT 0,
      resource_url TEXT,
      tag TEXT,
      time INTEGER,
      word_count TEXT,
      start INTEGER,
      end INTEGER,
      start_fragment_id TEXT,
      end_fragment_id TEXT,
      variable TEXT,
      PRIMARY KEY (book_url, index_num)
    )
  ''');
  await db.execute('''
    CREATE TABLE bookmarks (
      time INTEGER PRIMARY KEY,
      book_url TEXT,
      book_name TEXT NOT NULL DEFAULT '',
      book_author TEXT NOT NULL DEFAULT '',
      chapter_index INTEGER NOT NULL DEFAULT 0,
      chapter_pos INTEGER NOT NULL DEFAULT 0,
      chapter_name TEXT NOT NULL DEFAULT '',
      book_text TEXT NOT NULL DEFAULT '',
      content TEXT NOT NULL DEFAULT ''
    )
  ''');
  await db.execute('''
    CREATE TABLE reading_stats (
      book_url TEXT PRIMARY KEY,
      total_read_time INTEGER NOT NULL DEFAULT 0,
      today_read_time INTEGER NOT NULL DEFAULT 0,
      last_read_date INTEGER,
      read_speed INTEGER NOT NULL DEFAULT 0,
      read_chapters INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.execute('''
    CREATE TABLE reading_progress (
      book_url TEXT PRIMARY KEY,
      chapter_index INTEGER NOT NULL DEFAULT 0,
      page_index INTEGER NOT NULL DEFAULT 0,
      character_index INTEGER NOT NULL DEFAULT 0,
      progress REAL NOT NULL DEFAULT 0.0,
      last_read_time INTEGER NOT NULL DEFAULT 0,
      total_read_time INTEGER NOT NULL DEFAULT 0
    )
  ''');
}

Offset _glyphPosition(
  TextLine line,
  int index,
  ReadConfig config,
  ReaderTextLayoutMetrics metrics,
) {
  final painter = TextPainter(
    text: line.textSpan,
    textDirection: TextDirection.ltr,
    textAlign: config.textAlign,
    maxLines: 1,
  );
  try {
    painter.layout(maxWidth: metrics.contentWidth);
    final box = painter
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + 1),
        )
        .first;
    return Offset(
      metrics.leftInset + (box.left + box.right) / 2,
      line.lineTop + (box.top + box.bottom) / 2,
    );
  } finally {
    painter.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory docsDir;
  late Database testDb;
  late ReadBookProvider provider;
  final dbService = DatabaseService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('legado_selection_tmp_');
    docsDir = await Directory.systemTemp.createTemp('legado_selection_docs_');
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: tempDir,
      applicationDocumentsDirectory: docsDir,
    );

    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 3,
      onCreate: (db, version) async {
        await _createReaderMenuSchema(db);
      },
    );
    await dbService.setTestDatabase(testDb);

    final prefs = await SharedPreferences.getInstance();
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
      ttsService: _StubTTSService(),
      readingService: BookReadingService(
        bookRepository: BookRepository(databaseService: dbService),
      ),
    );
  });

  tearDown(() async {
    provider.dispose();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  testWidgets(
    'wide-page long-press resolves content-local coordinates via toContentLocalOffset',
    (tester) async {
      // ── 1. Create a wide page with centered content column ──────────
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingRight: 20,
        paddingTop: 10,
        paddingBottom: 10,
        showTitle: false,
        showProgress: false,
        showTime: false,
        showBattery: false,
      );
      const pageSize = Size(900, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      // Sanity: horizontalInset = (900 - 720) / 2 = 90; contentWidth = 720.
      expect(metrics.contentWidth, 720.0);
      expect(metrics.horizontalInset, 90.0);

      // ── 2. Build a page with the factory ────────────────────────────
      const content = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
      final chapter = BookChapter(
        bookUrl: 'test://selection',
        url: 'test://selection/0',
        title: '选择测试',
        index: 0,
        chapterSize: content.length,
      );

      late final TextPage page;
      await tester.runAsync(() async {
        final factory = TextPageFactory(
          config,
          EffectiveReplaceService.instance,
        );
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
          page = pages.first;
        } finally {
          factory.dispose();
        }
      });

      // ── 3. Find the first non-title content line ────────────────────
      TextLine? contentLine;
      int lineIndex = -1;
      for (int i = 0; i < page.lines.length; i++) {
        final line = page.lines[i];
        if (!line.isTitle &&
            line.text.trim().isNotEmpty &&
            line.textLayout.isNotEmpty) {
          contentLine = line;
          lineIndex = i;
          break;
        }
      }
      expect(
        contentLine,
        isNotNull,
        reason: 'Should have at least one non-title content line',
      );

      // ── 4. Pick a mid-line character and compute canvas position ────
      // Pick a character ~30% into the line so it is well inside the
      // content column, not at the glyph edge.
      final midIdx = (contentLine!.text.length * 0.3).round();
      final canvasPosition = _glyphPosition(
        contentLine,
        midIdx,
        config,
        metrics,
      );

      // Expected character index — the global index of the glyph at midIdx.
      final expectedCharIndex = contentLine.lineStart + midIdx;

      // ── 5. Mount TextPageWidget + provider, trigger long-press ──────
      await tester.binding.setSurfaceSize(const Size(900, 620));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider<ReadBookProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: TextPageWidget(
                page: page,
                config: config,
                horizontalInset: metrics.horizontalInset,
                contentWidth: metrics.contentWidth,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Confirm no selection before gesture.
      expect(provider.selectionStart, isNull);
      expect(provider.selectionEnd, isNull);
      expect(provider.hasSelection, isFalse);

      // Trigger onLongPressStart at the canvas position.
      final gesture = await tester.startGesture(canvasPosition);
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();

      // ── 6. Assert selection resolved to the correct character ───────
      expect(
        provider.selectionStart,
        isNotNull,
        reason: 'Long-press should set selectionStart',
      );
      expect(
        provider.selectionEnd,
        isNotNull,
        reason: 'Long-press should set selectionEnd',
      );

      // Verify the selection is within the line's character range.
      final lineStart = contentLine.lineStart;
      final lineEnd = contentLine.lineEnd;
      expect(
        provider.selectionStart!,
        greaterThanOrEqualTo(lineStart),
        reason: 'selectionStart should be >= lineStart $lineStart',
      );
      expect(
        provider.selectionStart!,
        lessThanOrEqualTo(lineEnd),
        reason: 'selectionStart should be <= lineEnd $lineEnd',
      );
      expect(
        provider.selectionEnd!,
        greaterThanOrEqualTo(lineStart),
        reason: 'selectionEnd should be >= lineStart $lineStart',
      );
      expect(
        provider.selectionEnd!,
        lessThanOrEqualTo(lineEnd),
        reason: 'selectionEnd should be <= lineEnd $lineEnd',
      );

      // The selection should NOT land in the PREVIOUS line's range (if any).
      if (lineIndex > 0) {
        final prevLine = page.lines[lineIndex - 1];
        if (!prevLine.isTitle && prevLine.text.trim().isNotEmpty) {
          expect(
            provider.selectionStart!,
            greaterThan(prevLine.lineEnd),
            reason:
                'selectionStart should not be in previous line range '
                '${prevLine.lineStart}..${prevLine.lineEnd}',
          );
        }
      }

      // Best-effort precise assertion: the selected char should be close to
      // the expected index (allow ±1 for font-dependent glyph width variance).
      expect(
        (provider.selectionStart! - expectedCharIndex).abs(),
        lessThanOrEqualTo(1),
        reason:
            'selectionStart $expectedCharIndex'
            '${provider.selectionStart} should be within ±1 of expected '
            '$expectedCharIndex (midIdx=$midIdx, canvasX=${canvasPosition.dx})',
      );
      expect(provider.hasSelection, isTrue);
      expect(
        provider.getSelectedText(),
        contentLine.text.substring(midIdx, midIdx + 1),
      );
      expect(provider.selectionEnd, expectedCharIndex + 1);
      await tester.tapAt(canvasPosition);
      await tester.pump();
      expect(provider.hasSelection, isFalse);
      expect(provider.getSelectedText(), isEmpty);
      expect(provider.selectionStart, isNull);
      expect(provider.selectionEnd, isNull);
    },
  );

  testWidgets(
    'wide-page backwards drag crosses paragraphs and preserves the displayed text',
    (tester) async {
      final config = ReadConfig(
        textSize: 20,
        lineSpacing: 1.8,
        paragraphSpacing: 0,
        letterSpacing: 0,
        paddingLeft: 20,
        paddingRight: 20,
        paddingTop: 10,
        paddingBottom: 10,
        showTitle: false,
        showProgress: false,
        showTime: false,
        showBattery: false,
      );
      const pageSize = Size(900, 620);
      final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

      const content = 'ABCDEFGHIJKLM\nNOPQRSTUVWXYZ';
      final chapter = BookChapter(
        bookUrl: 'test://selection2',
        url: 'test://selection2/0',
        title: '拖选测试',
        index: 0,
        chapterSize: content.length,
      );

      late final TextPage page;
      await tester.runAsync(() async {
        final factory = TextPageFactory(
          config,
          EffectiveReplaceService.instance,
        );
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
          page = pages.first;
        } finally {
          factory.dispose();
        }
      });

      final lines = page.lines
          .where((line) => !line.isTitle && line.text.trim().isNotEmpty)
          .toList();
      final first = lines.first;
      final last = lines.last;
      final startIdx = last.text.length - 1;
      final endIdx = first.text.indexOf('D');
      final startCanvasPos = _glyphPosition(last, startIdx, config, metrics);
      final endCanvasPos = _glyphPosition(first, endIdx, config, metrics);

      await tester.binding.setSurfaceSize(const Size(900, 620));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider<ReadBookProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: TextPageWidget(
                page: page,
                config: config,
                horizontalInset: metrics.horizontalInset,
                contentWidth: metrics.contentWidth,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Long-press + drag to update selection.
      final gesture = await tester.startGesture(startCanvasPos);
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.moveTo(endCanvasPos);
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        provider.selectionStart,
        isNotNull,
        reason: 'Long-press + drag should set selectionStart',
      );
      expect(
        provider.selectionEnd,
        isNotNull,
        reason: 'Long-press + drag should set selectionEnd',
      );

      expect(provider.hasSelection, isTrue);
      expect(provider.selectionStart, first.lineStart + endIdx);
      expect(provider.selectionEnd, last.lineEnd + 1);
      expect(
        provider.getSelectedText(),
        '${first.text.substring(endIdx)}\n${last.text}',
      );
      provider.clearSelection();
      await tester.pump();
      expect(provider.hasSelection, isFalse);
      expect(provider.getSelectedText(), isEmpty);
    },
  );

  testWidgets('asymmetric wide-page long-press uses leftInset not center inset', (
    tester,
  ) async {
    // ── 1. Asymmetric margins: left=60, right=20 ────────────────────
    final config = ReadConfig(
      textSize: 20,
      lineSpacing: 1.8,
      paragraphSpacing: 0,
      letterSpacing: 0,
      paddingLeft: 60,
      paddingRight: 20,
      paddingTop: 10,
      paddingBottom: 10,
      showTitle: false,
      showProgress: false,
      showTime: false,
      showBattery: false,
    );
    const pageSize = Size(1024, 768);
    final metrics = ReaderTextLayoutMetrics.resolve(config, pageSize);

    // rawWidth = 1024 - 80 = 944, excess = 224, half = 112
    // leftInset = 60 + 112 = 172, rightInset = 20 + 112 = 132
    expect(metrics.contentWidth, 720.0);
    expect(metrics.leftInset, 172.0);
    expect(metrics.rightInset, 132.0);
    expect(metrics.horizontalInset, 132.0); // min alias
    expect(metrics.leftInset, greaterThan(metrics.horizontalInset));

    // ── 2. Build a page ─────────────────────────────────────────────
    const content = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
    final chapter = BookChapter(
      bookUrl: 'test://asym',
      url: 'test://asym/0',
      title: '不对称选择测试',
      index: 0,
      chapterSize: content.length,
    );
    late final TextPage page;
    await tester.runAsync(() async {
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
        page = pages.first;
      } finally {
        factory.dispose();
      }
    });

    // ── 3. Find content line and compute position ────────────────────
    TextLine? cl;
    for (int i = 0; i < page.lines.length; i++) {
      final l = page.lines[i];
      if (!l.isTitle && l.text.trim().isNotEmpty && l.textLayout.isNotEmpty) {
        cl = l;
        break;
      }
    }
    expect(cl, isNotNull);

    final midIdx = (cl!.text.length * 0.3).round();
    // USE leftInset (172), NOT horizontalInset (132).
    final canvasPosition = _glyphPosition(cl, midIdx, config, metrics);
    final expectedCharIndex = cl.lineStart + midIdx;

    // ── 4. Mount with leftInset ─────────────────────────────────────
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<ReadBookProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: TextPageWidget(
              page: page,
              config: config,
              horizontalInset: metrics.leftInset,
              contentWidth: metrics.contentWidth,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(provider.selectionStart, isNull);
    final gesture = await tester.startGesture(canvasPosition);
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(provider.selectionStart, isNotNull);
    expect(provider.selectionEnd, isNotNull);
    expect(
      (provider.selectionStart! - expectedCharIndex).abs(),
      lessThanOrEqualTo(1),
      reason:
          'Asymmetric leftInset selection must resolve to expected char $expectedCharIndex',
    );
  });
}
