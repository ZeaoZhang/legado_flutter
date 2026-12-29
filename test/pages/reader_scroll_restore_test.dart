import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Use the plugin's platform interface to avoid native battery calls in this test.
// ignore: depend_on_referenced_packages
import 'package:battery_plus_platform_interface/battery_plus_platform_interface.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:legado_ios/services/font_loader_service.dart';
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

  Future<void> mountReader(
    WidgetTester tester, {
    bool cupertinoRoute = false,
  }) async {
    final sources = BookSourceRepository(databaseService: databaseService);
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SharedPreferences>.value(value: preferences),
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
          Provider<FontLoaderService>(create: (_) => FontLoaderService()),
        ],
        child: MaterialApp(
          home: cupertinoRoute
              ? const Scaffold(body: Text('书架'))
              : ReaderPage(book: book),
        ),
      ),
    );
    if (cupertinoRoute) {
      Navigator.of(
        tester.element(find.text('书架')),
      ).push(CupertinoPageRoute<void>(builder: (_) => ReaderPage(book: book)));
    }
  }

  Future<ReadBookProvider> waitForReader(WidgetTester tester) async {
    final viewport = find.byType(ListView);
    for (var i = 0; i < 200 && viewport.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    return tester.element(viewport).read<ReadBookProvider>();
  }

  Future<ReadBookProvider> openScrollReader(
    WidgetTester tester, {
    bool cupertinoRoute = false,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('reader.guide.scroll', true);
    await mountReader(tester, cupertinoRoute: cupertinoRoute);
    return waitForReader(tester);
  }

  Future<void> closeReader(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settleReader(tester, BookReadingService.waitForProgressWrites());
    await tester.pump();
  }

  Future<void> waitForStyle(WidgetTester tester, Brightness brightness) async {
    for (
      var i = 0;
      i < 100 &&
          SystemChrome.latestStyle?.statusBarIconBrightness != brightness;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, brightness);
  }

  testWidgets('打开夜间阅读页时首帧直接使用保存的纸色', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final night = ReadConfig.darkConfig.copyWith(
      pageAnim: PageFlipAnimation.scroll.index,
    );
    await prefs.setString('read_config', jsonEncode(night.toJson()));
    await prefs.setBool('reader.guide.scroll', true);
    await mountReader(tester);
    try {
      Color? background() =>
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor;
      expect(background(), night.backgroundColor);
      await waitForReader(tester);
      expect(background(), night.backgroundColor);
    } finally {
      await closeReader(tester);
      RuleJsExecutor.instance.dispose();
    }
  });

  testWidgets(
    '开书不改亮度，手调后退出并快速重进恢复实际亮度而非插件旧值',
    (tester) async {
      const channel = MethodChannel('github.com/aaassseee/screen_brightness');
      // iOS 的 reset 会写回插件缓存的亮度，它可能与当前实际亮度不同。
      var screen = 0.24;
      var cached = 0.78;
      var custom = false;
      var animate = true;
      final changes = <double>[];
      final allowReset = Completer<void>();
      void display(double value) {
        changes.add(value);
        if (animate) {
          Future<void>.delayed(
            const Duration(seconds: 1),
            () => screen = value,
          );
        } else {
          screen = value;
        }
      }

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        switch (call.method) {
          case 'getApplicationScreenBrightness':
            return screen;
          case 'hasApplicationScreenBrightnessChanged':
            return custom;
          case 'isAnimate':
            return animate;
          case 'setAnimate':
            animate = call.arguments['isAnimate'] as bool;
          case 'getSystemScreenBrightness':
            return cached;
          case 'setSystemScreenBrightness':
            cached = call.arguments['brightness'] as double;
            if (!custom) display(cached);
          case 'resetApplicationScreenBrightness':
            await allowReset.future;
            custom = false;
            display(cached);
          case 'setApplicationScreenBrightness':
            custom = true;
            display(call.arguments['brightness'] as double);
        }
        return null;
      });
      try {
        await openScrollReader(tester);
        expect(screen, 0.24);
        await closeReader(tester);
        final reader = await openScrollReader(tester);
        expect(screen, 0.24);
        await reader.loadReaderBrightness();
        expect(reader.readerBrightness, 0.24);
        expect(screen, 0.24);
        expect(changes, isEmpty);
        await reader.updateReaderBrightness(0.36);
        expect(screen, 0.36);
        await reader.updateReaderBrightness(0.47);
        await closeReader(tester);
        final reopened = await openScrollReader(tester);
        final loading = reopened.loadReaderBrightness();
        await tester.pump();
        allowReset.complete();
        await loading;
        expect(reopened.readerBrightness, 0.24);
        expect(reopened.hasReaderBrightness, isFalse);
        expect(changes, [0.36, 0.47, 0.24]);
        await tester.pump(const Duration(seconds: 1));
        expect(screen, 0.24);
        expect(animate, isTrue);
        await closeReader(tester);
      } finally {
        if (!allowReset.isCompleted) allowReset.complete();
        RuleJsExecutor.instance.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('状态栏图标跟随阅读纸色，不受应用主题限制', (tester) async {
    final reader = await openScrollReader(tester);
    try {
      expect(
        SystemChrome.latestStyle?.statusBarIconBrightness,
        Brightness.dark,
      );
      await tester.tapAt(tester.getCenter(find.byType(ListView)));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('reader-menu-action-day-night'));
      await tester.tap(toggle);
      await waitForStyle(tester, Brightness.light);
      expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.dark);
      await tester.tap(toggle);
      await waitForStyle(tester, Brightness.dark);
      expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);
    } finally {
      await closeReader(tester);
      RuleJsExecutor.instance.dispose();
    }
  });

  testWidgets(
    'iOS 左缘滑动逐层关闭菜单、搜索和选区，正文保留路由侧滑',
    (tester) async {
      final reader = await openScrollReader(tester, cupertinoRoute: true);
      try {
        await tester.runAsync(() async => reader.jumpToPage(0));
        await tester.pumpAndSettle();

        Future<void> tapKey(String key) async {
          final target = find.byKey(ValueKey(key));
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        Future<void> back({double distance = 160}) async {
          await tester.timedDragFrom(
            const Offset(2, 300),
            Offset(distance, 0),
            const Duration(milliseconds: 240),
          );
          await tester.pumpAndSettle();
          expect(reader.currentPageIndex, 0);
          expect(find.byType(ReaderPage), findsOneWidget);
        }

        await tester.tapAt(tester.getCenter(find.byType(ListView)));
        await tester.pumpAndSettle();
        await tapKey('reader-menu-action-settings');
        await tapKey('reader-settings-open-spacing');
        await tapKey('reader-font-picker-button');
        await back(distance: 30);
        expect(find.text('下一组'), findsOneWidget);
        await back();
        expect(
          find.byKey(const ValueKey('reader-font-picker-button')),
          findsOneWidget,
        );
        await back();
        expect(
          find.byKey(const ValueKey('reader-settings-open-spacing')),
          findsOneWidget,
        );
        await back();
        expect(reader.showMenu, isTrue);

        await tapKey('reader-menu-action-read-aloud');
        final play = find.byKey(
          const ValueKey('reader-read-aloud-play-button'),
        );
        expect(play, findsOneWidget);
        await tapKey('reader-aloud-options');
        expect(play, findsNothing);
        expect(find.text('语速'), findsOneWidget);
        await back();
        expect(play, findsOneWidget);
        await back();
        expect(play, findsNothing);
        await tapKey('reader-menu-action-more');
        expect(find.text('更多操作'), findsOneWidget);
        await tapKey('reader-more-maintenance');
        expect(find.text('更多操作'), findsNothing);
        await back();
        expect(find.text('更多操作'), findsOneWidget);
        await back();
        expect(find.text('更多操作'), findsNothing);
        await back();
        expect(reader.showMenu, isFalse);

        Future<void> selectText() async {
          final finder = find.byWidgetPredicate(
            (widget) => widget is TextPageWidget && widget.page.pageIndex == 0,
          );
          final page = tester.widget<TextPageWidget>(finder);
          final line = page.page.lines.firstWhere(
            (line) => !line.isTitle && line.text.trim().isNotEmpty,
          );
          await tester.longPressAt(
            tester.getTopLeft(finder) +
                Offset(
                  page.horizontalInset + 70,
                  (line.lineTop + line.lineBottom) / 2,
                ),
          );
          await tester.pumpAndSettle();
          expect(find.text('搜索本章'), findsOneWidget);
        }

        await selectText();
        await back();
        expect(find.text('搜索本章'), findsNothing);
        await selectText();
        await tester.tap(find.text('搜索本章'));
        final list = find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              (widget.data == '更多结果' || widget.data == '结果列表'),
        );
        for (var i = 0; i < 100 && list.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(list, findsOneWidget);
        await tester.ensureVisible(list);
        await tester.pumpAndSettle();
        await tester.tap(list);
        await tester.pumpAndSettle();
        expect(find.text('搜索结果'), findsOneWidget);
        await back();
        expect(find.text('搜索结果'), findsNothing);
        expect(find.byTooltip('关闭搜索'), findsOneWidget);
        await back();
        expect(find.byTooltip('关闭搜索'), findsNothing);

        await tester.dragFrom(const Offset(2, 300), const Offset(590, 0));
        await tester.pumpAndSettle();
        expect(find.text('书架'), findsOneWidget);
        expect(find.byType(ReaderPage), findsNothing);
      } finally {
        await closeReader(tester);
        RuleJsExecutor.instance.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS 音量边界提供翻页按钮，音频路由基线、菜单和关闭开关不会翻页',
    (tester) async {
      MockStreamHandlerEventSink? volume;
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('legado/reader_volume'),
        MockStreamHandler.inline(
          onListen: (_, sink) {
            volume = sink;
            sink.success(0.5);
          },
          onCancel: (_) => volume = null,
        ),
      );
      final reader = await openScrollReader(tester);
      try {
        final initial = reader.currentPageIndex;
        expect(reader.readConfig.volumeKeyPage, isTrue);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(volume, isNotNull);
        volume!.success(0.5);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial);
        volume!.success(0.4375);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial + 1);
        volume!.success(0.5);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial);

        volume!.success(0.0);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial + 1);
        final next = find.text('音量最低 · 下一页');
        expect(next, findsOneWidget);
        volume!.success(0.0);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial + 1);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial + 2);

        volume!.success(null);
        volume!.success(1.0);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial + 2);
        final previous = find.text('音量最高 · 上一页');
        expect(previous, findsOneWidget);
        await tester.tap(previous);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial + 1);

        reader.toggleMenu();
        await tester.pumpAndSettle();
        expect(volume, isNull);
        expect(previous, findsNothing);
        reader.toggleMenu();
        await tester.pumpAndSettle();
        expect(volume, isNotNull);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        expect(volume, isNull);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(volume, isNotNull);
        volume!.success(null);
        volume!.success(0.0);
        await tester.pumpAndSettle();
        expect(next, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial);
        await settleReader(tester, reader.updateVolumeKeyPage(false));
        await tester.pumpAndSettle();
        expect(volume, isNull);
        expect(next, findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, initial);
      } finally {
        await closeReader(tester);
        RuleJsExecutor.instance.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('滚动模式显式翻页会移动正文，抵达首尾时不误报加载', (tester) async {
    final reader = await openScrollReader(tester);
    try {
      final viewport = find.byType(ListView);
      final controller = tester.widget<ListView>(viewport).controller!;
      final height = tester.getSize(viewport).height;
      await tester.runAsync(() async => reader.jumpToPage(0));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(viewport) + const Offset(80, 90));
      await tester.pumpAndSettle();
      expect(find.text('已到第一页'), findsOneWidget);
      expect(reader.currentChapterIndex, 0);
      await tester.runAsync(() => reader.nextPage());
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(height, 1));
      await settleReader(tester, reader.jumpToChapter(1));
      await tester.runAsync(
        () async => reader.jumpToPage(reader.currentPages.length - 1),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getBottomRight(viewport) - const Offset(80, 90),
      );
      await tester.pumpAndSettle();
      expect(find.text('已到最后一页'), findsOneWidget);
      expect(reader.currentChapterIndex, 1);
    } finally {
      await closeReader(tester);
      RuleJsExecutor.instance.dispose();
    }
  });

  testWidgets('单页章节上拉读下一章、下拉回上一章', (tester) async {
    await tester.runAsync(
      () => File(book.bookUrl).writeAsString('第1章\n第一段正文。\n第2章\n第二段正文。'),
    );
    final reader = await openScrollReader(tester);
    try {
      expect(reader.currentPages, hasLength(1));
      final viewport = find.byType(ListView);
      for (final (delta, target) in [(-120.0, 1), (120.0, 0)]) {
        await tester.drag(viewport, Offset(0, delta));
        for (
          var i = 0;
          i < 100 && (reader.isLoading || reader.currentChapterIndex != target);
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.pumpAndSettle();
        expect(reader.currentChapterIndex, target);
        expect(reader.currentPages, hasLength(1));
      }
    } finally {
      await closeReader(tester);
      RuleJsExecutor.instance.dispose();
    }
  });

  testWidgets('scroll saves the first visible line across reader disposal', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final viewport = find.byType(ListView);
    try {
      final reader = await openScrollReader(tester);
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
      await closeReader(tester);
      final saved = await tester.runAsync(
        () => BookRepository(
          databaseService: databaseService,
        ).getBookByUrl(book.bookUrl),
      );
      expect(saved?.durChapterPos, line.lineStart);
      final restored = await openScrollReader(tester);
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
      await closeReader(tester);
      final jumped = await tester.runAsync(
        () => BookRepository(
          databaseService: databaseService,
        ).getBookByUrl(book.bookUrl),
      );
      expect(jumped?.durChapterPos, page.textStart);
    } finally {
      await closeReader(tester);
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
      // 断言辅助功能实际可遍历的树，离屏 ListView 仍会缓存正文的渲染对象。
      final pageBody = find.semantics.byLabel(RegExp('旧码头|石阶|灯塔'));
      expect(pageBody, findsAtLeast(1));
      await tester.tapAt(tester.getCenter(find.byType(ListView)));
      await tester.pumpAndSettle();
      expect(provider.showMenu, isTrue);
      expect(pageBody, findsNothing, reason: '菜单展开后读屏不能继续选中下层正文');
      expect(find.semantics.byLabel('返回'), findsOne);
      expect(
        find.byKey(const ValueKey('reader-menu-back-button')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('reader-menu-action-more')));
      await tester.pumpAndSettle();
      expect(pageBody, findsNothing);
      // 矮横屏让出顶部工具栏，仍然可以关闭面板。
      expect(find.semantics.byLabel('关闭'), findsOne);
      await tester.tap(
        find.byKey(const ValueKey('reader-settings-close-button')),
      );
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('返回'), findsOne);
      provider.hideAllMenus();
      await tester.pump();
      expect(pageBody, findsAtLeast(1));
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
      // 常规高度的翻页阅读器在更多面板中保留返回按钮。
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      expect(pageBody, findsAtLeast(1));
      await tester.tapAt(const Offset(195, 422));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reader-menu-action-more')));
      await tester.pumpAndSettle();
      expect(pageBody, findsNothing);
      expect(find.semantics.byLabel('返回'), findsOne);
      expect(
        find.byKey(const ValueKey('reader-menu-back-button')).hitTestable(),
        findsOneWidget,
      );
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
