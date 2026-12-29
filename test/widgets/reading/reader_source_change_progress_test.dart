import 'dart:async';
import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:battery_plus_platform_interface/battery_plus_platform_interface.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/pages/reader/reader_page.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:legado_ios/widgets/reading/text_page_widget.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/source_change_mocks.dart';
import '../../test_utils/test_environment.dart';

void main() {
  Future<void> switchSource(
    WidgetTester tester, {
    bool viaDetails = false,
    bool continueReading = false,
    bool trial = false,
    bool sameUrl = false,
    bool scroll = false,
    bool cancelSlowRequest = false,
    bool dismissDuringCommit = false,
    bool trialFromSearch = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final battery = BatteryPlatform.instance;
    BatteryPlatform.instance = _Battery();
    addTearDown(() => BatteryPlatform.instance = battery);

    const original = 'https://original.example/book';
    final oldUrl = trial
        ? TrialBookUrl.scoped(original, 'https://original.example')
        : original;
    final targetUrl = sameUrl ? original : 'https://replacement.example/book';
    final unshelved = trial || trialFromSearch;
    final startInDetails = continueReading || unshelved;
    const chapterTitle = '第1章 出发';
    final targetBody = '替换书源正文，阅读器应在同一章节继续阅读。' * 45;
    final slowBody = cancelSlowRequest ? Completer<String>() : null;
    var offline = false;
    final oldSource = BookSource(
      bookSourceUrl: 'https://original.example',
      bookSourceName: '原书源',
    );
    final targetSource = BookSource(
      bookSourceUrl: 'https://replacement.example',
      bookSourceName: '新书源',
    );
    final oldBook = Book(
      bookUrl: oldUrl,
      origin: oldSource.bookSourceUrl,
      originName: oldSource.bookSourceName,
      name: '测试图书',
      author: '测试作者',
      durChapterTitle: chapterTitle,
      durChapterTime: 1,
      totalChapterNum: 1,
    );
    final oldChapter = BookChapter(
      bookUrl: oldUrl,
      url: '$oldUrl/1',
      title: chapterTitle,
      index: 0,
    );

    final database = DatabaseService.instance;
    final books = BookRepository(databaseService: database);
    final chapters = ChapterRepository(databaseService: database);
    final delayedCache = dismissDuringCommit
        ? _DelayedSourceCache(database, targetSource.bookSourceUrl)
        : null;
    final cache =
        delayedCache ?? ChapterCacheRepository(databaseService: database);

    final sources = MockBookSourceRepository();
    when(
      sources.getBookSourceByUrl(oldSource.bookSourceUrl),
    ).thenAnswer((_) async => oldSource);
    when(
      sources.getBookSourceByUrl(targetSource.bookSourceUrl),
    ).thenAnswer((_) async => targetSource);
    final service = MockBookSourceService();
    when(service.getEnabledSources()).thenAnswer((_) async => [targetSource]);
    when(
      service.getBookInfo(
        oldSource,
        original,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((_) async => oldBook);
    when(
      service.searchBook(
        targetSource,
        oldBook.name,
        author: anyNamed('author'),
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
        maxResults: anyNamed('maxResults'),
        page: anyNamed('page'),
        searchId: anyNamed('searchId'),
      ),
    ).thenAnswer(
      (_) async => [
        SearchBook(
          bookUrl: targetUrl,
          name: oldBook.name,
          author: oldBook.author,
          origin: targetSource.bookSourceUrl,
          originName: targetSource.bookSourceName,
        ),
      ],
    );
    when(
      service.getBookInfo(
        targetSource,
        targetUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer(
      (_) async => Book(
        bookUrl: targetUrl,
        tocUrl: '$targetUrl/toc',
        origin: targetSource.bookSourceUrl,
        originName: targetSource.bookSourceName,
        name: oldBook.name,
        author: oldBook.author,
      ),
    );
    when(
      service.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((_) async {
      if (offline) throw StateError('offline');
      return [
        if (!sameUrl)
          BookChapter(
            bookUrl: targetUrl,
            url: '$targetUrl/preface',
            title: '序章',
            index: 0,
          ),
        BookChapter(
          bookUrl: targetUrl,
          url: '$targetUrl/1',
          title: chapterTitle,
          index: sameUrl ? 0 : 1,
        ),
      ];
    });
    when(
      service.probeChapterContent(
        targetSource,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer(
      (_) async => (
        content: slowBody == null ? targetBody : await slowBody.future,
        saveVariables: null,
      ),
    );

    final sourceChange = ChangeSourceProvider(
      bookRepository: books,
      bookSourceRepository: sources,
      chapterRepository: chapters,
      chapterCacheRepository: cache,
      bookSourceService: service,
    );
    addTearDown(sourceChange.dispose);

    await tester.runAsync(() async {
      final environment = await TestEnvironment.setup();
      final db = await openDatabase(
        inMemoryDatabasePath,
        singleInstance: false,
      );
      await database.recreateSchemaForTest(db);
      await database.setTestDatabase(db);
      addTearDown(() async {
        database.clearTestDatabase();
        await db.close();
        await environment.tearDown();
      });
      if (!unshelved) await books.insertOrUpdateBook(oldBook);
      if (!trialFromSearch) {
        await chapters.insertOrUpdateChapters([oldChapter]);
        await cache.writeOnlineChapter(
          oldBook,
          oldChapter,
          '原书正文字数足够，先正常进入阅读器后打开换源面板。' * 45,
        );
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('reader.guide.pages', true);
    await prefs.setBool('reader.guide.scroll', true);
    if (scroll) {
      await prefs.setString(
        ReadConfigManager.configKey,
        jsonEncode(
          ReadConfig.defaultConfig
              .copyWith(pageAnim: PageFlipAnimation.scroll.index)
              .toJson(),
        ),
      );
    }

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => trialFromSearch
              ? BookInfoPage.fromSearchResult(
                  SearchBook(
                    bookUrl: original,
                    name: oldBook.name,
                    author: oldBook.author,
                    origin: oldBook.origin,
                    originName: oldBook.originName,
                  ),
                )
              : startInDetails
              ? BookInfoPage.fromBook(oldBook)
              : ReaderPage(book: oldBook),
        ),
        ...getBookRoutes(),
      ],
    );
    addTearDown(router.dispose);
    final preloader = PreloadService(
      chapterRepository: chapters,
      bookSourceRepository: sources,
      chapterCacheService: ChapterCacheService(),
      battery: Battery(),
      connectivity: Connectivity(),
      loadConfig: () async => const PreloadConfig(enabled: false),
    );
    addTearDown(preloader.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<SharedPreferences>.value(value: prefs),
          Provider<BookSourceRepository>.value(value: sources),
          Provider<BookSourceService>.value(value: service),
          Provider<BookRepository>.value(value: books),
          Provider<ChapterRepository>.value(value: chapters),
          Provider(
            create: (_) => ReadingStatsRepository(databaseService: database),
          ),
          Provider(
            create: (_) => BookmarkRepository(databaseService: database),
          ),
          Provider<PreloadService>.value(value: preloader),
          ChangeNotifierProvider(
            create: (_) => BookshelfProvider(databaseService: database),
          ),
          ChangeNotifierProvider.value(value: sourceChange),
          Provider<FontLoaderService>(create: (_) => FontLoaderService()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    Future<void> pumpUntil(bool Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!condition() && DateTime.now().isBefore(deadline)) {
        // FFI SQLite/file I/O completes on the real clock, not widget time.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    Future<void> tapKey(String key) async {
      final button = find.byKey(ValueKey(key));
      await pumpUntil(() => button.hitTestable().evaluate().isNotEmpty);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    try {
      final pages = find.byType(TextPageWidget);
      late ReadBookProvider reader;
      if (trialFromSearch) {
        await tapKey('book-info-change-source');
      } else {
        if (startInDetails) await tapKey('book-info-primary-action');
        await pumpUntil(() => pages.evaluate().isNotEmpty);
        reader = tester.element(pages.first).read<ReadBookProvider>();
        await tester.pumpAndSettle();
        expect(reader.errorMessage, isNull);
        expect(reader.currentChapter?.title, chapterTitle);
        expect(find.bySemanticsLabel(RegExp('原书正文')), findsWidgets);
        await tester.tapAt(const Offset(195, 360));
        await tester.pumpAndSettle();
        if (viaDetails) {
          await tapKey('reader-menu-action-more');
          await tester.tap(find.text('书籍详情'));
          await tapKey('book-info-change-source');
        } else {
          await tapKey('reader-menu-action-change-source');
        }
      }
      await pumpUntil(
        () => find.text('新书源').hitTestable().evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.text('新书源'), findsOneWidget);
      final before = await tester.runAsync(() => books.getBookByUrl(oldUrl));
      await tester.tap(find.text('新书源'));
      final confirm = find.text('确认切换');
      final confirmSuggested = find.text('确认此位置并切换');
      await pumpUntil(
        () =>
            confirm.hitTestable().evaluate().isNotEmpty ||
            confirmSuggested.hitTestable().evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      final targetIndex = sameUrl ? 0 : 1;
      if (trialFromSearch && confirmSuggested.evaluate().isNotEmpty) {
        final choose = find.text('改选章节');
        await tester.ensureVisible(choose);
        await tester.tap(choose);
        await tester.pumpAndSettle();
        await tester.tap(find.text('${targetIndex + 1} · $chapterTitle'));
        await tester.pumpAndSettle();
      }
      expect(
        find.text('目录第 ${targetIndex + 1} 项 · $chapterTitle'),
        findsWidgets,
      );
      if (!unshelved) {
        final flushed = await tester.runAsync(() => books.getBookByUrl(oldUrl));
        expect(flushed!.durChapterTime, greaterThan(before!.durChapterTime));
      }
      await tester.tap(confirm);
      if (slowBody != null) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('正在切换书源…'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tapKey('reader-menu-close-button');
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(340, 530));
        await tester.pumpAndSettle();
        expect(reader.currentPageIndex, 1, reason: '返回后不应等网络请求结束才能翻页');
        slowBody.completeError(StateError('迟到的请求错误'));
        await tester.pumpAndSettle();
        expect(sourceChange.errorMessage, isNull);
        expect(reader.currentBook?.origin, oldSource.bookSourceUrl);
        expect(find.bySemanticsLabel(RegExp('原书正文')), findsWidgets);
        return;
      }
      if (delayedCache != null) {
        await pumpUntil(() => delayedCache.started);
        expect(delayedCache.started, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('change-source-back')), findsNothing);
        expect(find.byType(BookInfoPage), findsOneWidget);
        await tapKey('book-info-primary-action');
        expect(find.byType(BookInfoPage), findsOneWidget);
        expect(reader.currentBook?.origin, oldSource.bookSourceUrl);
        delayedCache.resume.complete();
      }
      if (trialFromSearch) {
        await pumpUntil(() => find.text('书源已更换').evaluate().isNotEmpty);
        expect(find.text('书源已更换'), findsOneWidget);
        offline = true;
        await tapKey('book-info-primary-action');
        await pumpUntil(() => pages.evaluate().isNotEmpty);
        reader = tester.element(pages.first).read<ReadBookProvider>();
      } else {
        await pumpUntil(
          () =>
              reader.currentBook?.origin == targetSource.bookSourceUrl ||
              sourceChange.errorMessage != null,
        );
      }
      expect(sourceChange.errorMessage, isNull);
      if (viaDetails) {
        await pumpUntil(() => find.text('书源已更换').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.text('新书源'), findsOneWidget);
        if (continueReading) {
          await tapKey('book-info-primary-action');
        } else {
          await tester.pageBack();
        }
      }
      await tester.pumpAndSettle();
      expect(
        reader.currentBook?.bookUrl,
        unshelved
            ? TrialBookUrl.scoped(targetUrl, targetSource.bookSourceUrl)
            : targetUrl,
      );
      expect(reader.currentBook?.origin, targetSource.bookSourceUrl);
      expect(reader.currentChapter?.title, chapterTitle);
      expect(reader.currentChapterIndex, targetIndex);
      expect(reader.currentChapterContent, contains(targetBody));
      expect(find.byType(ReaderPage, skipOffstage: false), findsOneWidget);
      expect(find.byType(ReaderMenuWidget), findsNothing);
      expect(find.bySemanticsLabel(RegExp('替换书源正文')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('原书正文')), findsNothing);
      await tester.runAsync(() async {
        final stored = await books.getBookByUrl(targetUrl);
        if (unshelved) {
          expect(stored, isNull);
          expect(await chapters.getChaptersByBookUrl(targetUrl), isEmpty);
          final edition = reader.currentBook!;
          final directory = await chapters.getChaptersByBookUrl(
            edition.bookUrl,
          );
          expect(directory.map((chapter) => chapter.title), [
            '序章',
            chapterTitle,
          ]);
          expect(
            await cache.readOnlineChapter(edition, directory[targetIndex]),
            targetBody,
          );
        } else {
          expect(stored?.origin, targetSource.bookSourceUrl);
          expect(stored?.durChapterIndex, targetIndex);
          expect(stored?.durChapterPos, 0);
          if (!sameUrl) {
            expect(await books.getBookByUrl(oldUrl), isNull);
            expect(await chapters.getChaptersByBookUrl(oldUrl), isEmpty);
          }
        }
      });
      expect(reader.currentPageIndex, 0);
      // A scroll tap advances 90% of a viewport, so two taps cross a page.
      for (var n = 0; n < (scroll ? 2 : 1); n++) {
        await tester.tapAt(const Offset(340, 530));
        await tester.pumpAndSettle();
      }
      expect(reader.currentPageIndex, 1);
      await tester.tapAt(const Offset(195, 360));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderMenuWidget), findsOneWidget);
      if (startInDetails) {
        await tapKey('reader-menu-back-button');
        await tester.pumpAndSettle();
        await pumpUntil(() => find.text('新书源').evaluate().isNotEmpty);
        expect(find.text('新书源'), findsOneWidget);
        expect(find.text('原书源'), findsNothing);
        await tapKey('book-info-primary-action');
        await pumpUntil(() => pages.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        final reopened = tester.element(pages.first).read<ReadBookProvider>();
        expect(reopened.currentBook?.origin, targetSource.bookSourceUrl);
        expect(reopened.currentChapterIndex, targetIndex);
        expect(reopened.currentPageIndex, 1);
        expect(find.bySemanticsLabel(RegExp('替换书源正文')), findsWidgets);
      }
    } finally {
      if (delayedCache != null && !delayedCache.resume.isCompleted) {
        delayedCache.resume.complete();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      var saved = false;
      unawaited(
        BookReadingService.waitForProgressWrites().then((_) {
          saved = true;
        }),
      );
      await pumpUntil(() => saved);
      BookSourceAnalytics().dispose();
      RuleJsExecutor.instance.dispose();
      await tester.pump();
    }
  }

  testWidgets('书架已收藏图书：阅读器保存进度后可换源且定位至同一章', switchSource);
  testWidgets(
    '从详情换源后返回：同链接、同章同页也刷新正文并能滚动',
    (tester) =>
        switchSource(tester, viaDetails: true, sameUrl: true, scroll: true),
  );
  testWidgets(
    '详情换源后继续阅读使用原阅读页，退出再进入仍保留新源和进度',
    (tester) => switchSource(tester, viaDetails: true, continueReading: true),
  );
  testWidgets(
    '确认换源后缓存延迟，连按返回仍更新详情及原阅读页',
    (tester) => switchSource(
      tester,
      viaDetails: true,
      continueReading: true,
      dismissDuringCommit: true,
    ),
  );
  testWidgets(
    '搜索详情首次试读前换源，离线使用已验证的新目录和正文',
    (tester) => switchSource(tester, trialFromSearch: true),
  );
  testWidgets(
    '试读中换源不自动上架，退出再试读沿用新源缓存和进度',
    (tester) => switchSource(tester, viaDetails: true, trial: true),
  );
  testWidgets(
    '换源等正文时返回，立即恢复旧书翻页且忽略迟到错误',
    (tester) => switchSource(tester, cancelSlowRequest: true),
  );
}

class _DelayedSourceCache extends ChapterCacheRepository {
  _DelayedSourceCache(DatabaseService database, this.origin)
    : super(databaseService: database);

  final String origin;
  final resume = Completer<void>();
  bool started = false;

  @override
  Future<void> writeOnlineChapter(
    Book book,
    BookChapter chapter,
    String body,
  ) async {
    if (book.origin == origin) {
      started = true;
      await resume.future;
    }
    await super.writeOnlineChapter(book, chapter, body);
  }
}

class _Battery extends BatteryPlatform {
  @override
  Future<int> get batteryLevel async => 100;

  @override
  Stream<BatteryState> get onBatteryStateChanged => const Stream.empty();
}
