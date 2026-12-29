import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/backup/transfer_preferences.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:legado_ios/widgets/reading/text_page_widget.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_path_provider.dart';

// Widget tests use a fake clock; SQLite's lock timer runs on a real async query.
class _EmptyBookmarks extends BookmarkRepository {
  @override
  Future<Bookmark?> findBookmark({
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required int chapterPos,
    String? bookUrl,
  }) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory docsDir;
  late Database testDb;
  late ReadBookProvider provider;
  late _FakeTTSService ttsService;
  late Book book;
  final dbService = DatabaseService.instance;

  Future<ReadBookProvider> makeReader({
    BookRepository? repository,
    ReadingStatsRepository? statsRepository,
    EffectiveReplaceService? replaceService,
    ChapterCacheService? cache,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return ReadBookProvider(
      readingStatsRepository:
          statsRepository ?? ReadingStatsRepository(databaseService: dbService),
      effectiveReplaceService:
          replaceService ?? EffectiveReplaceService.instance,
      bookmarkService: BookmarkService(bookmarkRepository: _EmptyBookmarks()),
      configService: ReadConfigManager(sharedPreferences: prefs),
      brightnessService: _NoopBrightnessControlService(),
      ttsService: ttsService,
      readingService: BookReadingService(
        chapterCacheService: cache,
        bookRepository:
            repository ?? BookRepository(databaseService: dbService),
      ),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('legado_reader_menu_tmp_');
    docsDir = await Directory.systemTemp.createTemp('legado_reader_menu_docs_');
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

    final bookFile = File('${docsDir.path}/release_reader_menu_book.txt');
    await bookFile.writeAsString(
      [
        for (var chapter = 1; chapter <= 3; chapter++) ...[
          '第$chapter章',
          '第$chapter章正文第一段。',
          '发布前阅读器按钮验证内容，确保分页、朗读和章节切换都有正文。',
          for (var paragraph = 2; paragraph <= 30; paragraph++)
            '第$chapter章第$paragraph段。雨沿着旧码头的石阶向下流，巡夜人等下一班船靠岸。',
          '',
        ],
      ].join('\n'),
    );

    book = Book(
      bookUrl: bookFile.path,
      tocUrl: bookFile.path,
      origin: 'local',
      originName: '发布阅读源',
      name: '发布阅读书',
      author: '测试作者',
      type: 0,
      totalChapterNum: 3,
      durChapterIndex: 1,
      tocRule: r'^第\d+章$',
    );
    await BookRepository(databaseService: dbService).insertOrUpdateBook(book);

    ttsService = _FakeTTSService();
    provider = await makeReader();
    await provider.openBook(book, pageSize: const Size(360, 620));
    expect(provider.errorMessage, isNull);
    provider.toggleMenu();
  });

  tearDown(() async {
    provider.dispose();
    dbService.clearTestDatabase();
    await testDb.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    if (await docsDir.exists()) {
      await docsDir.delete(recursive: true);
    }
  });

  test('翻页后立即重开恢复正文位置，跨章退回和正常关闭保持最新阅读位置', () async {
    const size = Size(360, 620);
    expect(provider.currentPageIndex, 0);
    expect(provider.currentPages.length, greaterThan(2));
    expect(await provider.nextPage(), isTrue);
    final secondPageText = provider.currentPage!.lines.first.textSpan
        .toPlainText();

    // 不退出旧实例，也不等待旧版的防抖计时，模拟进入新的阅读会话。
    final reopened = await makeReader();
    addTearDown(reopened.dispose);
    await reopened.openBook(book, pageSize: size);
    expect(reopened.currentPageIndex, 1);
    expect(
      reopened.currentPage!.lines.first.textSpan.toPlainText(),
      secondPageText,
    );

    await reopened.onPageSizeChanged(size, topOverlayHeight: 28);
    expect(reopened.currentPageIndex, greaterThan(0));

    // The startup layout can be taller than the final safe-area viewport.
    // The saved position may lie within page one in that temporary layout.
    await reopened.onPageSizeChanged(const Size(360, 1500));
    expect(reopened.currentPageIndex, 0);
    await reopened.onPageSizeChanged(size);
    expect(reopened.currentPageIndex, 1);
    expect(
      reopened.currentPage!.lines.first.textSpan.toPlainText(),
      secondPageText,
    );
    await provider.nextPage();
    await provider.previousPage();
    await provider.nextChapter();
    expect(provider.currentChapterIndex, 2);
    await provider.previousPage();
    expect(provider.currentChapterIndex, 1);
    expect(provider.currentPageIndex, provider.currentPages.length - 1);
    final lastPageText = provider.currentPage!.lines.first.textSpan
        .toPlainText();

    final closingReader = await makeReader();
    try {
      await closingReader.openBook(book, pageSize: size);
      expect(
        closingReader.currentPage!.lines.first.textSpan.toPlainText(),
        lastPageText,
      );
      await closingReader.previousPage();
    } finally {
      closingReader.dispose();
    }
    final restored = await makeReader();
    addTearDown(restored.dispose);
    await restored.openBook(book, pageSize: size);
    expect(restored.currentChapterIndex, 1);
    expect(restored.currentPageIndex, restored.currentPages.length - 2);
  });

  test('延迟且失败的旧写入不会吞掉随后到达的阅读位置', () async {
    const size = Size(360, 620);
    final repository = _DelayedProgressRepository(dbService);
    final reader = await makeReader(repository: repository);
    addTearDown(reader.dispose);
    await reader.openBook(book, pageSize: size);
    await reader.nextPage();
    expect(repository.firstWriteStarted, isTrue);
    await reader.nextPage();
    final finalText = reader.currentPage!.lines.first.textSpan.toPlainText();
    expect(repository.writes, 1);
    repository.releaseFirst.complete();

    final reopened = await makeReader();
    addTearDown(reopened.dispose);
    await reopened.openBook(book, pageSize: size);
    expect(reopened.currentPageIndex, 2);
    expect(reopened.currentPage!.lines.first.textSpan.toPlainText(), finalText);
  });

  test(
    'stale lifecycle saves lose, but later explicit navigation wins',
    () async {
      const size = Size(360, 620);
      final newer = await makeReader();
      addTearDown(newer.dispose);
      await newer.openBook(book, pageSize: size);
      newer.jumpToPage(2);
      final newerOffset = newer.currentPage!.textStart;

      final repository = BookRepository(databaseService: dbService);
      await provider.saveProgress();
      await newer.saveProgress();
      await provider.saveProgress();
      expect(
        (await repository.getBookByUrl(book.bookUrl))!.durChapterPos,
        newerOffset,
      );

      expect(await provider.nextPage(), isTrue);
      final laterOffset = provider.currentPage!.textStart;
      await provider.saveProgress();
      await newer.saveProgress();
      expect(
        (await repository.getBookByUrl(book.bookUrl))!.durChapterPos,
        laterOffset,
      );
    },
  );

  test(
    'source handoff drains old writes and keeps the same-URL mapping',
    () async {
      final delayed = _DelayedProgressRepository(dbService, failFirst: false);
      final repository = BookRepository(databaseService: dbService);
      final reader = await makeReader(repository: delayed);
      addTearDown(reader.dispose);
      addTearDown(() {
        if (!delayed.releaseFirst.isCompleted) delayed.releaseFirst.complete();
      });
      await reader.openBook(book, pageSize: const Size(360, 620));
      await reader.nextPage();
      final oldOffset = reader.currentPage!.textStart;
      var flushed = false;
      final handoff = reader.beforeSourceChange().then((_) => flushed = true);
      await Future<void>.delayed(Duration.zero);
      expect(delayed.firstWriteStarted, isTrue);
      expect(flushed, isFalse);
      delayed.releaseFirst.complete();
      await handoff;
      expect(
        (await repository.getBookByUrl(book.bookUrl))!.durChapterPos,
        oldOffset,
      );

      final replacement = book.copyWith(
        originName: 'replacement',
        durChapterIndex: 2,
        durChapterPos: 19,
      );
      await repository.insertOrUpdateBook(replacement);
      await reader
          .saveProgress(); // Backgrounding while the migration completes.
      await reader.openBook(replacement);
      expect(reader.currentBook?.originName, 'replacement');
      expect(reader.currentChapterIndex, 2);
      expect(reader.currentBook?.durChapterPos, 19);
      await reader.saveProgress();
      await provider
          .saveProgress(); // A separate old same-URL instance is stale.
      expect((await repository.getBookByUrl(book.bookUrl))!.durChapterIndex, 2);
      expect((await repository.getBookByUrl(book.bookUrl))!.durChapterPos, 19);
    },
  );

  test(
    'late chapter pagination cannot supersede newer explicit progress',
    () async {
      final replace = _GatedReplaceService();
      final slow = await makeReader(replaceService: replace);
      addTearDown(slow.dispose);
      await slow.openBook(book, pageSize: const Size(360, 620));
      replace.gateNextPagination();
      final navigation = slow.nextChapter();
      await replace.started.future;
      try {
        provider.jumpToPage(1);
      } finally {
        replace.release.complete();
      }
      final newerOffset = provider.currentPage!.textStart;
      expect(await navigation, isTrue);
      await slow.saveProgress();
      final repository = BookRepository(databaseService: dbService);
      final saved = (await repository.getBookByUrl(book.bookUrl))!;
      expect(saved.durChapterIndex, book.durChapterIndex);
      expect(saved.durChapterPos, newerOffset);
    },
  );

  test('unavailable chapter navigation leaves pending reflow intact', () async {
    final replace = _GatedReplaceService();
    final reader = await makeReader(replaceService: replace);
    addTearDown(reader.dispose);
    await reader.openBook(book, pageSize: const Size(360, 620));
    for (final index in [0, reader.chapters.length - 1]) {
      await reader.jumpToChapter(index, pageSize: const Size(360, 620));
      replace.gateNextPagination();
      const resized = Size(360, 1500);
      final reflow = reader.onPageSizeChanged(resized);
      await replace.started.future;
      try {
        if (index == 0) {
          expect(await reader.previousChapter(), isFalse);
        } else {
          expect(await reader.nextChapter(), isFalse);
        }
      } finally {
        replace.release.complete();
      }
      await reflow;
      expect(reader.currentPages.first.height, resized.height);
    }
  });

  testWidgets('active stats checkpoint does not block position persistence', (
    tester,
  ) async {
    final stats = _RecordingStatsRepository(dbService, blockWrites: true);
    final reader = (await tester.runAsync(() async {
      final reader = await makeReader(statsRepository: stats);
      await reader.openBook(book, pageSize: const Size(360, 620));
      reader.stopReadingTimer();
      return reader;
    }))!;
    try {
      reader.startReadingTimer();
      await tester.pump(const Duration(seconds: 16));
      expect(stats.writtenUrls, [book.bookUrl]);
      expect(stats.writtenReadTimes.single, greaterThanOrEqualTo(15));
      await tester.runAsync(() async {
        reader.jumpToPage(1);
        final reopened = await makeReader();
        try {
          await reopened.openBook(book, pageSize: const Size(360, 620));
          expect(reopened.currentPageIndex, 1);
        } finally {
          reopened.dispose();
        }
      });
    } finally {
      reader.stopReadingTimer();
      stats.releaseWrites.complete();
      await tester.pump();
      await tester.runAsync(() async {
        await reader.saveProgress();
        reader.dispose();
      });
    }
  });

  test(
    'latest viewport wins during chapter load and pending pagination',
    () async {
      const initial = Size(360, 620);
      const duringLoad = Size(360, 420);
      const latest = Size(360, 1500);
      final replace = _GatedReplaceService();
      final reader = await makeReader(replaceService: replace);
      addTearDown(reader.dispose);
      await reader.openBook(book, pageSize: initial);
      final before = reader.currentPages;
      replace.gateNextPagination();
      final navigation = reader.nextChapter(pageSize: initial);
      await reader.onPageSizeChanged(duringLoad);
      await replace.started.future;
      await reader.onPageSizeChanged(latest, topOverlayHeight: 28);
      replace.release.complete();
      expect(await navigation, isTrue);
      expect(reader.currentPageSize, latest);
      expect(reader.currentPages, isNot(same(before)));
      final committed = reader.currentPages;
      expect(committed.first.height, latest.height);

      await provider.jumpToChapter(2);
      await provider.onPageSizeChanged(latest, topOverlayHeight: 28);
      expect(
        committed.map((page) => page.textEnd),
        provider.currentPages.map((page) => page.textEnd),
      );

      replace.gateNextPagination();
      final reflow = reader.onPageSizeChanged(initial);
      await replace.started.future;
      await reader.onPageSizeChanged(duringLoad);
      final latestPages = reader.currentPages;
      replace.release.complete();
      await reflow;
      expect(reader.currentPages, same(latestPages));
      expect(reader.currentPages, isNot(same(committed)));

      final previous = reader.previousChapter(pageSize: latest);
      await reader.onPageSizeChanged(duringLoad);
      expect(await previous, isTrue);
      expect(reader.currentPages.first.height, duringLoad.height);
    },
  );

  test(
    'reopen and switch flush outgoing stats despite blocked progress',
    () async {
      final progress = _DelayedProgressRepository(dbService);
      final stats = _RecordingStatsRepository(dbService);
      final reader = await makeReader(
        repository: progress,
        statsRepository: stats,
      );
      addTearDown(reader.dispose);
      addTearDown(() {
        if (!progress.releaseFirst.isCompleted) {
          progress.releaseFirst.complete();
        }
      });
      await reader.openBook(book, pageSize: const Size(360, 620));
      await reader.nextPage();
      final reopening = reader.openBook(book);
      expect(progress.firstWriteStarted, isTrue);
      expect(stats.writtenUrls, [book.bookUrl]);
      progress.releaseFirst.complete();
      await reopening;
      expect(stats.writtenUrls, [book.bookUrl]);

      final otherFile = await File(
        book.bookUrl,
      ).copy('${docsDir.path}/other.txt');
      final other = book.copyWith(
        bookUrl: otherFile.path,
        tocUrl: otherFile.path,
      );
      await BookRepository(
        databaseService: dbService,
      ).insertOrUpdateBook(other);
      await reader.openBook(other);
      expect(reader.currentBook?.bookUrl, other.bookUrl);
      expect(stats.writtenUrls, [book.bookUrl, book.bookUrl]);
    },
  );

  Future<void> pumpReaderMenu(
    WidgetTester tester, {
    List<ReadConfig>? observedConfigChanges,
    VoidCallback? onClose,
    bool showBody = false,
    ValueChanged<Future<void>>? onConfigUpdate,
  }) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final menu = ReaderMenuWidget(
      onClose: onClose ?? () {},
      onShowChapterList: () {},
      onConfigChanged: (ReadConfig config) {
        observedConfigChanges?.add(config);
        final update = provider.updateReadConfig(config);
        onConfigUpdate?.call(update);
      },
      onAddBookmark: () => provider.addBookmark(),
      onSourceLogin: () async {},
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ReadBookProvider>.value(value: provider),
          Provider<FontLoaderService>(create: (_) => FontLoaderService()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (showBody)
                  Consumer<ReadBookProvider>(
                    builder: (_, reader, _) => TextPageWidget(
                      page: reader.currentPage!,
                      config: reader.readConfig,
                    ),
                  ),
                menu,
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapMenuControl(WidgetTester tester, String key) async {
    final control = find.byKey(ValueKey(key));
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    expect(control.hitTestable(), findsOneWidget);
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  testWidgets('在线书下载打开当前书缓存详情，返回时保留章节且不自动下载', (tester) async {
    final online = book.copyWith(
      name: '换源后的书',
      bookUrl: 'https://example.invalid/book',
      origin: 'https://example.invalid',
      tocUrl: 'https://example.invalid/toc',
    );
    final chapters = [
      for (var i = 0; i < 3; i++)
        BookChapter(
          bookUrl: online.bookUrl,
          url: '/$i',
          title: '在线章节$i',
          index: i,
        ),
    ];
    await tester.runAsync(() async {
      await BookRepository(
        databaseService: dbService,
      ).insertOrUpdateBook(online);
      await ChapterRepository(
        databaseService: dbService,
      ).insertOrUpdateChapters(chapters);
      await provider.beforeSourceChange();
      await provider.prepareSource(online, chapters, '在线样本正文。');
      await provider.activatePreparedSource(online);
    });
    final cache = CacheProvider(databaseService: dbService);
    addTearDown(cache.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ReaderMenuWidget(
              onClose: () {},
              onShowChapterList: () {},
              onConfigChanged: (_) {},
              onAddBookmark: () {},
              onSourceLogin: () async {},
            ),
          ),
        ),
        ...getBookRoutes().whereType<GoRoute>().where(
          (route) => route.path == AppRouter.cacheDetail,
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider.value(value: cache),
        ],
        child: MaterialApp.router(
          theme: ThemeData(platform: TargetPlatform.iOS),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('下载'), findsNothing);
    expect(find.text('下载书籍'), findsNothing);
    final pageBefore = provider.currentPageIndex;
    await tapMenuControl(tester, 'reader-menu-action-more');
    expect(find.text('下载书籍'), findsOneWidget);
    await tapMenuControl(tester, 'reader-more-download');
    expect(find.text('下载本章'), findsOneWidget);
    await tester.tap(find.byTooltip('缓存详情'));
    await tester.pump();
    // 章节名在阅读菜单中也存在。等待详情页独有的操作按钮，期间让
    // SQLite 和文件系统在真实事件循环中完成，再推进路由动画。
    final actions = find.byTooltip('更多缓存详情操作').hitTestable();
    for (var i = 0; i < 30 && actions.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(actions, findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('缓存详情'), findsOneWidget);
    expect(find.text('在线章节1'), findsOneWidget);
    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    expect(find.text('缓存未读'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('下载书籍').hitTestable(), findsOneWidget);
    expect(provider.currentChapterIndex, 1);
    expect(provider.currentPageIndex, pageBefore);
    expect(provider.currentBook?.bookUrl, online.bookUrl);
    expect(cache.tasks, isEmpty);
  });

  testWidgets('阅读器章节切换、翻页动画和朗读控件有效', (tester) async {
    await pumpReaderMenu(tester);
    expect(find.text('下载'), findsNothing);

    expect(provider.currentChapterIndex, 1);

    Future<void> tapChapter(String key, int chapter) async {
      await tester.tap(find.byKey(ValueKey(key)));
      // Simulated frames alone do not drain the file and SQLite futures.
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while ((provider.isLoading || provider.currentChapterIndex != chapter) &&
          DateTime.now().isBefore(deadline)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(provider.isLoading, isFalse);
      await tester.pumpAndSettle();
    }

    await tapChapter('reader-progress-next-chapter', 2);
    expect(provider.currentChapterIndex, 2);

    await tapChapter('reader-progress-previous-chapter', 1);
    expect(provider.currentChapterIndex, 1);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();
    await tapMenuControl(tester, 'reader-settings-open-layout');
    await tapMenuControl(tester, 'reader-animation-scroll');
    await tester.pumpAndSettle();
    expect(provider.animationType, PageFlipAnimation.scroll);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('reader-menu-action-read-aloud')),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('reader-read-aloud-play-button')),
    );
    await tester.pumpAndSettle();
    expect(ttsService.setContentCalls, 1);
    expect(ttsService.playCalls, 1);
    expect(provider.isPlayingAloud, isTrue);
    for (final delegate in ttsService.delegates) {
      delegate.onTTSProgress(1, 2);
    }
    await tester.pumpAndSettle();
    final progress = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('reader-read-aloud-progress')),
    );
    expect(progress.value, 0.5);
    expect(find.text('50%'), findsOneWidget);
    expect(progress.semanticsLabel, '朗读进度');
    expect(progress.semanticsValue, '50');
    expect(find.text('正在朗读本章'), findsOneWidget);
    await tapMenuControl(tester, 'reader-aloud-options');
    expect(find.text('停止朗读后可更换'), findsOneWidget);
    final voice = find.descendant(
      of: find.byKey(const ValueKey('reader-aloud-voice-settings')),
      matching: find.byType(CupertinoButton),
    );
    expect(tester.widget<CupertinoButton>(voice).onPressed, isNull);
    await tapMenuControl(tester, 'reader-panel-back-button');

    await tester.tap(
      find.byKey(const ValueKey('reader-read-aloud-pause-button')),
    );
    await tester.pumpAndSettle();
    expect(ttsService.pauseCalls, 1);
    expect(provider.readAloudState, ReadAloudState.paused);
    expect(find.text('继续朗读'), findsOneWidget);
    expect(find.text('已暂停'), findsOneWidget);
    await tester.tap(find.text('继续朗读'));
    await tester.pumpAndSettle();
    expect(provider.readAloudState, ReadAloudState.playing);
    expect(ttsService.playCalls, 2);
    expect(
      ttsService.setContentCalls,
      1,
      reason: 'resume keeps the existing queue',
    );
    for (final delegate in ttsService.delegates) {
      delegate.onTTSError('synthetic TTS error');
    }
    await tester.pumpAndSettle();
    expect(provider.readAloudState, ReadAloudState.error);
    await tester.tap(find.text('重试朗读'));
    await tester.pumpAndSettle();
    expect(provider.readAloudState, ReadAloudState.playing);
    expect(ttsService.playCalls, 3);
    expect(ttsService.setContentCalls, 2);

    await tester.tap(
      find.byKey(const ValueKey('reader-read-aloud-stop-button')),
    );
    await tester.pumpAndSettle();
    expect(ttsService.stopCalls, 1);
    expect(provider.readAloudState, ReadAloudState.stopped);
  });

  testWidgets('更多操作打开缓存工具并可取消清除', (tester) async {
    await pumpReaderMenu(tester);
    await tapMenuControl(tester, 'reader-menu-action-more');
    expect(find.text('下载书籍'), findsNothing, reason: '本地书不提供下载入口');
    expect(
      find.byKey(const ValueKey('reader-menu-action-bookmark')).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('开始自动翻页').hitTestable(), findsOneWidget);
    expect(find.text('书籍详情').hitTestable(), findsOneWidget);
    await tester.tap(find.text('书源与缓存'));
    await tester.pumpAndSettle();
    expect(find.text('书源登录设置'), findsNothing);
    expect(find.text('刷新本章').hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(find.text('刷新本章')).dy,
      lessThan(tester.getCenter(find.text('清除缓存')).dy),
    );
    await tester.tap(find.text('清除缓存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(provider.currentChapterIndex, 1);
    await tapMenuControl(tester, 'reader-panel-back-button');
    expect(
      find.byKey(const ValueKey('reader-menu-action-bookmark')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('全部排版步进、色纸、预设、内置字体、对齐、显示和翻页动画会改变配置', (t) async {
    await pumpReaderMenu(t);
    Future<void> key(String k) => tapMenuControl(t, k);
    Future<void> text(String label) async {
      final f = find.text(label);
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      expect(f.hitTestable(), findsOneWidget, reason: label);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> step(String id, num Function(ReadConfig) getValue) async {
      final before = getValue(provider.readConfig);
      await key('reader-$id-increase');
      expect(getValue(provider.readConfig), greaterThan(before), reason: id);
      await key('reader-$id-decrease');
      expect(getValue(provider.readConfig), closeTo(before, .0001), reason: id);
    }

    await key('reader-menu-action-settings');
    await step('font-size', (c) => c.textSize);
    await step('line-spacing', (c) => c.lineSpacing);
    await key('reader-settings-open-paper');
    final paperBefore = provider.readConfig;
    for (final paper in provider.getAvailableThemes()) {
      await key('reader-paper-${paper.id}');
      expect(provider.readConfig.backgroundColor, paper.config.backgroundColor);
      expect(provider.readConfig.textColor, paper.config.textColor);
      expect(provider.readConfig.textSize, paperBefore.textSize);
    }
    await key('reader-panel-back-button');
    await key('reader-settings-open-presets');
    for (final (name, size) in [
      ('compact', 18.0),
      ('relaxed', 22.0),
      ('standard', 20.0),
    ]) {
      await key('reader-typography-preset-$name');
      expect(provider.readConfig.textSize, size, reason: name);
    }
    await key('reader-panel-back-button');
    await key('reader-settings-open-spacing');
    await step('letter-spacing', (c) => c.letterSpacing);
    await step('paragraph-spacing', (c) => c.paragraphSpacing);
    await key('reader-font-picker-button');
    for (final (label, font) in [
      ('苹方', 'PingFang SC'),
      ('宋体', 'Songti SC'),
      ('楷体', 'Kaiti SC'),
    ]) {
      await text(label);
      expect(provider.readConfig.textFont, font);
    }
    await text('下一组');
    await text('黑体');
    expect(provider.readConfig.textFont, 'Heiti SC');
    await text('上一组');
    await text('系统默认');
    expect(provider.readConfig.textFont, isNull);
    await key('reader-panel-back-button');
    expect(
      find.byKey(const ValueKey('reader-font-picker-button')).hitTestable(),
      findsOneWidget,
    );
    await key('reader-panel-back-button');
    await key('reader-settings-open-layout');
    await step('page-width', (c) => c.paddingLeft);
    await step('top-margin', (c) => c.paddingTop);
    await step('bottom-margin', (c) => c.paddingBottom);
    for (final (label, index) in [('left', 0), ('center', 1), ('justify', 2)]) {
      await key('reader-align-$label');
      expect(provider.readConfig.textAlignValue, index);
    }
    for (final (name, getter) in <(String, bool Function(ReadConfig))>[
      ('title', (c) => c.showTitle),
      ('top-title', (c) => c.showTopTitle),
      ('progress', (c) => c.showProgress),
      ('time', (c) => c.showTime),
      ('battery', (c) => c.showBattery),
    ]) {
      final before = getter(provider.readConfig);
      await key('reader-settings-row-display-$name');
      expect(getter(provider.readConfig), !before, reason: name);
      await key('reader-settings-row-display-$name');
      expect(getter(provider.readConfig), before, reason: name);
    }
    for (final animation in [
      PageFlipAnimation.slide,
      PageFlipAnimation.cover,
      PageFlipAnimation.simulation,
      PageFlipAnimation.scroll,
      PageFlipAnimation.none,
    ]) {
      await key('reader-animation-${animation.name}');
      expect(provider.animationType, animation);
    }
  });

  testWidgets('系统返回逐级退出排版子页、排版面板和阅读菜单', (tester) async {
    var dismissed = 0;
    await pumpReaderMenu(tester, onClose: () => dismissed++);
    await tapMenuControl(tester, 'reader-menu-action-settings');
    await tapMenuControl(tester, 'reader-settings-open-paper');

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await back();
    expect(
      find.byKey(const ValueKey('reader-settings-open-paper')),
      findsOneWidget,
    );
    await back();
    expect(
      find.byKey(const ValueKey('reader-progress-chrome')),
      findsOneWidget,
    );
    expect(dismissed, 0);
    await back();
    expect(dismissed, 1);
  });

  testWidgets('拖动进度时预览页码，松手后才跳到选中的页', (tester) async {
    await pumpReaderMenu(tester);
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    final start = provider.currentPageIndex;
    final total = provider.currentPages.length;
    final drag = await tester.startGesture(
      rect.centerLeft + const Offset(20, 0),
    );
    await drag.moveTo(rect.center);
    await tester.pump();
    final middle = tester.widget<Slider>(slider).value.round();
    expect(middle, greaterThan(start));
    expect(provider.currentPageIndex, start);
    expect(find.text('${middle + 1}/$total 页'), findsOneWidget);
    await drag.moveTo(rect.centerRight - const Offset(16, 0));
    await tester.pump();
    expect(provider.currentPageIndex, start);
    await tester.runAsync(() async {
      await drag.up();
      await BookReadingService.waitForProgressWrites();
    });
    await tester.pumpAndSettle();
    expect(provider.currentPageIndex, total - 1);
  });

  test('调整自动翻页间隔不改动每日阅读章节数', () async {
    final chapters = provider.readConfig.dailyChapters;
    await provider.updateAutoReadSpeed(12);
    expect(provider.readConfig.dailyChapters, chapters);
    final manager = ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    );
    expect(manager.loadReadConfig().autoScrollInterval, 12);
  });

  testWidgets('滑动进度改变当前页，更多可以开始和停止自动翻页', (t) async {
    final original = provider;
    provider = await makeReader(repository: _NoDiskProgress());
    original.dispose();
    await t.runAsync(
      () => provider.openBook(book, pageSize: const Size(360, 620)),
    );
    await pumpReaderMenu(t);
    final before = provider.currentPageIndex;
    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    await t.tapAt(t.getRect(slider).center);
    await t.pumpAndSettle();
    expect(provider.currentPageIndex, greaterThan(before));
    await tapMenuControl(t, 'reader-menu-action-more');
    await t.tap(find.text('开始自动翻页'));
    await t.pump(const Duration(milliseconds: 320));
    expect(provider.isAutoScrolling, isTrue);
    final afterSeek = provider.currentPageIndex;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(provider.currentPageIndex, greaterThan(afterSeek));
    final afterTurn = provider.currentPageIndex;
    provider.toggleMenu();
    await t.pump(const Duration(seconds: 5));
    expect(provider.currentPageIndex, afterTurn);
    provider.toggleMenu();
    provider.toggleChapterList();
    await t.pump(const Duration(seconds: 5));
    expect(provider.currentPageIndex, afterTurn);
    provider.toggleChapterList();
    await t.pumpWidget(const SizedBox.shrink());
    await pumpReaderMenu(t);
    await tapMenuControl(t, 'reader-menu-action-more');
    await t.tap(find.text('停止自动翻页'));
    await t.pumpAndSettle();
    expect(provider.isAutoScrolling, isFalse);
  });

  testWidgets('网络朗读快捷设置跟随引擎，保留独立的系统音调', (t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('tts_engine', TTSEngine.http.index);
    await prefs.setInt('tts_selected_http_tts', 44);
    await prefs.setDouble('tts_pitch', 1.2);
    await prefs.setDouble('tts_volume', .7);
    await pumpReaderMenu(t);
    await tapMenuControl(t, 'reader-menu-action-read-aloud');
    await tapMenuControl(t, 'reader-aloud-options');
    expect(find.byTooltip('减小音调'), findsNothing);
    await t.tap(find.byTooltip('减小音量'));
    await t.pumpAndSettle();
    expect(prefs.getDouble('tts_volume'), lessThan(.7));
    expect(prefs.getDouble('tts_pitch'), 1.2);
    expect(ttsService.playCalls, 0);
    await prefs.setInt('tts_engine', TTSEngine.system.index);
    await provider.refreshReadAloudTuning();
    await t.pumpAndSettle();
    expect(find.byTooltip('减小音调'), findsOneWidget);
    expect(find.byTooltip('减小音量'), findsNothing);
    expect(provider.pitch, 1.2);
  });

  testWidgets('语速和音调滑块与增减按键会改值并保存', (t) async {
    await pumpReaderMenu(t);
    await tapMenuControl(t, 'reader-menu-action-read-aloud');
    await tapMenuControl(t, 'reader-aloud-options');
    final prefs = await SharedPreferences.getInstance();
    for (final (label, pref, getValue, index) in [
      ('语速', 'tts_speech_rate', () => provider.speechRate, 0),
      ('音调', 'tts_pitch', () => provider.pitch, 1),
    ]) {
      final original = getValue();
      await t.tap(find.byTooltip('增大$label'));
      await t.pumpAndSettle();
      expect(getValue(), greaterThan(original));
      expect(prefs.getDouble(pref), getValue());
      await t.tap(find.byTooltip('减小$label'));
      await t.pumpAndSettle();
      expect(getValue(), closeTo(original, .0001));
      final f = find.byType(Slider).at(index);
      await t.tapAt(t.getRect(f).centerRight - const Offset(22, 0));
      await t.pumpAndSettle();
      expect(getValue(), greaterThan(original));
      expect(prefs.getDouble(pref), getValue());
    }
  });

  testWidgets('清除缓存确认等待真实结果，取消不清除，失败不报成功', (t) async {
    final cache = _ControlledClearCache();
    final original = provider;
    provider = await makeReader(cache: cache);
    original.dispose();
    await t.runAsync(
      () => provider.openBook(book, pageSize: const Size(360, 620)),
    );
    await pumpReaderMenu(t);
    await tapMenuControl(t, 'reader-menu-action-more');
    await tapMenuControl(t, 'reader-more-maintenance');
    Future<void> dialog(String action) async {
      await t.tap(find.text('清除缓存'));
      await t.pumpAndSettle();
      await t.tap(find.text(action));
      await t.pumpAndSettle();
    }

    await dialog('取消');
    expect(cache.calls, 0);
    await dialog('清除');
    expect(cache.calls, 1);
    expect(cache.throwOnFailure, isTrue);
    expect(find.text('正在清除缓存…'), findsOneWidget);
    expect(find.text('缓存已清除'), findsNothing);
    cache.pending!.completeError(StateError('synthetic failure'));
    await t.pumpAndSettle();
    expect(find.text('未能清除缓存，请重试'), findsOneWidget);
    expect(find.text('缓存已清除'), findsNothing);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await dialog('清除');
    expect(cache.calls, 2);
    cache.pending!.complete(
      0,
    ); // Already clean is still a successful operation.
    await t.pumpAndSettle();
    expect(find.text('缓存已清除'), findsOneWidget);
  });

  test('阅读器当前章节内容搜索有效', () async {
    expect(provider.currentChapterIndex, 1);

    final results = await provider.search('发布前阅读器按钮验证内容');

    expect(results, isNotEmpty);
    expect(results.first.chapterIndex, 1);
    expect(results.first.chapterTitle, provider.currentChapter?.title);
    expect(results.first.snippet, contains('发布前阅读器按钮验证内容'));
    expect(await provider.search('不存在的发布测试关键词'), isEmpty);
  });

  test('阅读器连续翻页 200 次无崩溃且索引保持合法', () async {
    final longBookFile = File(
      '${docsDir.path}/release_reader_200_pages_book.txt',
    );
    final buffer = StringBuffer();
    for (var chapter = 1; chapter <= 20; chapter++) {
      buffer.writeln('第$chapter章');
      for (var paragraph = 1; paragraph <= 80; paragraph++) {
        buffer.writeln(
          '第$chapter章第$paragraph段，发布前连续翻页稳定性验证内容。'
          '这一段用于制造足够的分页文本，确保阅读器可以跨页和跨章节前进，'
          '不会出现章节越界、页面越界或错误状态。',
        );
      }
      buffer.writeln();
    }
    await longBookFile.writeAsString(buffer.toString());

    final longBook = Book(
      bookUrl: longBookFile.path,
      tocUrl: longBookFile.path,
      origin: 'local',
      originName: '发布阅读源',
      name: '发布连续翻页书',
      author: '测试作者',
      type: 0,
      totalChapterNum: 20,
      durChapterIndex: 0,
      tocRule: r'^第\d+章$',
    );
    final bookRepository = BookRepository(databaseService: dbService);
    await bookRepository.insertOrUpdateBook(longBook);
    expect(
      (await bookRepository.getBookByUrl(longBook.bookUrl))?.tocRule,
      r'^第\d+章$',
    );
    final longBookContent = await longBookFile.readAsString();
    expect(
      RegExp(r'^第\d+章$', multiLine: true).allMatches(longBookContent),
      hasLength(20),
    );
    expect(
      await TxtParser().parseChapters(longBookFile, tocRule: longBook.tocRule),
      hasLength(20),
    );

    await provider.openBook(longBook, pageSize: const Size(360, 620));
    expect(provider.errorMessage, isNull);
    expect(provider.chapters.length, 20);
    expect(provider.currentPages, isNotEmpty);
    expect(provider.currentPages.length, greaterThan(1));

    final visitedChapters = <int>{provider.currentChapterIndex};
    final visitedPages = <String>{
      '${provider.currentChapterIndex}:${provider.currentPageIndex}',
    };

    for (var i = 0; i < 200; i++) {
      final moved = await provider.nextPage(pageSize: const Size(360, 620));
      expect(moved, isTrue, reason: '第 ${i + 1} 次翻页应成功');
      expect(provider.errorMessage, isNull, reason: '第 ${i + 1} 次翻页不应报错');
      expect(provider.currentChapterIndex, inInclusiveRange(0, 19));
      expect(
        provider.currentPageIndex,
        inInclusiveRange(0, provider.currentPages.length - 1),
      );
      visitedChapters.add(provider.currentChapterIndex);
      visitedPages.add(
        '${provider.currentChapterIndex}:${provider.currentPageIndex}',
      );
    }

    expect(visitedPages.length, greaterThan(150));
    expect(visitedChapters.length, greaterThan(1));
  });
  testWidgets('排版字间距和段间距步进器可增加并更新配置', (tester) async {
    final observed = <ReadConfig>[];
    await pumpReaderMenu(tester, observedConfigChanges: observed);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    await tapMenuControl(tester, 'reader-settings-open-spacing');
    final initialLetterSpacing = provider.readConfig.letterSpacing;
    final initialParagraphSpacing = provider.readConfig.paragraphSpacing;

    // Verify letter-spacing label is visible
    expect(find.text('字间距'), findsOneWidget);
    expect(find.text('段间距'), findsOneWidget);

    // Tap via stable keys
    final letterSpacingBtn = find.byKey(
      const ValueKey('reader-letter-spacing-increase'),
    );
    expect(letterSpacingBtn, findsOneWidget);
    await tester.ensureVisible(letterSpacingBtn);
    await tester.tap(letterSpacingBtn);
    await tester.pumpAndSettle();
    final paragraphSpacingBtn = find.byKey(
      const ValueKey('reader-paragraph-spacing-increase'),
    );
    expect(paragraphSpacingBtn, findsOneWidget);
    await tester.ensureVisible(paragraphSpacingBtn);
    await tester.tap(paragraphSpacingBtn);
    await tester.pumpAndSettle();

    // Verify callbacks fired with new config
    expect(observed.length, greaterThanOrEqualTo(2));
    if (observed.isNotEmpty) {
      expect(observed[0].letterSpacing, greaterThan(initialLetterSpacing));
    }
    if (observed.length >= 2) {
      expect(
        observed[1].paragraphSpacing,
        greaterThan(initialParagraphSpacing),
      );
    }
  });

  testWidgets('左右边距控件对称调整且保留垂直边距', (tester) async {
    await pumpReaderMenu(tester);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    await tapMenuControl(tester, 'reader-settings-open-layout');
    expect(find.text('左右边距'), findsOneWidget);

    final originalPaddingLeft = provider.readConfig.paddingLeft;
    final originalPaddingRight = provider.readConfig.paddingRight;
    final originalPaddingTop = provider.readConfig.paddingTop;
    final originalPaddingBottom = provider.readConfig.paddingBottom;

    expect(
      find.byKey(const ValueKey('reader-page-width-increase')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('reader-page-width-decrease')),
      findsOneWidget,
    );
    // Tap page-width increase
    await tapMenuControl(tester, 'reader-page-width-increase');
    for (int i = 0; i < 6; i++) {
      await tester.pumpAndSettle();
    }

    final afterIncrease = provider.readConfig;
    expect(afterIncrease.paddingLeft, greaterThan(originalPaddingLeft));
    expect(afterIncrease.paddingRight, greaterThan(originalPaddingRight));
    expect(afterIncrease.paddingLeft, afterIncrease.paddingRight);
    expect(afterIncrease.paddingTop, originalPaddingTop);
    expect(afterIncrease.paddingBottom, originalPaddingBottom);

    // Close and reopen settings to force fresh widget tree with updated config
    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();
    // Tap page-width decrease (should restore)
    await tapMenuControl(tester, 'reader-settings-open-layout');
    await tapMenuControl(tester, 'reader-page-width-decrease');
    for (int i = 0; i < 6; i++) {
      await tester.pumpAndSettle();
    }

    final afterDecrease = provider.readConfig;
    expect(afterDecrease.paddingLeft, originalPaddingLeft);
    expect(afterDecrease.paddingRight, originalPaddingRight);
    expect(afterDecrease.paddingTop, originalPaddingTop);
    expect(afterDecrease.paddingBottom, originalPaddingBottom);
  });

  testWidgets('排版预设会同时更新字号行距字距段距和边距', (tester) async {
    final observedConfigs = <ReadConfig>[];
    await pumpReaderMenu(tester, observedConfigChanges: observedConfigs);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    await tapMenuControl(tester, 'reader-settings-open-presets');
    await tester.tap(
      find.byKey(const ValueKey('reader-typography-preset-relaxed')),
    );
    await tester.pumpAndSettle();

    // Callback received relaxed preset values
    expect(observedConfigs.length, 1);
    final callbackConfig = observedConfigs.first;
    expect(callbackConfig.textSize, 22);
    expect(callbackConfig.lineSpacing, 1.75);
    expect(callbackConfig.letterSpacing, 0.3);
    expect(callbackConfig.paragraphSpacing, 10);
    expect(callbackConfig.paddingLeft, 24);
    expect(callbackConfig.paddingRight, 24);
    expect(callbackConfig.paddingTop, 16);
    expect(callbackConfig.paddingBottom, 44);

    // Provider's readConfig reflects the relaxed preset values
    expect(provider.readConfig.textSize, 22);
    expect(provider.readConfig.lineSpacing, 1.75);
    expect(provider.readConfig.letterSpacing, 0.3);
    expect(provider.readConfig.paragraphSpacing, 10);
    expect(provider.readConfig.paddingLeft, 24);
    expect(provider.readConfig.paddingRight, 24);
    expect(provider.readConfig.paddingTop, 16);
    expect(provider.readConfig.paddingBottom, 44);
  });

  testWidgets('本地书快速切换日夜后恢复自定义配色与排版', (tester) async {
    final custom = provider.readConfig.copyWith(
      bgColorHex: '#FFF4E9CF',
      textColorHex: '#FF29251C',
      textSize: 23,
      lineSpacing: 1.8,
      paddingLeft: 27,
    );
    // Repagination reads the real replacement-rule database.
    await tester.runAsync(() => provider.updateReadConfig(custom));
    await pumpReaderMenu(tester);
    expect(
      find.byKey(const ValueKey('reader-menu-action-change-source')),
      findsNothing,
    );
    final toggle = find.byKey(const ValueKey('reader-menu-action-day-night'));
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      provider.readConfig.backgroundColor,
      ReadConfig.darkConfig.backgroundColor,
    );
    expect(provider.readConfig.textSize, 23);
    expect(provider.readConfig.lineSpacing, 1.8);
    expect(provider.readConfig.paddingLeft, 27);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpReaderMenu(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(provider.readConfig.backgroundColor, custom.backgroundColor);
    expect(provider.readConfig.textColor, custom.textColor);
    expect(provider.readConfig.textSize, 23);
    expect(provider.readConfig.lineSpacing, 1.8);
    expect(provider.readConfig.paddingLeft, 27);
  });

  testWidgets('排版与色纸作用于当前正文并可撤销', (tester) async {
    Future<void>? update;
    await pumpReaderMenu(
      tester,
      showBody: true,
      onConfigUpdate: (value) {
        update = value;
      },
    );
    TextPageWidget body() => tester.widget(find.byType(TextPageWidget));
    final original = body().config;
    expect(
      body().page.lines.any((line) => line.text.contains('正文第一段。')),
      isTrue,
    );
    await tapMenuControl(tester, 'reader-menu-action-settings');
    expect(find.text('排版预览'), findsNothing);

    Future<void> change(String key) async {
      await tester.runAsync(() async {
        await tester.tap(find.byKey(ValueKey(key)).hitTestable());
        await update!;
      });
      await tester.pumpAndSettle();
    }

    await tapMenuControl(tester, 'reader-settings-open-presets');
    await change('reader-typography-preset-relaxed');
    expect(body().config.textSize, 22);
    expect(body().config.lineSpacing, 1.75);
    await tapMenuControl(tester, 'reader-panel-back-button');
    await tapMenuControl(tester, 'reader-settings-open-paper');
    await change('reader-paper-parchment');
    expect(
      body().config.backgroundColor,
      ReadConfig.parchmentConfig.backgroundColor,
    );
    await change('reader-settings-undo');
    expect(body().config.backgroundColor, original.backgroundColor);
    expect(body().config.textSize, original.textSize);
    expect(body().config.paddingLeft, original.paddingLeft);
  });

  testWidgets('直接跨日夜选色纸后，快捷切换恢复离开时的自定义配色', (tester) async {
    final custom = provider.readConfig.copyWith(
      bgColorHex: '#FFEEE0C1',
      textColorHex: '#FF3A2416',
      textSize: 23,
    );
    await tester.runAsync(() => provider.updateReadConfig(custom));
    await pumpReaderMenu(tester);
    Future<void> tap(String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('reader-menu-action-settings');
    await tap('reader-settings-open-paper');
    await tap('reader-paper-dark');
    expect(
      provider.readConfig.backgroundColor,
      ReadConfig.darkConfig.backgroundColor,
    );
    await tap('reader-menu-action-day-night');
    expect(provider.readConfig.backgroundColor, custom.backgroundColor);
    expect(provider.readConfig.textColor, custom.textColor);
    expect(provider.readConfig.textSize, 23);
    await tap('reader-paper-amoled');
    await tap('reader-paper-parchment');
    await tap('reader-menu-action-day-night');
    expect(
      provider.readConfig.backgroundColor,
      ReadConfig.amoledConfig.backgroundColor,
    );
  });

  testWidgets('退出再打开阅读器仍能切回上次的日间配色，保留最新字号', (tester) async {
    final day = provider.readConfig.copyWith(
      bgColorHex: '#FFE8DFC0',
      textColorHex: '#FF3A2416',
    );
    await tester.runAsync(() => provider.updateReadConfig(day));
    Future<void>? saving;
    await pumpReaderMenu(tester, onConfigUpdate: (value) => saving = value);
    const toggle = 'reader-menu-action-day-night';
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey(toggle)));
      await saving!;
      await provider.updateReadConfig(
        provider.readConfig.copyWith(textSize: 24),
      );
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      provider.dispose();
      provider = await makeReader();
      await provider.openBook(book, pageSize: const Size(360, 620));
    });
    expect(
      provider.readConfig.backgroundColor,
      ReadConfig.darkConfig.backgroundColor,
    );
    await pumpReaderMenu(tester);
    await tapMenuControl(tester, toggle);
    expect(provider.readConfig.backgroundColor, day.backgroundColor);
    expect(provider.readConfig.textColor, day.textColor);
    expect(provider.readConfig.textSize, 24);
  });

  testWidgets('迁移排版后首次日夜往返保持本机的纸色和壁纸', (tester) async {
    final day = ReadConfig(
      bgColorHex: '#FFF1DC',
      textColorHex: '#2C241B',
      backgroundImage: '/local/day',
      backgroundImageBlur: 3,
    );
    final night = ReadConfig.darkConfig.copyWith(
      backgroundImage: '/local/night',
      backgroundImageOpacity: .7,
    );
    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      final manager = ReadConfigManager(sharedPreferences: prefs);
      await manager.saveReadConfig(ReadConfig(textSize: 26));
      final transfer = TransferPreferences.parse(await TransferPreferences.capture());
      await manager.saveReadConfig(night, papers: (day: day, night: night));
      await transfer.restoreWith(() async {});
      provider.dispose();
      provider = await makeReader();
      await provider.openBook(book, pageSize: const Size(360, 620));
      provider.toggleMenu();
    });
    Future<void>? saving;
    await pumpReaderMenu(tester, onConfigUpdate: (value) => saving = value);
    for (final paper in [day, night]) {
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('reader-menu-action-day-night')));
        await saving!;
      });
      await tester.pumpAndSettle();
      expect(provider.readConfig.backgroundColor, paper.backgroundColor);
      expect(provider.readConfig.textColor, paper.textColor);
      expect(provider.readConfig.backgroundImage, paper.backgroundImage);
      expect(provider.readConfig.backgroundImageBlur, paper.backgroundImageBlur);
      expect(provider.readConfig.backgroundImageOpacity, paper.backgroundImageOpacity);
      expect(provider.readConfig.textSize, 26);
    }
  });

  testWidgets('日夜往返后撤销色纸并恢复两套配色记忆', (tester) async {
    final day = provider.readConfig;
    final night = ReadConfig.darkConfig.copyWith(
      bgColorHex: '#FF182028',
      textColorHex: '#FFF1DFBE',
    );
    await tester.runAsync(() => provider.updateReadConfig(night));
    await pumpReaderMenu(tester);

    Future<void> tapControl(String key) async {
      final control = find.byKey(ValueKey(key));
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    Future<void> toggle() => tapControl('reader-menu-action-day-night');

    void expectPaper(ReadConfig config) {
      expect(provider.readConfig.backgroundColor, config.backgroundColor);
      expect(provider.readConfig.textColor, config.textColor);
    }

    await tapControl('reader-menu-action-settings');
    await toggle();
    expectPaper(day);

    await tapControl('reader-settings-open-presets');
    await tapControl('reader-typography-preset-relaxed');
    await tapControl('reader-panel-back-button');
    await tapControl('reader-settings-open-paper');
    await tapControl('reader-paper-parchment');
    await toggle();
    expectPaper(night);
    await tapControl('reader-paper-amoled');
    await toggle();
    expectPaper(ReadConfig.parchmentConfig);
    await toggle();
    expectPaper(ReadConfig.amoledConfig);

    await tapControl('reader-settings-undo');
    expectPaper(night);
    expect(provider.readConfig.textSize, day.textSize);
    await toggle();
    expectPaper(day);
    await toggle();
    expectPaper(night);
  });

  testWidgets('对齐控件会切换正文对齐方式', (tester) async {
    await pumpReaderMenu(tester);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    await tapMenuControl(tester, 'reader-settings-open-layout');
    expect(find.text('对齐'), findsOneWidget);

    // Tap left-align — textAlignValue should be 0 (left)
    await tapMenuControl(tester, 'reader-align-left');
    await tester.pumpAndSettle();
    expect(provider.readConfig.textAlignValue, 0);

    // Tap justify — textAlignValue should be 2 (justify)
    await tapMenuControl(tester, 'reader-align-justify');
    await tester.pumpAndSettle();
    expect(provider.readConfig.textAlignValue, 2);
  });

  testWidgets('菜单与排版控件满足48pt触控区域', (tester) async {
    await pumpReaderMenu(tester);

    final menuBack = find.byKey(const ValueKey('reader-menu-back-button'));
    final menuClose = find.byKey(const ValueKey('reader-menu-close-button'));
    expect(menuBack, findsOneWidget);
    expect(menuClose, findsOneWidget);
    expect(tester.getSize(menuBack).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(menuBack).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(menuClose).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(menuClose).height, greaterThanOrEqualTo(48));

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    final settingsClose = find.byKey(
      const ValueKey('reader-settings-close-button'),
    );
    expect(settingsClose, findsOneWidget);
    expect(tester.getSize(settingsClose).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(settingsClose).height, greaterThanOrEqualTo(48));

    final fontSizeIncrease = find.byKey(
      const ValueKey('reader-font-size-increase'),
    );
    expect(fontSizeIncrease, findsOneWidget);
    expect(tester.getSize(fontSizeIncrease).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(fontSizeIncrease).height, greaterThanOrEqualTo(48));

    await tapMenuControl(tester, 'reader-settings-open-presets');
    final compactBtn = find.byKey(
      const ValueKey('reader-typography-preset-compact'),
    );
    final standardBtn = find.byKey(
      const ValueKey('reader-typography-preset-standard'),
    );
    final relaxedBtn = find.byKey(
      const ValueKey('reader-typography-preset-relaxed'),
    );
    expect(compactBtn, findsOneWidget);
    final compactSize = tester.getSize(compactBtn);
    expect(compactSize.width, greaterThanOrEqualTo(48));
    expect(compactSize.height, greaterThanOrEqualTo(48));
    final standardSize = tester.getSize(standardBtn);
    expect(standardSize.width, greaterThanOrEqualTo(48));
    expect(standardSize.height, greaterThanOrEqualTo(48));
    final relaxedSize = tester.getSize(relaxedBtn);
    expect(relaxedSize.width, greaterThanOrEqualTo(48));
    expect(relaxedSize.height, greaterThanOrEqualTo(48));

    await tapMenuControl(tester, 'reader-panel-back-button');
    await tapMenuControl(tester, 'reader-settings-open-spacing');
    final fontSwitch = find.byKey(const ValueKey('reader-font-picker-button'));
    expect(fontSwitch, findsOneWidget);
    final fontSwitchSize = tester.getSize(fontSwitch);
    expect(fontSwitchSize.width, greaterThanOrEqualTo(48));
    expect(fontSwitchSize.height, greaterThanOrEqualTo(48));
  });

  testWidgets('菜单图标按钮边缘区域可点击', (tester) async {
    var closeCalls = 0;
    await pumpReaderMenu(tester, onClose: () => closeCalls++);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    final settingsClose = find.byKey(
      const ValueKey('reader-settings-close-button'),
    );
    expect(settingsClose, findsOneWidget);
    final settingsCloseBox = tester.getTopLeft(settingsClose);
    await tester.tapAt(settingsCloseBox + const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(settingsClose, findsNothing);

    final menuClose = find.byKey(const ValueKey('reader-menu-close-button'));
    expect(menuClose, findsOneWidget);
    final menuCloseBox = tester.getTopLeft(menuClose);
    await tester.tapAt(menuCloseBox + const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(closeCalls, 1);
  });

  testWidgets('连续设置操作不会覆盖前一个配置变更', (tester) async {
    await pumpReaderMenu(tester);

    // Open settings panel
    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    final originalTextSize = provider.readConfig.textSize;
    final originalLineSpacing = provider.readConfig.lineSpacing;

    // Tap font-size-increase first
    await tester.tap(find.byKey(const ValueKey('reader-font-size-increase')));
    await tester.pumpAndSettle();

    final lineSpacingBtn = find.byKey(
      const ValueKey('reader-line-spacing-increase'),
    );
    expect(lineSpacingBtn, findsOneWidget);
    await tester.ensureVisible(lineSpacingBtn);
    await tester.tap(lineSpacingBtn);
    await tester.pumpAndSettle();

    // Both changes must be preserved — font-size increment not overwritten
    expect(provider.readConfig.textSize, originalTextSize + 1);
    expect(provider.readConfig.lineSpacing, greaterThan(originalLineSpacing));
  });

  testWidgets('连续点击同一设置控件会累计变更', (tester) async {
    await pumpReaderMenu(tester);

    await tester.tap(find.byKey(const ValueKey('reader-menu-action-settings')));
    await tester.pumpAndSettle();

    final originalTextSize = provider.readConfig.textSize;
    final fontSizeIncrease = find.byKey(
      const ValueKey('reader-font-size-increase'),
    );
    expect(fontSizeIncrease, findsOneWidget);

    await tester.tap(fontSizeIncrease);
    await tester.pumpAndSettle();
    await tester.tap(fontSizeIncrease);
    await tester.pumpAndSettle();

    expect(provider.readConfig.textSize, originalTextSize + 2);
  });
}

class _DelayedProgressRepository extends BookRepository {
  _DelayedProgressRepository(
    DatabaseService databaseService, {
    this.failFirst = true,
  }) : super(databaseService: databaseService);

  final bool failFirst;

  final releaseFirst = Completer<void>();
  int writes = 0;
  bool get firstWriteStarted => writes > 0;

  @override
  Future<int> updateBookProgress({
    required String bookUrl,
    required int chapterIndex,
    required int chapterPos,
    String? chapterTitle,
  }) async {
    if (++writes == 1) {
      await releaseFirst.future;
      if (failFirst) throw StateError('Simulated write failure');
    }
    return super.updateBookProgress(
      bookUrl: bookUrl,
      chapterIndex: chapterIndex,
      chapterPos: chapterPos,
      chapterTitle: chapterTitle,
    );
  }
}

class _RecordingStatsRepository extends ReadingStatsRepository {
  _RecordingStatsRepository(
    DatabaseService databaseService, {
    this.blockWrites = false,
  }) : super(databaseService: databaseService);

  final bool blockWrites;
  final releaseWrites = Completer<void>();

  final writtenUrls = <String>[];
  final writtenReadTimes = <int>[];

  @override
  Future<void> saveReadingStats(ReadingStats stats) async {
    writtenUrls.add(stats.bookUrl);
    writtenReadTimes.add(stats.totalReadTime);
    if (blockWrites) {
      await releaseWrites.future;
    } else {
      await super.saveReadingStats(stats);
    }
  }
}

class _GatedReplaceService implements EffectiveReplaceService {
  late Completer<void> started;
  late Completer<void> release;
  bool _gate = false;

  void gateNextPagination() {
    started = Completer<void>();
    release = Completer<void>();
    _gate = true;
  }

  @override
  Future<List<ReplaceRule>> getEffectiveRules({
    String? bookUrl,
    int? chapterIndex,
    required String bookName,
    required String bookAuthor,
  }) async {
    if (_gate) {
      _gate = false;
      started.complete();
      await release.future;
    }
    return const [];
  }

  @override
  String applyReplaceRules(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) => EffectiveReplaceService.instance.applyReplaceRules(
    content,
    rules,
    isTitle: isTitle,
  );

  @override
  String prepareDisplayContent(String content, List<ReplaceRule> rules) =>
      EffectiveReplaceService.instance.prepareDisplayContent(content, rules);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

class _FakeTTSService extends TTSService {
  final List<TTSServiceDelegate> delegates = <TTSServiceDelegate>[];
  int setContentCalls = 0;
  int playCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  List<String> lastContent = <String>[];
  TTSState _state = TTSState.stopped;

  @override
  bool get isSystemTtsAvailable => true;

  @override
  TTSState get state => _state;

  @override
  bool get isPlaying => _state == TTSState.playing;

  @override
  bool get isPaused => _state == TTSState.paused;

  @override
  bool get isStopped => _state == TTSState.stopped;

  @override
  void addDelegate(TTSServiceDelegate delegate) {
    delegates.add(delegate);
  }

  @override
  void removeDelegate(TTSServiceDelegate delegate) {
    delegates.remove(delegate);
  }

  @override
  Future<void> setContent(List<String> content) async {
    setContentCalls++;
    lastContent = List<String>.from(content);
  }

  @override
  Future<void> play() async {
    playCalls++;
    _state = TTSState.playing;
    for (final delegate in delegates) {
      delegate.onTTSStateChanged(TTSState.playing);
    }
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _state = TTSState.paused;
    for (final delegate in delegates) {
      delegate.onTTSStateChanged(TTSState.paused);
    }
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _state = TTSState.stopped;
    for (final delegate in delegates) {
      delegate.onTTSStateChanged(TTSState.stopped);
    }
  }
}

class _NoopBrightnessControlService implements BrightnessControlService {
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

class _ControlledClearCache extends ChapterCacheService {
  int calls = 0;
  bool? throwOnFailure;
  Completer<int>? pending;
  @override
  Future<int> clearAllCache(String bookUrl, {bool throwOnFailure = false}) {
    calls++;
    this.throwOnFailure = throwOnFailure;
    return (pending = Completer<int>()).future;
  }
}

class _NoDiskProgress extends BookRepository {
  @override
  Future<int> updateBookProgress({
    required String bookUrl,
    required int chapterIndex,
    required int chapterPos,
    String? chapterTitle,
  }) async => 1;
}
