import 'dart:convert';
import 'dart:io';

// Use the plugin's platform interface to avoid native battery calls in this test.
// ignore: depend_on_referenced_packages
import 'package:battery_plus_platform_interface/battery_plus_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/reader_page.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/services/purchase/reading_presets.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:legado_ios/widgets/reading/text_page_widget.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_path_provider.dart';

void main() {
  final databaseService = DatabaseService.instance;
  late Book book;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('reader_scroll_');
    addTearDown(() => directory.delete(recursive: true));
    final originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: directory,
      applicationDocumentsDirectory: directory,
    );
    addTearDown(() => PathProviderPlatform.instance = originalPaths);
    final originalBattery = BatteryPlatform.instance;
    BatteryPlatform.instance = _Battery();
    addTearDown(() => BatteryPlatform.instance = originalBattery);

    final db = await openDatabase(inMemoryDatabasePath);
    addTearDown(() async {
      databaseService.clearTestDatabase();
      await db.close();
    });
    await databaseService.recreateSchemaForTest(db);
    await databaseService.setTestDatabase(db);

    SharedPreferences.setMockInitialValues({
      'read_config': jsonEncode(
        ReadConfig.defaultConfig
            .copyWith(pageAnim: PageFlipAnimation.scroll.index)
            .toJson(),
      ),
    });
    final file = File('${directory.path}/scroll.txt');
    await file.writeAsString(
      [
        for (var chapter = 1; chapter <= 2; chapter++) ...[
          '第$chapter章',
          for (var i = 1; i <= 80; i++)
            '第$i段。雨沿着旧码头的石阶向下流，远处的灯塔亮了一次。巡夜人记下潮水到达的刻度，等下一班船靠岸。',
        ],
      ].join('\n'),
    );
    book = Book(
      bookUrl: file.path,
      tocUrl: file.path,
      origin: 'local',
      originName: '本地',
      name: '滚动阅读位置',
      author: '测试作者',
      type: 0,
      totalChapterNum: 2,
      durChapterPos: 400,
      tocRule: r'^第\d+章$',
    );
    await BookRepository(
      databaseService: databaseService,
    ).insertOrUpdateBook(book);
  });

  // Pump the same widget zone as the reader's serialized preference writes
  // while allowing the native SQLite rule lookup to finish.
  Future<T> settleReader<T>(WidgetTester tester, Future<T> work) async {
    var done = false;
    final result = work.whenComplete(() => done = true);
    for (var i = 0; i < 200 && !done; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(done, isTrue, reason: 'Reader operation stalled');
    return result;
  }

  Future<void> mountReader(WidgetTester tester) async {
    final sources = BookSourceRepository(databaseService: databaseService);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<BookSourceRepository>.value(value: sources),
          Provider<BookSourceService>(
            create: (_) => BookSourceService(sources),
          ),
          Provider<BookmarkRepository>(
            create: (_) => BookmarkRepository(databaseService: databaseService),
          ),
          Provider<ReadingStatsRepository>(
            create: (_) =>
                ReadingStatsRepository(databaseService: databaseService),
          ),
          Provider<PreloadService>(create: (_) => _UnusedPreloader()),
        ],
        child: MaterialApp(home: ReaderPage(book: book)),
      ),
    );
  }

  testWidgets('scroll saves the first visible line across reader disposal', (
    tester,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('reader.guide.scroll', true);
    await tester.binding.setSurfaceSize(const Size(360, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final viewport = find.byType(ListView);
    Future<ReadBookProvider> open() async {
      await mountReader(tester);
      for (var i = 0; i < 200 && viewport.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      return tester.element(viewport).read<ReadBookProvider>();
    }

    Future<void> close() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await settleReader(tester, BookReadingService.waitForProgressWrites());
      await tester.pump();
    }

    try {
      final reader = await open();
      final controller = tester.widget<ListView>(viewport).controller!;
      final height = tester.getSize(viewport).height;
      final page = reader.currentPages[3];
      final line = page.lines.firstWhere((line) => line.lineTop > 120);
      final db = await databaseService.database;
      await tester.runAsync(() async {
        await db.execute('CREATE TEMP TABLE saved_offsets (pos INTEGER)');
        await db.execute('''
          CREATE TEMP TRIGGER record_scroll AFTER UPDATE OF dur_chapter_pos ON books
          BEGIN
            INSERT INTO saved_offsets VALUES (NEW.dur_chapter_pos);
          END
        ''');
      });
      final scroll = controller.animateTo(
        3 * height + line.lineTop - 2,
        duration: const Duration(milliseconds: 600),
        curve: Curves.linear,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(reader.currentPageIndex, 2);
      await tester.pumpAndSettle();
      await scroll;
      await tester.pump();
      expect(reader.currentPageIndex, 3);
      await settleReader(tester, BookReadingService.waitForProgressWrites());
      final writes = await tester.runAsync(() => db.query('saved_offsets'));
      expect(writes?.map((row) => row['pos']), [line.lineStart]);
      await close();
      final saved = await tester.runAsync(
        () => BookRepository(
          databaseService: databaseService,
        ).getBookByUrl(book.bookUrl),
      );
      expect(saved?.durChapterPos, line.lineStart);
      final restored = await open();
      expect(restored.currentPageIndex, 3);
      expect(
        tester.getTopLeft(viewport).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('第1章')).dy),
      );
      final scrolling = tester.widget<ListView>(viewport).controller!;
      expect(scrolling.offset, closeTo(3 * height + line.lineTop, 1));
      // Jumping explicitly to the same page must clear the in-page anchor.
      restored.jumpToPage(3);
      await tester.pumpAndSettle();
      expect(scrolling.offset, closeTo(3 * height, 1));
      await close();
      final jumped = await tester.runAsync(
        () => BookRepository(
          databaseService: databaseService,
        ).getBookByUrl(book.bookUrl),
      );
      expect(jumped?.durChapterPos, page.textStart);
    } finally {
      await close();
      RuleJsExecutor.instance.dispose();
    }
  });

  testWidgets('preset apply and undo align the current text in the viewport', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 1800));
    tester.view.padding = const FakeViewPadding(top: 72, bottom: 48);
    addTearDown(tester.view.resetPadding);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mountReader(tester);

    TextPageWidget? visiblePage() {
      final viewport = find.byType(ListView);
      if (viewport.evaluate().isEmpty) return null;
      final leadingEdge = tester.getTopLeft(viewport).dy + 1;
      for (final element in find.byType(TextPageWidget).evaluate()) {
        final box = element.renderObject! as RenderBox;
        final top = box.localToGlobal(Offset.zero).dy;
        if (top <= leadingEdge && top + box.size.height > leadingEdge) {
          return element.widget as TextPageWidget;
        }
      }
      return null;
    }

    Future<void> waitForVisiblePage(
      bool Function(TextPageWidget) matches, {
      VoidCallback? onFrame,
    }) async {
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (DateTime.now().isBefore(deadline)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        onFrame?.call();
        final page = visiblePage();
        if (page != null && matches(page)) return;
      }
      fail(
        'Did not show the page for offset ${book.durChapterPos}; visible: ${visiblePage()?.page}',
      );
    }

    try {
      var showedEmptyState = false;
      final firstLayouts = <Object>{};
      await waitForVisiblePage(
        (widget) {
          firstLayouts.add(widget.page);
          return widget.page.pageIndex == 0 &&
              widget.page.height ==
                  tester.getSize(find.byType(ListView)).height &&
              widget.page.textEnd >= book.durChapterPos;
        },
        onFrame: () =>
            showedEmptyState |= find.text('暂无内容').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      firstLayouts.add(visiblePage()!.page);
      expect(
        firstLayouts,
        hasLength(1),
        reason: 'paginate directly inside SafeArea',
      );
      expect(
        showedEmptyState,
        isFalse,
        reason: 'hide empty state while opening',
      );
      tester.view.resetPadding();
      expect(find.text('滚动阅读手势'), findsOneWidget);
      await tester.tap(find.text('跳过'));
      await tester.pumpAndSettle();
      expect(find.text('第1章'), findsOneWidget);
      expect(find.text(book.name), findsNothing);
      await tester.binding.setSurfaceSize(const Size(360, 420));
      await waitForVisiblePage(
        (widget) =>
            widget.page.pageIndex > 0 &&
            widget.page.height <= 420 &&
            widget.page.textStart <= book.durChapterPos &&
            widget.page.textEnd >= book.durChapterPos,
      );
      final persisted = await tester.runAsync(
        () => BookRepository(
          databaseService: databaseService,
        ).getBookByUrl(book.bookUrl),
      );
      expect(persisted?.durChapterPos, book.durChapterPos);

      final provider = tester
          .element(find.byType(ListView))
          .read<ReadBookProvider>();
      await tester.tapAt(tester.getCenter(find.byType(ListView)));
      await tester.pump();
      expect(provider.showMenu, isTrue);
      provider.hideAllMenus();
      await tester.pump();
      const targetIndex = 4;
      expect(provider.currentPageIndex, isNot(targetIndex));
      expect(provider.currentPages.length, greaterThan(targetIndex));
      // The progress slider uses the same explicit navigation command.
      await tester.runAsync(() async => provider.jumpToPage(targetIndex));
      await waitForVisiblePage(
        (widget) => widget.page.pageIndex == targetIndex,
      );
      expect(provider.currentPageIndex, targetIndex);
      final viewport = find.byType(ListView);
      final controller = tester.widget<ListView>(viewport).controller!;
      final offset = controller.offset + 60;
      controller.jumpTo(offset);
      await tester.pump();
      expect(
        controller.offset,
        offset,
        reason: 'passive scroll must not snap to the page start',
      );

      int firstFullyVisibleOffset() {
        final pageHeight = tester.getSize(viewport).height;
        final page = visiblePage()!.page;
        final localTop = controller.offset - page.pageIndex * pageHeight;
        return page.lines
            .firstWhere((line) => !line.isTitle && line.lineTop >= localTop)
            .lineStart;
      }

      Future<void> expectAlignedText(int anchor, int chapterIndex) async {
        await waitForVisiblePage(
          (view) =>
              view.page.chapterIndex == chapterIndex &&
              view.page.textStart <= anchor &&
              view.page.textEnd >= anchor,
        );
        final page = visiblePage()!.page;
        final line = page.lines.lastWhere(
          (line) => !line.isTitle && line.lineStart <= anchor,
        );
        expect(line.lineTop, greaterThan(1));
        final pageView = find.byWidgetPredicate(
          (widget) => widget is TextPageWidget && identical(widget.page, page),
        );
        final visibleLineY = tester.getTopLeft(pageView).dy + line.lineTop;
        expect(
          visibleLineY,
          closeTo(tester.getTopLeft(viewport).dy, 1),
          reason: 'reflow should align the anchored line with the viewport',
        );
        expect(provider.currentChapterIndex, chapterIndex);
      }

      final firstVisible = firstFullyVisibleOffset();
      final original = provider.readConfig;
      final large = ReadingPresets.snapshot(original.copyWith(textSize: 29));
      expect(
        await settleReader(tester, provider.applyTypography(large)),
        isTrue,
      );
      await expectAlignedText(firstVisible, 0);
      expect(provider.readConfig.textSize, 29);
      final next = provider.currentPageIndex + 2;
      await tester.runAsync(() async => provider.jumpToPage(next));
      await waitForVisiblePage((view) => view.page.pageIndex == next);
      expect(
        controller.offset,
        closeTo(next * tester.getSize(viewport).height, 1),
        reason: 'explicit navigation should align the page start',
      );

      await settleReader(tester, provider.jumpToChapter(1));
      await waitForVisiblePage((view) => view.page.chapterIndex == 1);
      expect(find.text('第2章'), findsOneWidget);
      expect(find.text('第1章'), findsNothing);
      await tester.runAsync(() async => provider.jumpToPage(targetIndex));
      await waitForVisiblePage((view) => view.page.pageIndex == targetIndex);
      controller.jumpTo(controller.offset + 120);
      await tester.pump();
      final later = firstFullyVisibleOffset();
      expect(await settleReader(tester, provider.undoTypography()), isTrue);
      await expectAlignedText(later, 1);
      expect(provider.canUndoTypography, isFalse);
      expect(provider.readConfig.textSize, original.textSize);
      await settleReader(
        tester,
        provider.updateAnimationType(PageFlipAnimation.none),
      );
      await tester.pumpAndSettle();
      expect(find.text('翻页阅读手势'), findsOneWidget);
      await tester.tap(find.text('开始阅读'));
      await tester.pumpAndSettle();
      expect(
        await settleReader(tester, provider.applyTypography(large)),
        isTrue,
      );
      await tester.pumpAndSettle();
      final visible = tester
          .widget<TextPageWidget>(find.byType(TextPageWidget))
          .page;
      expect(later, inInclusiveRange(visible.textStart, visible.textEnd));
      expect(visible.chapterIndex, 1);
      expect(find.text('第2章'), findsOneWidget);
      await tester.runAsync(() => provider.nextPage());
      final advanced = provider.currentPage!.textStart;
      expect(await settleReader(tester, provider.undoTypography()), isTrue);
      await tester.pumpAndSettle();
      final restored = tester
          .widget<TextPageWidget>(find.byType(TextPageWidget))
          .page;
      expect(advanced, inInclusiveRange(restored.textStart, restored.textEnd));
      expect(restored.chapterIndex, 1);
      expect(find.text('翻页阅读手势'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      RuleJsExecutor.instance.dispose();
      // Drain the SQLite write started by the reader's dispose handler.
      await tester.runAsync(
        () => databaseService.database.then((db) => db.rawQuery('SELECT 1')),
      );
      await tester.pump();
    }
  });
}

class _Battery extends BatteryPlatform {
  @override
  Future<int> get batteryLevel async => 100;

  @override
  Stream<BatteryState> get onBatteryStateChanged => const Stream.empty();
}

// The text reader doesn't preload online content for a local TXT.
class _UnusedPreloader implements PreloadService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
