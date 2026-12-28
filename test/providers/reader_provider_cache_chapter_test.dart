import 'dart:async';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_book_result.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/source_change_mocks.dart';
import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final online in [false, true]) {
    final mode = online ? 'online refetch' : 'cache-first retry';
    for (final (scenario, superseded, exited) in [
      ('resumes B without a page turn', false, false),
      ('never writes after newer navigation', true, false),
      ('never writes after disposal', false, true),
    ]) {
      test('$mode $scenario', () async {
        final database = await _setUpIsolatedStorage();
        final book = Book(
          bookUrl: Uri.https(
            'source.example',
            '/retry-$mode-$scenario',
          ).toString(),
          origin: 'https://source.example',
        );
        await BookRepository(
          databaseService: database,
        ).insertOrUpdateBook(book);
        final repository = _ProgressRepository(book);
        final cache = _RetryCache();
        await ChapterRepository(
          databaseService: database,
        ).insertOrUpdateChapters([
          _chapter(book.bookUrl, 'A', 0),
          _chapter(book.bookUrl, 'B', 1),
        ]);
        BookReadingService service() => BookReadingService(
          bookRepository: repository,
          chapterCacheService: cache,
        );
        final first = service();
        final provider = await _createProvider(first, stats: _InMemoryStats());
        var disposed = false;
        addTearDown(() {
          if (!disposed) provider.dispose();
        });
        await provider.openBook(book, pageSize: const Size(400, 600));
        expect(provider.errorMessage, isNull);
        expect(provider.currentPage?.chapterIndex, 0);
        await first.finishPreloading();
        await provider.jumpToChapter(1);
        expect(provider.errorMessage, isNotNull);
        expect(provider.currentChapterIndex, 1);
        expect(repository.writes, isEmpty);

        final retry = online
            ? provider.refetchCurrentChapterOnline()
            : provider.refreshCurrentChapter();
        await cache.retryStarted.future;
        if (superseded) {
          final newer = service();
          await newer.openBook(book);
          final revision = newer.reserveNavigationRevision();
          await newer.saveProgress(
            chapterIndex: 0,
            chapterPos: 3,
            navigationRevision: revision,
          );
          await newer.finishPreloading();
        }
        if (exited) {
          provider.dispose();
          disposed = true;
        }
        cache.recovery.complete();
        await retry;
        if (!exited) {
          expect(provider.errorMessage, isNull);
          expect(provider.currentPage?.chapterIndex, 1);
          expect(repository.writes, superseded ? [(0, 3)] : [(1, 0)]);
          provider.dispose();
          disposed = true;
        }
        await first.finishPreloading();
        final reopened = service();
        await reopened.openBook(book);
        expect(reopened.currentChapterIndex, superseded || exited ? 0 : 1);
        if (superseded) expect(repository.writes, [(0, 3)]);
        if (exited) expect(repository.writes, isEmpty);
        await reopened.finishPreloading();
      });
    }
  }

  for (final (scenario, sameUrl, edit) in [
    ('accepts the reader flush', false, null),
    ('accepts the reader flush', true, null),
    ('rejects a cover edit while the panel is open', false, 'cover'),
    ('rejects removal while the panel is open', false, 'delete'),
    ('rejects a newer position after alignment', false, 'position'),
  ]) {
    test('shelf source switch $scenario (same URL: $sameUrl)', () async {
      final database = await _setUpIsolatedStorage();
      final books = BookRepository(databaseService: database);
      final chapters = ChapterRepository(databaseService: database);
      final original = Book(
        bookUrl: 'https://source.example/original',
        origin: 'https://source.example',
        name: '测试书籍',
        author: '作者',
        group: 5,
        totalChapterNum: 2,
        durChapterIndex: 1,
        durChapterTitle: '第2章',
        durChapterTime: 1,
      );
      await books.insertLocalBook(original, [
        _chapter(original.bookUrl, 'original-0', 0),
        _chapter(original.bookUrl, 'original-1', 1),
      ], chapters);
      final reading = BookReadingService(
        bookRepository: books,
        chapterCacheService: _SwitchCache(original.bookUrl, false),
      );
      final reader = await _createProvider(reading, stats: _InMemoryStats());
      addTearDown(() async {
        reader.dispose();
        await BookReadingService.waitForProgressWrites();
        await reading.finishPreloading();
      });
      await reader.openBook(original, pageSize: const Size(400, 600));
      expect(reader.errorMessage, isNull);
      expect(reader.currentChapterIndex, 1);

      final targetUrl = sameUrl
          ? original.bookUrl
          : 'https://target.example/replacement';
      final source = BookSource(
        bookSourceUrl: 'https://target.example',
        bookSourceName: '目标书源',
      );
      final sources = MockBookSourceRepository();
      final sourceService = MockBookSourceService();
      final targetChapters = [
        _chapter(targetUrl, 'preface', 0).copyWith(title: '序言'),
        _chapter(targetUrl, 'target-1', 1).copyWith(title: '第1章'),
        _chapter(targetUrl, 'target-2', 2).copyWith(title: '第2章'),
      ];
      when(
        sources.getBookSourceByUrl(source.bookSourceUrl),
      ).thenAnswer((_) async => source);
      when(
        sourceService.getChapterList(
          source,
          any,
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer((_) async => targetChapters);
      when(
        sourceService.probeChapterContent(
          source,
          any,
          any,
          nextChapterUrl: anyNamed('nextChapterUrl'),
          timeout: anyNamed('timeout'),
        ),
      ).thenAnswer(
        (_) async => (content: _replacementBody, saveVariables: null),
      );

      final cache = ChapterCacheRepository(databaseService: database);
      final switcher = ChangeSourceProvider(
        bookRepository: books,
        bookSourceRepository: sources,
        chapterRepository: chapters,
        chapterCacheRepository: cache,
        bookSourceService: sourceService,
      );
      addTearDown(switcher.dispose);
      await switcher.initWithBook(reader.currentBook!);
      final oldTimestamp = switcher.currentBook!.durChapterTime;

      // This is the actual ordering of the reader's change-source panel.
      await reader.beforeSourceChange();
      final flushed = await books.getBookByUrl(original.bookUrl);
      expect(flushed!.durChapterTime, greaterThan(oldTimestamp));
      const customCover = 'https://source.example/custom-cover';
      if (edit == 'cover') {
        await books.updateCustomCover(original.bookUrl, customCover);
      } else if (edit == 'delete') {
        await books.deleteBook(original.bookUrl);
      }
      var aligned = false;
      final changed = await switcher.changeSource(
        SearchBookResult.fromSearchBook(
          SearchBook(
            bookUrl: targetUrl,
            tocUrl: 'https://target.example/toc',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            name: original.name,
            author: original.author,
          ),
          similarity: 1,
        ),
        readerBook: reader.currentBook,
        reviewAlignment: (alignment) async {
          aligned = true;
          expect(alignment.oldTitle, '第2章');
          expect(alignment.suggestedIndex, 2);
          return alignment.suggestedIndex;
        },
        onPrepareReader: (book, directory, body) async {
          await reader.prepareSource(book, directory, body);
          if (edit == 'position') {
            await books.updateBookProgress(
              bookUrl: original.bookUrl,
              chapterIndex: 0,
              chapterPos: 38,
              chapterTitle: '第1章',
            );
          }
        },
      );

      if (edit != null) {
        expect(changed, isNull);
        expect(switcher.errorMessage, contains('原书籍已更新'));
        expect(switcher.errorMessage, isNot(contains('Bad state')));
        expect(aligned, edit == 'position');
        expect(await books.getBookByUrl(targetUrl), isNull);
        expect(await chapters.getChapterCount(targetUrl), 0);
        final oldShelf = await books.getBookByUrl(original.bookUrl);
        if (edit == 'delete') {
          expect(oldShelf, isNull);
        } else {
          expect(oldShelf?.origin, original.origin);
          expect(await chapters.getChapterCount(original.bookUrl), 2);
          if (edit == 'cover') {
            expect(oldShelf?.customCoverUrl, customCover);
          } else {
            expect(oldShelf?.durChapterTitle, '第1章');
            expect(oldShelf?.durChapterPos, 38);
          }
        }
        // Keep the stale reader from writing over the simulated change when
        // torn down. The source panel can explicitly cancel the handoff.
        expect(reader.currentBook?.origin, original.origin);
        return;
      }

      expect(switcher.errorMessage, isNull);
      expect(changed, isNotNull);
      await reader.activatePreparedSource(changed!);

      expect(reader.currentBook?.origin, source.bookSourceUrl);
      expect(reader.currentChapter?.index, 2);
      expect(reader.currentChapterContent, contains(_replacementBody));
      final stored = await books.getBookByUrl(targetUrl);
      expect(stored?.group, 5);
      expect(stored?.durChapterIndex, 2);
      expect(stored?.durChapterTitle, '第2章');
      expect(stored?.durChapterPos, 0);
      expect(await chapters.getChapterCount(targetUrl), 3);
      expect(
        await cache.readOnlineChapter(stored!, targetChapters.last),
        _replacementBody,
      );
      if (!sameUrl) {
        expect(await books.getBookByUrl(original.bookUrl), isNull);
      }
    });
  }

  test(
    'source switch repaginates if the viewport changes before publish',
    () async {
      final database = await _setUpIsolatedStorage();
      final (provider, replacement, chapters) = await _prepareSourceSwitch(
        database,
      );

      await provider.onPageSizeChanged(const Size(280, 600));
      await provider.activatePreparedSource(replacement);

      expect(
        provider.currentPages.map((page) => page.width),
        everyElement(280),
      );
      expect(provider.currentPage?.chapterIndex, 1);
      expect(provider.currentPage?.textStart, 0);
      expect(provider.currentBook?.durChapterPos, 0);
      expect(provider.currentChapter?.isCached, isFalse);
      expect(provider.currentChapter?.url, chapters[1].url);
    },
  );

  test(
    'cache inspection and resize failure keep the committed chapter usable',
    () async {
      final database = await _setUpIsolatedStorage();
      final rules = _ResizeRules();
      final (provider, replacement, chapters) = await _prepareSourceSwitch(
        database,
        rules: rules,
        failCacheRead: true,
      );
      await provider.onPageSizeChanged(const Size(280, 600));
      rules.fail = true;
      await provider.activatePreparedSource(replacement);
      expect(provider.currentBook?.origin, replacement.origin);
      expect(provider.currentChapter?.url, chapters[1].url);
      expect(provider.currentChapter?.isCached, isFalse);
      expect(provider.currentChapterContent, contains(_replacementBody));
      expect(provider.currentPage?.textStart, 0);
      expect(provider.currentPage?.width, 400);
      rules.fail = false;
      await provider.onPageSizeChanged(const Size(300, 600));
      expect(provider.currentPage?.width, 300);
      await provider.saveProgress();
      final saved = await BookRepository(
        databaseService: database,
      ).getBookByUrl(replacement.bookUrl);
      expect(saved?.durChapterIndex, 1);
      expect(saved?.durChapterPos, 0);
    },
  );

  test('a nonempty but invalid cache is not offered after switching', () async {
    final database = await _setUpIsolatedStorage();
    final (provider, replacement, chapters) = await _prepareSourceSwitch(
      database,
    );
    final cache = ChapterCacheRepository(databaseService: database);
    await cache.writeOnlineChapter(replacement, chapters[1], _replacementBody);
    final file = (await cache.findOnlineChapter(replacement, chapters[1]))!;
    await file.writeAsString('{"comic_id":42}');
    await provider.activatePreparedSource(replacement);
    expect(provider.currentChapter?.isCached, isFalse);
    expect(provider.currentChapterContent, contains(_replacementBody));
  });

  test(
    'offline next failure can return to the saved source switch chapter',
    () async {
      final database = await _setUpIsolatedStorage();
      final (provider, replacement, chapters) = await _prepareSourceSwitch(
        database,
      );
      await ChapterCacheRepository(
        databaseService: database,
      ).writeOnlineChapter(replacement, chapters[1], _replacementBody);
      await provider.activatePreparedSource(replacement);
      expect(provider.currentChapter?.isCached, isTrue);

      expect(await provider.nextChapter(), isFalse);
      expect(provider.errorMessage, isNotNull);
      expect(provider.currentChapterIndex, 2);
      expect(provider.chapters[1].isCached, isTrue);

      await provider.jumpToChapter(1, cacheOnly: true);
      expect(provider.errorMessage, isNull);
      expect(provider.currentPage?.chapterIndex, 1);
      expect(provider.currentPage?.textStart, 0);
      expect(provider.currentChapterContent, contains(_replacementBody));
    },
  );

  test('普通缓存异常不污染阅读器主错误状态', () async {
    final readingService = _FakeBookReadingService(
      onCache: (_) async => throw StateError('disk full'),
    );
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    var notifications = 0;
    provider.addListener(() => notifications++);

    final success = await provider.cacheChapter(0);

    expect(success, isFalse);
    expect(provider.errorMessage, isNull);
    expect(provider.needsLoginException, isNull);
    expect(notifications, 0);
  });

  test('登录异常保留恢复语义但不触发全屏错误状态', () async {
    final exception = NeedsLoginException(
      bookSourceName: '测试书源',
      bookSourceUrl: 'https://source.example',
      domain: 'source.example',
      cookieKey: 'session',
      message: 'missing cookie',
    );
    final readingService = _FakeBookReadingService(
      onCache: (_) async => throw exception,
    );
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    var notifications = 0;
    provider.addListener(() => notifications++);

    final success = await provider.cacheChapter(0);

    expect(success, isFalse);
    expect(provider.needsLoginException, same(exception));
    expect(provider.errorMessage, isNull);
    expect(notifications, 1);
  });

  test('缓存完成前切换书籍不更新新书状态', () async {
    final completer = Completer<bool>();
    final readingService = _FakeBookReadingService(
      onCache: (_) => completer.future,
    );
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    var notifications = 0;
    provider.addListener(() => notifications++);

    final resultFuture = provider.cacheChapter(0);
    readingService.book = Book(bookUrl: 'book://second');
    completer.complete(true);

    expect(await resultFuture, isFalse);
    expect(notifications, 0);
  });

  test('pay refresh preserves the chapter selected while TOC loads', () async {
    final loadStarted = Completer<void>();
    final loadCompleter = Completer<void>();
    CancelToken? loadToken;
    CancelToken? refreshToken;
    final readingService = _FakeBookReadingService(
      onCache: (_) async => true,
      onLoadChapters: ({required forceRefresh, cancelToken}) {
        expect(forceRefresh, isTrue);
        loadToken = cancelToken;
        loadStarted.complete();
        return loadCompleter.future;
      },
      onRefreshCurrentChapter: ({cancelToken}) async {
        refreshToken = cancelToken;
        return 'fresh content';
      },
    );
    readingService.chapterList
      ..clear()
      ..addAll(<BookChapter>[
        _chapter('book://first', 'old/0', 0),
        _chapter('book://first', 'old/1', 1),
        _chapter('book://first', 'old/2', 2),
      ]);
    final provider = await _createProvider(readingService);
    addTearDown(provider.dispose);
    final token = CancelToken();

    final refresh = provider.refreshBookAfterPayAction(cancelToken: token);
    await loadStarted.future;
    readingService.currentIndex = 2;
    readingService.chapterList
      ..clear()
      ..addAll(<BookChapter>[
        _chapter('book://first', 'new/0', 0),
        _chapter('book://first', 'old/0', 1),
        _chapter('book://first', 'old/2', 2),
      ]);
    loadCompleter.complete();
    await refresh;

    expect(loadToken, same(token));
    expect(refreshToken, same(token));
    expect(readingService.jumpCalls, isEmpty);
    expect(
      provider.currentChapter?.url,
      'https://source.example/chapter/old/2',
    );
  });

  test(
    'disposing during pay refresh does not notify the disposed provider',
    () async {
      final loadStarted = Completer<void>();
      final loadCompleter = Completer<void>();
      final readingService = _FakeBookReadingService(
        onCache: (_) async => true,
        onLoadChapters: ({required forceRefresh, cancelToken}) {
          loadStarted.complete();
          return loadCompleter.future;
        },
      );
      final provider = await _createProvider(readingService);
      final token = CancelToken();

      final refresh = provider.refreshBookAfterPayAction(cancelToken: token);
      await loadStarted.future;
      provider.dispose();
      token.cancel('Reader disposed');
      loadCompleter.complete();

      await refresh;
    },
  );
}

typedef _LoadChaptersHandler =
    Future<void> Function({
      required bool forceRefresh,
      CancelToken? cancelToken,
    });

typedef _RefreshChapterHandler =
    Future<String> Function({CancelToken? cancelToken});

BookChapter _chapter(String bookUrl, String path, int index) => BookChapter(
  bookUrl: bookUrl,
  url: 'https://source.example/chapter/$path',
  title: '第${index + 1}章',
  index: index,
);

Future<ReadBookProvider> _createProvider(
  BookReadingService readingService, {
  ReadingStatsRepository? stats,
  EffectiveReplaceService? rules,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final databaseService = DatabaseService.instance;
  final provider = ReadBookProvider(
    readingStatsRepository:
        stats ?? ReadingStatsRepository(databaseService: databaseService),
    effectiveReplaceService: rules ?? EffectiveReplaceService.instance,
    bookmarkService: BookmarkService(
      bookmarkRepository: BookmarkRepository(databaseService: databaseService),
    ),
    configService: ReadConfigManager(sharedPreferences: prefs),
    brightnessService: _FakeBrightnessControlService(),
    ttsService: TTSService(),
    readingService: readingService,
  );
  await Future<void>.delayed(Duration.zero);
  return provider;
}

const _replacementBody = '新书源已选章节的正文。';

class _ResizeRules implements EffectiveReplaceService {
  bool fail = false;

  @override
  Future<List<ReplaceRule>> getEffectiveRules({
    String? bookUrl,
    int? chapterIndex,
    required String bookName,
    required String bookAuthor,
  }) async {
    if (fail) throw StateError('rules unavailable during resize');
    return const [];
  }

  @override
  String applyReplaceRules(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) => content;

  @override
  String prepareDisplayContent(String content, List<ReplaceRule> rules) =>
      content;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(ReadBookProvider, Book, List<BookChapter>)> _prepareSourceSwitch(
  DatabaseService database, {
  EffectiveReplaceService? rules,
  bool failCacheRead = false,
}) async {
  final original = Book(
    bookUrl: 'https://source.example/original',
    origin: 'https://source.example',
  );
  final replacement = Book(
    bookUrl: 'https://other.example/replacement',
    origin: 'https://other.example',
    durChapterIndex: 1,
    durChapterTitle: '第2章',
  );
  final bookRepository = BookRepository(databaseService: database);
  final chapterRepository = ChapterRepository(databaseService: database);
  await bookRepository.insertOrUpdateBook(original);
  await chapterRepository.insertOrUpdateChapters([
    _chapter(original.bookUrl, 'old', 0),
  ]);
  final reading = BookReadingService(
    bookRepository: bookRepository,
    chapterCacheService: _SwitchCache(original.bookUrl, failCacheRead),
  );
  final provider = await _createProvider(
    reading,
    stats: _InMemoryStats(),
    rules: rules,
  );
  addTearDown(() async {
    provider.dispose();
    await BookReadingService.waitForProgressWrites();
    await reading.finishPreloading();
  });
  await provider.openBook(original, pageSize: const Size(400, 600));
  expect(provider.errorMessage, isNull);
  await provider.beforeSourceChange();
  final chapters = [
    for (var index = 0; index < 3; index++)
      _chapter(replacement.bookUrl, 'replacement-$index', index),
  ];
  await provider.prepareSource(replacement, chapters, _replacementBody);
  final snapshot = (await bookRepository.getBookByUrl(original.bookUrl))!;
  expect(
    await bookRepository.commitSourceChange(
      snapshot,
      replacement,
      chapters,
      chapterRepository,
      true,
    ),
    isTrue,
  );
  return (provider, replacement, chapters);
}

class _SwitchCache extends ChapterCacheService {
  _SwitchCache(this.originalUrl, this.failCacheRead);

  final String originalUrl;
  final bool failCacheRead;

  @override
  Future<String?> getCachedOnlineChapter(Book book, BookChapter chapter) async {
    if (book.bookUrl == originalUrl) return '原书正文';
    if (failCacheRead) throw StateError('storage unavailable');
    return super.getCachedOnlineChapter(book, chapter);
  }

  @override
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    bool useCache = true,
    String? nextChapterUrl,
    bool propagateAuthException = false,
    bool reportConnectionFailure = false,
    CancelToken? cancelToken,
  }) async {
    if (useCache) {
      final body = await getCachedOnlineChapter(book, chapter);
      if (body != null) return body;
    }
    if (reportConnectionFailure) throw const ReaderConnectionFailure();
    return null;
  }
}

Future<DatabaseService> _setUpIsolatedStorage() async {
  final environment = await TestEnvironment.setup();
  addTearDown(environment.tearDown);
  final database = DatabaseService.instance;
  final db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
  addTearDown(() async {
    database.clearTestDatabase();
    await db.close();
  });
  await database.recreateSchemaForTest(db);
  await database.setTestDatabase(db);
  return database;
}

class _ProgressRepository extends BookRepository {
  _ProgressRepository(this.book)
    : super(databaseService: DatabaseService.instance);

  Book book;
  final writes = <(int, int)>[];

  @override
  Future<Book?> getBookByUrl(String bookUrl) async => book;

  @override
  Future<int> updateBookProgress({
    required String bookUrl,
    required int chapterIndex,
    required int chapterPos,
    String? chapterTitle,
  }) async {
    writes.add((chapterIndex, chapterPos));
    book = book.copyWith(
      durChapterIndex: chapterIndex,
      durChapterPos: chapterPos,
    );
    return 1;
  }
}

class _RetryCache extends ChapterCacheService {
  final retryStarted = Completer<void>();
  final recovery = Completer<void>();
  bool _servingB = false;
  bool _retried = false;

  @override
  Future<String?> getCachedOnlineChapter(
    Book book,
    BookChapter chapter,
  ) async => chapter.index == 0 ? '正文 A' : (_servingB ? '正文 B' : null);

  @override
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    bool useCache = true,
    String? nextChapterUrl,
    bool propagateAuthException = false,
    bool reportConnectionFailure = false,
    CancelToken? cancelToken,
  }) async {
    if (useCache) {
      final body = await getCachedOnlineChapter(book, chapter);
      if (body != null) return body;
    }
    if (!propagateAuthException) return null;
    if (!_retried) {
      _retried = true;
      return null;
    }
    retryStarted.complete();
    await recovery.future;
    _servingB = true;
    return '正文 B';
  }
}

class _InMemoryStats extends ReadingStatsRepository {
  _InMemoryStats() : super(databaseService: DatabaseService.instance);

  @override
  Future<ReadingStats?> getReadingStats(String bookUrl) async => null;

  @override
  Future<void> saveReadingStats(ReadingStats stats) async {}
}

class _FakeBookReadingService extends BookReadingService {
  _FakeBookReadingService({
    required this.onCache,
    this.onLoadChapters,
    this.onRefreshCurrentChapter,
  });

  final Future<bool> Function(int chapterIndex) onCache;
  final _LoadChaptersHandler? onLoadChapters;
  final _RefreshChapterHandler? onRefreshCurrentChapter;
  final List<int> jumpCalls = <int>[];
  Book? book = Book(bookUrl: 'book://first');
  int currentIndex = 0;
  final List<BookChapter> chapterList = <BookChapter>[
    BookChapter(
      bookUrl: 'book://first',
      url: 'book://first/0',
      title: '第一章',
      index: 0,
    ),
  ];

  @override
  Book? get currentBook => book;

  @override
  int get currentChapterIndex => currentIndex;

  @override
  BookChapter? get currentChapter =>
      chapterList.isNotEmpty && currentIndex < chapterList.length
      ? chapterList[currentIndex]
      : null;

  @override
  List<BookChapter> get chapters => chapterList;

  @override
  Future<void> loadChapters({
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    final handler = onLoadChapters;
    if (handler != null) {
      await handler(forceRefresh: forceRefresh, cancelToken: cancelToken);
    }
  }

  @override
  Future<void> jumpToChapter(int chapterIndex) async {
    jumpCalls.add(chapterIndex);
    currentIndex = chapterIndex;
  }

  @override
  Future<String> refreshCurrentChapter({CancelToken? cancelToken}) async {
    final handler = onRefreshCurrentChapter;
    if (handler != null) return handler(cancelToken: cancelToken);
    return '';
  }

  @override
  Future<bool> cacheChapterOnly(int chapterIndex) => onCache(chapterIndex);

  @override
  void closeBook() {
    book = null;
    chapterList.clear();
  }
}

class _FakeBrightnessControlService implements BrightnessControlService {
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
