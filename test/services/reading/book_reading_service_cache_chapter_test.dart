import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/apis/download/cache_book_service.dart'
    show CacheBookService;
import 'package:legado_ios/apis/download/cache_manager.dart' show CacheManager;
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/epub_config.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/cache/preload_manager.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/epub/epub_parser_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart' hide ChapterMatch;
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/replace_service.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test_utils/test_environment.dart';

class _FixedBookSourceRepository extends BookSourceRepository {
  _FixedBookSourceRepository(this.source);

  final BookSource source;

  @override
  Future<BookSource?> getBookSourceByUrl(String sourceUrl) async => source;
}

class _StubBookSourceService extends BookSourceService {
  // ignore: use_super_parameters
  _StubBookSourceService(BookSourceRepository repository, this.fetchChapters)
    : super(repository);

  final Future<List<BookChapter>> Function(CancelToken? cancelToken)
  fetchChapters;

  @override
  Future<List<BookChapter>> getChapterList(
    BookSource source,
    Book book, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) => fetchChapters(cancelToken);
}

class _ChapterContentApi extends BookContentApi {
  _ChapterContentApi(BookSourceRepository repository)
    : super(
        bookSourceRepository: repository,
        bookSourceService: BookSourceService(repository),
      );

  final requestedChapters = <int>[];
  bool disconnected = false;
  Future<void> Function(int, CancelToken?)? beforeReply;
  String response = '新下载的正文';

  @override
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    CancelToken? cancelToken,
  }) async {
    requestedChapters.add(chapter.index);
    await beforeReply?.call(chapter.index, cancelToken);
    if (disconnected) throw TimeoutException('offline');
    return response;
  }
}

class _MeasuredCache extends ChapterCacheService {
  _MeasuredCache(BookContentApi api) : super(bookContentApi: api);
  final checked = <int>[];
  final reads = <int>[];
  int localLookups = 0;

  @override
  Future<String?> getCachedOnlineChapter(Book book, BookChapter chapter) {
    reads.add(chapter.index);
    return super.getCachedOnlineChapter(book, chapter);
  }

  @override
  Future<bool> isCached(String bookUrl, int chapterIndex) {
    localLookups++;
    return super.isCached(bookUrl, chapterIndex);
  }

  @override
  Future<bool> isOnlineChapterCached(Book book, BookChapter chapter) {
    checked.add(chapter.index);
    return super.isOnlineChapterCached(book, chapter);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment environment;
  late DatabaseService databaseService;

  setUp(() async {
    environment = await TestEnvironment.setup();
    databaseService = DatabaseService.instance;
    final database = await databaseService.database;
    await database.delete('book_chapters');
    await database.delete('books');
  });

  tearDown(() async {
    final database = await databaseService.database;
    await database.delete('book_chapters');
    await database.delete('books');
    await environment.tearDown();
  });

  Future<Book> seedOnlineBook({int count = 2}) async {
    final book = Book(
      bookUrl: 'https://source.example/one-read',
      origin: 'https://source.example',
      name: '冷启动缓存',
      totalChapterNum: count,
    );
    final chapters = [
      for (var i = 0; i < count; i++)
        BookChapter(
          bookUrl: book.bookUrl,
          url: '${book.bookUrl}/$i',
          title: '章节 $i',
          index: i,
        ),
    ];
    await BookRepository().insertOrUpdateBook(book);
    await ChapterRepository().insertOrUpdateChapters(chapters);
    return book;
  }

  test(
    'reader honors saved preload settings before visiting Settings',
    () async {
      final book = await seedOnlineBook(count: 5);
      final prefs = await SharedPreferences.getInstance();
      const config = PreloadConfig(
        enabled: false,
        chapterCount: 2,
        maxConcurrentDownloads: 1,
        enableIdlePreload: false,
        pauseOnLowBattery: false,
      );
      await prefs.setString(
        'preload_config',
        PreloadManager.encodeConfigForStorage(config),
      );
      final api = _ChapterContentApi(BookSourceRepository());
      final cache = _MeasuredCache(api);
      final manager = PreloadManager(
        chapterRepository: ChapterRepository(),
        bookSourceRepository: BookSourceRepository(),
        chapterCacheService: cache,
        battery: Battery(),
        connectivity: Connectivity(),
      );
      addTearDown(manager.dispose);
      final reader = BookReadingService(
        chapterCacheService: cache,
        preloadService: manager.preloadService,
      );
      addTearDown(reader.closeBook);
      await reader.openBook(book);
      await reader.finishPreloading();
      expect(api.requestedChapters, [0]);

      expect(await manager.saveConfig(config.copyWith(enabled: true)), isTrue);
      await reader.nextChapter();
      await reader.finishPreloading();
      expect(api.requestedChapters, [0, 1, 2, 3]);
      expect(reader.chapters[3].isCached, isTrue);
      expect(reader.chapters[4].isCached, isFalse);
      await reader.loadOfflineChapter(3);
      await reader.finishPreloading();
      expect(api.requestedChapters, [0, 1, 2, 3]);
    },
  );

  for (final activeChapter in [0, 1]) {
    test(
      'closing a reader cancels pending chapter $activeChapter and ignores its late response',
      () async {
        final book = await seedOnlineBook();
        final started = Completer<CancelToken>();
        final finish = Completer<void>();
        final api = _ChapterContentApi(BookSourceRepository())
          ..beforeReply = (index, token) async {
            if (index != activeChapter) return;
            started.complete(token!);
            await finish.future;
          };
        final cache = _MeasuredCache(api);
        final reader = BookReadingService(chapterCacheService: cache);
        final opening = reader.openBook(book);
        final token = await started.future;
        final chapter = reader.chapters[activeChapter];
        final checked = activeChapter == 0
            ? expectLater(opening, throwsA(isA<DioException>()))
            : opening;
        reader.closeBook();
        await Future<void>.delayed(Duration.zero);
        final cancelledBeforeReply = token.isCancelled;
        finish.complete();
        await checked;
        await reader.finishPreloading();
        expect(cancelledBeforeReply, isTrue);
        expect(await cache.getCachedOnlineChapter(book, chapter), isNull);
        expect(reader.currentChapterContent, isNull);
      },
    );
  }

  test(
    'opening and preloading read each online cache once per cold load',
    () async {
      final analytics = BookSourceAnalytics();
      await analytics.initialize();
      await analytics.clear();
      final book = await seedOnlineBook();
      final api = _ChapterContentApi(BookSourceRepository());
      final cache = _MeasuredCache(api);
      final reader = BookReadingService(chapterCacheService: cache);
      await reader.openBook(book);
      await reader.finishPreloading();
      expect(reader.currentChapterContent, contains(api.response));
      expect(api.requestedChapters, [0, 1]);
      expect(cache.reads, [0, 1]);

      cache.reads.clear();
      api.disconnected = true;
      await reader.nextChapter();
      await reader.finishPreloading();
      expect(reader.currentChapterContent, contains(api.response));
      expect(api.requestedChapters, [0, 1]);
      expect(cache.reads, [1, 0]);
      final report = analytics.generateReport();
      expect(report.cacheHitRate, 0.5);
      expect(report.totalRequests, 0, reason: '缓存查询不计入真实书源请求');
    },
  );

  test(
    'a large local TOC checks sparse cache files without per-chapter lookups',
    () async {
      final file = File('${environment.tempDir.path}/local-long.txt');
      await file.writeAsString(
        [for (var n = 1; n <= 320; n++) '第$n章\n本地正文 $n'].join('\n'),
      );
      final book = Book(
        bookUrl: file.path,
        origin: 'local',
        name: '本地长目录',
        charset: 'utf-8',
        tocRule: r'^第\d+章$',
      );
      await BookRepository().insertOrUpdateBook(book);
      final cache = _MeasuredCache(_ChapterContentApi(BookSourceRepository()));
      final directory = await cache.getCacheDirectory(book.bookUrl);
      await File('${directory.path}/chapter_216.txt').writeAsString('已缓存');
      await File('${directory.path}/chapter_217.txt').create();
      await File('${directory.path}/chapter_218.txt.part').writeAsString('未完成');
      final service = BookReadingService(chapterCacheService: cache);
      await service.openBook(book);
      await service.finishPreloading();
      expect(service.chapters, hasLength(320));
      expect(service.currentChapterContent, contains('本地正文 1'));
      expect(service.chapters[216].isCached, isTrue);
      expect(service.chapters[217].isCached, isFalse);
      expect(service.chapters[218].isCached, isFalse);
      expect(cache.localLookups, 0);
    },
  );

  test('cacheChapterOnly writes local content and owns cached state', () async {
    final bookFile = File('${environment.tempDir.path}/cache_test.txt');
    await bookFile.writeAsString('用于缓存回归测试的本地正文。');
    final book = Book(
      bookUrl: bookFile.path,
      origin: 'local',
      name: '缓存测试',
      author: '测试',
      charset: 'utf-8',
    );
    final service = BookReadingService();

    await service.openBook(book);
    await service.clearBookCache(book.bookUrl);
    await service.loadChapters();
    expect(service.chapters, hasLength(1));
    expect(service.chapters.single.isCached, isFalse);

    final cached = await service.cacheChapterOnly(0);

    expect(cached, isTrue);
    expect(service.chapters.single.isCached, isTrue);
    final cachePath = await ChapterCacheService().getChapterCacheFilePath(
      book.bookUrl,
      0,
    );
    expect(await File(cachePath).readAsString(), contains('本地正文'));
    final otherFile = File('${environment.tempDir.path}/cache_other_test.txt');
    await otherFile.writeAsString('另一册的缓存不可误清。');
    final otherBook = book.copyWith(bookUrl: otherFile.path, name: '另一册');
    final otherService = BookReadingService();
    await otherService.openBook(otherBook);
    await otherService.loadChapters();
    expect(await otherService.cacheChapterOnly(0), isTrue);
    final otherCachePath = await ChapterCacheService().getChapterCacheFilePath(
      otherBook.bookUrl,
      0,
    );
    await service.clearBookCache(book.bookUrl);
    expect(await File(cachePath).exists(), isFalse);
    expect(await File(otherCachePath).exists(), isTrue);
    await otherService.loadChapters();
    expect(otherService.chapters.single.isCached, isTrue);
    // Reload metadata to assert the persistent flag was also reset.
    await service.loadChapters();
    expect(service.chapters.single.isCached, isFalse);
  });

  test('clearBookCache reports disk errors only to strict callers', () async {
    final cache = _UnavailableCacheDirectory();
    expect(await cache.clearAllCache('sample'), 0); // legacy consumer
    final service = BookReadingService(chapterCacheService: cache);
    await expectLater(
      service.clearBookCache('sample'),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('chapters getter does not expose the mutable service list', () async {
    final bookFile = File('${environment.tempDir.path}/immutable_test.txt');
    await bookFile.writeAsString('不可变章节列表测试。');
    final service = BookReadingService();
    final book = Book(
      bookUrl: bookFile.path,
      origin: 'local',
      charset: 'utf-8',
    );

    await service.openBook(book);
    final chapters = service.chapters;

    expect(
      () => chapters[0] = BookChapter(
        bookUrl: book.bookUrl,
        url: 'replacement',
        title: 'replacement',
        index: 0,
      ),
      throwsUnsupportedError,
    );
  });

  test('cache task remains bound to its snapshot after closeBook', () async {
    final bookFile = File('${environment.tempDir.path}/close_test.txt');
    await bookFile.writeAsString('关闭阅读器后仍应由原书籍完成的缓存内容。');
    final book = Book(
      bookUrl: bookFile.path,
      origin: 'local',
      charset: 'utf-8',
    );
    final service = BookReadingService();
    await service.openBook(book);

    final caching = service.cacheChapterOnly(0);
    service.closeBook();

    expect(await caching, isTrue);
    expect(service.currentBook, isNull);
    expect(service.chapters, isEmpty);
    final cachePath = await ChapterCacheService().getChapterCacheFilePath(
      book.bookUrl,
      0,
    );
    expect(await File(cachePath).readAsString(), contains('原书籍'));
  });

  test('empty cached chapter is refetched from the underlying book', () async {
    final bookFile = File('${environment.tempDir.path}/empty_cache_test.txt');
    await bookFile.writeAsString('用于建立章节列表的正文。');
    final book = Book(
      bookUrl: bookFile.path,
      origin: 'local',
      name: '空正文回归测试',
      author: '测试',
      charset: 'utf-8',
    );
    final service = BookReadingService();

    await service.openBook(book);
    final chapter = service.chapters.single;
    final cachePath = await ChapterCacheService().getChapterCacheFilePath(
      book.bookUrl,
      chapter.index,
    );
    await File(cachePath).writeAsString('');
    expect(
      await ChapterCacheService().isCached(book.bookUrl, chapter.index),
      isFalse,
    );

    final content = await service.loadChapter(chapter.index);

    expect(content, contains('用于建立章节列表的正文'));
    expect(service.currentChapterContent, contains('用于建立章节列表的正文'));
  });

  test(
    'missing body preserves the saved offset until content returns',
    () async {
      final bookFile = File(
        '${environment.tempDir.path}/empty_content_test.txt',
      );
      await bookFile.writeAsString('');
      final book = Book(
        bookUrl: bookFile.path,
        origin: 'local',
        name: '空正文兜底测试',
        author: '测试',
        charset: 'utf-8',
        durChapterPos: 37,
      );
      final repository = BookRepository(databaseService: databaseService);
      await repository.insertOrUpdateBook(book);
      final service = BookReadingService();

      await expectLater(
        service.openBook(book),
        throwsA(isA<ChapterBodyUnavailable>()),
      );

      expect(service.chapters, hasLength(1));
      expect(service.currentChapterContent, isNull);

      await service.saveProgress(chapterIndex: 0, chapterPos: 0);
      await service.saveProgress(
        chapterIndex: 0,
        chapterPos: 0,
        isLifecycleSave: true,
      );
      expect(service.currentBook!.durChapterPos, 37);
      expect((await repository.getBookByUrl(book.bookUrl))!.durChapterPos, 37);

      final cachePath = await ChapterCacheService().getChapterCacheFilePath(
        book.bookUrl,
        0,
      );
      await File(cachePath).writeAsString('正文已恢复，可以正常更新阅读位置。');
      await service.refreshCurrentChapter();
      expect(service.currentChapterContent, contains('正文已恢复'));
      await service.saveProgress(chapterIndex: 0, chapterPos: 4);
      expect((await repository.getBookByUrl(book.bookUrl))!.durChapterPos, 4);
    },
  );

  test('TXT title-only chapter is not cached or saved as progress', () async {
    final file = File('${environment.tempDir.path}/title_only.txt');
    await file.writeAsString('第1章\n第2章\n章节内容为空\n');
    final book = Book(
      bookUrl: file.path,
      origin: 'local',
      name: 'TXT title-only chapter',
      author: '测试',
      charset: 'utf-8',
      tocRule: r'^第\d+章$',
      durChapterPos: 37,
    );
    final repository = BookRepository(databaseService: databaseService);
    await repository.insertOrUpdateBook(book);
    final service = BookReadingService();

    await service.openBook(book);

    expect(service.chapters.map((chapter) => chapter.title), ['第1章', '第2章']);
    expect(service.chapters.first.isVolume, isTrue);
    expect(service.currentChapterContent?.trim(), '第1章');
    expect(
      await TxtParser().getChapterContent(
        file,
        service.chapters.first,
        charset: book.charset,
      ),
      '章节内容为空',
    );
    expect(await service.cacheChapterOnly(0), isFalse);
    expect(await ChapterCacheService().isCached(book.bookUrl, 0), isFalse);
    await service.saveProgress(chapterIndex: 0, chapterPos: 0);
    expect(service.currentBook!.durChapterPos, 37);
    expect((await repository.getBookByUrl(book.bookUrl))!.durChapterPos, 37);

    // The legacy fallback wording can also be genuine book content.
    expect(
      (await service.loadChapter(1, cancelToken: CancelToken())).trim(),
      '章节内容为空',
    );
    await service.saveProgress(chapterIndex: 1, chapterPos: 2);
    final saved = (await repository.getBookByUrl(book.bookUrl))!;
    expect(saved.durChapterIndex, 1);
    expect(saved.durChapterPos, 2);
  });

  test(
    'EPUB without a chapter body is not cached or saved as progress',
    () async {
      final file = File('${environment.tempDir.path}/empty_body.epub');
      await file.writeAsBytes(_emptyBodyEpub());
      final book = Book(
        bookUrl: file.path,
        origin: 'local',
        name: 'EPUB empty body',
        author: '测试',
        durChapterPos: 53,
      );
      final repository = BookRepository(databaseService: databaseService);
      await repository.insertOrUpdateBook(book);
      final service = BookReadingService();

      await expectLater(
        service.openBook(book),
        throwsA(isA<ChapterBodyUnavailable>()),
      );

      // The spine fallback names this resource by its file name.
      expect(service.chapters.single.title, 'chapter.xhtml');
      expect(service.currentChapterContent, isNull);
      expect(
        await EpubParserService().getChapterContent(
          file,
          service.chapters.single,
          EpubConfig(),
        ),
        contains('<body>'),
      );
      expect(await service.cacheChapterOnly(0), isFalse);
      expect(await ChapterCacheService().isCached(book.bookUrl, 0), isFalse);
      await service.saveProgress(chapterIndex: 0, chapterPos: 0);
      await service.saveProgress(
        chapterIndex: 0,
        chapterPos: 0,
        isLifecycleSave: true,
      );
      expect(service.currentBook!.durChapterPos, 53);
      expect((await repository.getBookByUrl(book.bookUrl))!.durChapterPos, 53);
    },
  );

  test(
    'missing local book can be opened again after file restoration',
    () async {
      final file = File('${environment.tempDir.path}/restore.txt');
      final book = Book(
        bookUrl: file.path,
        origin: 'local',
        name: '恢复',
        author: '',
        charset: 'utf-8',
      );
      final service = BookReadingService();
      await expectLater(
        service.openBook(book),
        throwsA(isA<LocalBookUnavailable>()),
      );
      expect(service.currentChapterContent, isNull);
      await file.writeAsString('可重新阅读的正文');
      await service.openBook(book);
      expect(service.currentChapterContent, contains('可重新阅读的正文'));
    },
  );

  test(
    'cache-first retry and online refetch recover only the current chapter',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/recover-book',
        origin: 'https://source.example',
        name: '远程章节恢复',
      );
      final chapters = [
        for (var index = 0; index < 2; index++)
          BookChapter(
            bookUrl: book.bookUrl,
            url: '${book.bookUrl}/$index',
            title: '章节 $index',
            index: index,
          ),
      ];
      final chapterRepository = ChapterRepository(
        databaseService: databaseService,
      );
      await chapterRepository.insertOrUpdateChapters(chapters);
      final api = _ChapterContentApi(
        BookSourceRepository(databaseService: databaseService),
      );
      final cache = ChapterCacheService(bookContentApi: api);
      final current = File(
        await cache.getChapterCacheFilePath(book.bookUrl, 0),
      );
      final adjacent = File(
        await cache.getChapterCacheFilePath(book.bookUrl, 1),
      );
      await current.writeAsString('无用的旧正文');
      await adjacent.writeAsString('保留相邻章的离线下载');

      final replacement = ReplaceService();
      if (replacement.getAllRules().isEmpty) {
        await replacement.rulesStream.first;
      }
      const ruleId = 81016;
      expect(
        await replacement.addRule(
          ReplaceRule(
            id: ruleId,
            name: '过滤旧正文',
            pattern: '无用的旧正文',
            isRegex: false,
          ),
        ),
        isTrue,
      );
      addTearDown(() => replacement.deleteRule(ruleId));
      final service = BookReadingService(chapterCacheService: cache);
      await expectLater(
        service.openBook(
          book,
          config: ReadConfig.defaultConfig.copyWith(useReplaceRule: true),
        ),
        throwsA(isA<ChapterBodyUnavailable>()),
      );
      await expectLater(
        service.refreshCurrentChapter(),
        throwsA(isA<ChapterBodyUnavailable>()),
      );
      expect(api.requestedChapters, isEmpty);
      expect(await current.readAsString(), '无用的旧正文');

      expect(await service.refetchCurrentChapterOnline(), contains('新下载的正文'));
      expect(api.requestedChapters, [0]);
      expect(await cache.getCachedOnlineChapter(book, chapters[0]), '新下载的正文');
      expect(
        await cache.getCachedOnlineChapter(book, chapters[1]),
        '保留相邻章的离线下载',
      );
    },
  );

  test(
    'latest open failure leaves progress; offline recovery reads one cache without requests',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/latest',
        origin: 'https://source.example',
        name: '续读',
        durChapterIndex: 0,
        durChapterTitle: '第一章',
        durChapterPos: 9,
        totalChapterNum: 2,
      );
      final chapters = [
        for (var i = 0; i < 2; i++)
          BookChapter(
            bookUrl: book.bookUrl,
            url: '${book.bookUrl}/$i',
            title: i == 0 ? '第一章' : '第二章',
            index: i,
          ),
      ];
      final books = BookRepository(databaseService: databaseService);
      await books.insertOrUpdateBook(book);
      await ChapterRepository().insertOrUpdateChapters(chapters);
      final cache = ChapterCacheRepository();
      await cache.writeOnlineChapter(book, chapters.first, '这是第一章，断网后还能继续阅读。');
      final api = _ChapterContentApi(BookSourceRepository())
        ..disconnected = true;
      final service = BookReadingService(
        openLatest: true,
        chapterCacheService: ChapterCacheService(bookContentApi: api),
      );
      await expectLater(
        service.openBook(book),
        throwsA(isA<TimeoutException>()),
      );
      expect(service.availabilityFailure, isA<ReaderConnectionFailure>());
      await service.saveProgress(chapterIndex: 1, chapterPos: 0);
      expect((await books.getBookByUrl(book.bookUrl))?.durChapterPos, 9);
      expect(await service.loadOfflineChapter(0), contains('断网后'));
      await service.finishPreloading();
      await expectLater(
        service.loadOfflineChapter(1),
        throwsA(isA<ReaderConnectionFailure>()),
      );
      expect(api.requestedChapters, [1]);
      await cache.writeOnlineChapter(book, chapters.last, '第二章已缓存');
      final reversed = BookReadingService(openLatest: true);
      await reversed.openBook(
        book,
        config: ReadConfig.defaultConfig.copyWith(reverseToc: true),
      );
      expect(reversed.currentChapterContent, contains('第二章已缓存'));
      expect(reversed.currentBook?.durChapterPos, 0);
      expect((await books.getBookByUrl(book.bookUrl))?.durChapterPos, 9);
    },
  );

  test(
    'poisoned cache is a miss; failed refetch keeps progress and the good offline copy',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/harbour',
        origin: 'https://source.example',
        name: '海港04',
        durChapterTitle: '小船',
        durChapterPos: 557,
        totalChapterNum: 1,
      );
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        title: '小船',
        index: 0,
        url: '${book.bookUrl}/1',
      );
      final books = BookRepository(databaseService: databaseService);
      await books.insertOrUpdateBook(book);
      await ChapterRepository().insertOrUpdateChapter(chapter);
      final repository = ChapterCacheRepository(
        databaseService: databaseService,
      );
      final api = _ChapterContentApi(BookSourceRepository())
        ..disconnected = true;
      final cache = ChapterCacheService(
        bookContentApi: api,
        chapterCacheRepository: repository,
      );
      final reader = BookReadingService(chapterCacheService: cache);
      final downloadKey = 'chapter_${book.bookUrl}_0';
      addTearDown(() => CacheManager.deleteMemory(downloadKey));
      CacheManager.putMemory(downloadKey, '　　502 Bad Gateway');
      expect(
        await CacheBookService.instance.isChapterCached(book.bookUrl, 0),
        isFalse,
      );
      CacheManager.putMemory(downloadKey, '海港的夜色');
      expect(
        await CacheBookService.instance.getCachedChapter(book.bookUrl, 0),
        '海港的夜色',
      );
      final file = File(await cache.getChapterCacheFilePath(book.bookUrl, 0));
      await file.writeAsString('　　502 Bad Gateway');
      await expectLater(
        reader.openBook(book),
        throwsA(isA<TimeoutException>()),
      );
      expect(reader.currentChapterHasBody, isFalse);
      expect(reader.currentChapter?.isCached, isFalse);
      expect(
        await repository.getOfflineReadingRange(book, reversed: false),
        isNull,
      );
      await expectLater(
        reader.loadOfflineChapter(0),
        throwsA(isA<ReaderConnectionFailure>()),
      );
      expect(api.requestedChapters, [0]);
      api.disconnected = false;
      final good = '小船靠岸，港口的钟敲了三下。' * 60;
      api.response = good;
      expect(await reader.refreshCurrentChapter(), contains('小船靠岸'));
      await reader.finishPreloading();
      expect(await file.readAsString(), good);
      for (final (message, error) in [
        ('502 Bad Gateway', isA<BookSourceNetworkException>()),
        ('<form><input type="password"></form>', isA<NeedsLoginException>()),
        ('本章暂无内容', isA<ChapterBodyUnavailable>()),
      ]) {
        api.response = message;
        await expectLater(reader.refetchCurrentChapterOnline(), throwsA(error));
        expect(reader.currentChapterHasBody, isFalse);
        expect(reader.currentChapter?.isCached, isTrue);
        await reader.saveProgress(chapterIndex: 0, chapterPos: 0);
        expect((await books.getBookByUrl(book.bookUrl))?.durChapterPos, 557);
        expect(await file.readAsString(), good);
        expect(await repository.getOfflineReadingRange(book, reversed: false), (
          current: 1,
          end: 1,
        ));
        final count = api.requestedChapters.length;
        api.disconnected = true;
        expect(await reader.refreshCurrentChapter(), contains('小船靠岸'));
        await reader.finishPreloading();
        expect(api.requestedChapters.length, count);
        expect(reader.availabilityFailure, isNull);
        api.disconnected = false;
      }
      expect(
        await cache.getChapterContent(book, chapter, useCache: false),
        isNull,
      );
      expect(await file.readAsString(), good);
    },
  );

  test(
    'online media, quoted prompts, volume headings and local prose remain readable',
    () async {
      final api = _ChapterContentApi(BookSourceRepository());
      final cache = ChapterCacheService(bookContentApi: api);
      final online = Book(
        bookUrl: 'https://source.example/media',
        origin: 'https://source.example',
      );
      final chapter = BookChapter(
        bookUrl: online.bookUrl,
        url: 'chapter-link',
        index: 0,
        title: '第一卷',
      );
      for (final (type, body) in [
        (BookType.text, '“请登录后阅读。”她念出了提示。'),
        (BookType.image, '<img src="https://cdn.example/1.jpg">'),
        (BookType.audio, 'https://cdn.example/audio.mp3'),
      ]) {
        final book = online.copyWith(type: type);
        api.response = body;
        expect(
          await cache.cacheChapter(book, chapter, forceRefresh: true),
          isTrue,
        );
        expect(await cache.getCachedOnlineChapter(book, chapter), body);
        expect(await cache.isOnlineChapterCached(book, chapter), isTrue);
      }
      final volume = chapter.copyWith(isVolume: true);
      final comic = online.copyWith(type: BookType.image);
      api.response = '　　第一卷';
      expect(await cache.cacheChapter(comic, volume), isTrue);
      expect(await cache.getCachedOnlineChapter(comic, volume), api.response);
      const localUrl = 'books/local.txt';
      final path = await cache.getChapterCacheFilePath(localUrl, 0);
      await File(path).writeAsString('502 Bad Gateway');
      expect(
        await cache.getCachedChapterContent(localUrl, 0),
        '502 Bad Gateway',
      );
    },
  );

  test(
    'audio without a content rule caches its chapter URL; text rejects the same echo',
    () async {
      const media = 'https://cdn.example/direct.mp3';
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '直链',
        bookSourceType: BookType.audio,
      );
      final cache = ChapterCacheService(
        bookSourceRepository: _FixedBookSourceRepository(source),
      );
      final audio = Book(
        bookUrl: '${source.bookSourceUrl}/audio',
        origin: source.bookSourceUrl,
        type: BookType.audio,
      );
      final chapter = BookChapter(
        bookUrl: audio.bookUrl,
        url: media,
        title: '第一集',
        index: 0,
      );
      expect(await cache.cacheChapter(audio, chapter), isTrue);
      expect(await cache.getCachedOnlineChapter(audio, chapter), media);
      expect(await cache.isOnlineChapterCached(audio, chapter), isTrue);

      final text = audio.copyWith(type: BookType.text);
      expect(await cache.getCachedOnlineChapter(text, chapter), isNull);
      expect(await cache.isOnlineChapterCached(text, chapter), isFalse);
      expect(
        await cache.cacheChapter(text, chapter, forceRefresh: true),
        isFalse,
      );
      expect(await cache.getCachedOnlineChapter(audio, chapter), media);
    },
  );

  test(
    'audio URLs survive option syntax and failed auth or gateway refresh',
    () async {
      final api = _ChapterContentApi(BookSourceRepository());
      final cache = ChapterCacheService(bookContentApi: api);
      final book = Book(
        bookUrl: 'https://source.example/series',
        origin: 'https://source.example',
        type: BookType.legacyAudio,
      );
      for (final (chapterUrl, media) in [
        ('https://source.example/page/1', 'https://cdn.example/episode.mp3'),
        ('//cdn.example/2.m4a', '//cdn.example/2.m4a'),
        (
          'https://cdn.example/3.mp3,{"headers":{"Referer":"https://source.example/"}}',
          'https://cdn.example/3.mp3,{"headers":{"Referer":"https://source.example/"}}',
        ),
      ]) {
        final chapter = BookChapter(
          bookUrl: book.bookUrl,
          url: chapterUrl,
          title: '声音',
          index: 0,
        );
        api.response = media;
        expect(await cache.cacheChapter(book, chapter), isTrue);
        expect(await cache.getCachedOnlineChapter(book, chapter), media);
        api.response = '请登录后阅读';
        await expectLater(
          cache.cacheChapter(
            book,
            chapter,
            forceRefresh: true,
            propagateAuthException: true,
          ),
          throwsA(isA<NeedsLoginException>()),
        );
        api.response = '502 Bad Gateway';
        await expectLater(
          cache.cacheChapter(
            book,
            chapter,
            forceRefresh: true,
            reportConnectionFailure: true,
          ),
          throwsA(isA<BookSourceNetworkException>()),
        );
        expect(await cache.getCachedOnlineChapter(book, chapter), media);
      }
    },
  );

  for (final reverse in [false, true]) {
    test(
      'large online TOC defers verification to visible pages and offline recovery ($reverse)',
      () async {
        const count = 320;
        const current = 111;
        final book = Book(
          bookUrl: 'https://source.example/long',
          origin: 'https://source.example',
          durChapterIndex: current,
          totalChapterNum: count,
        );
        final toc = List.generate(
          count,
          (i) => BookChapter(
            bookUrl: book.bookUrl,
            title: 'Chapter $i',
            index: i,
            url: '${book.bookUrl}/$i',
            isCached: true,
          ),
        );
        BookChapter at(int i) => toc[reverse ? count - 1 - i : i];
        await ChapterRepository().insertOrUpdateChapters(toc);
        final files = ChapterCacheRepository();
        for (final i in [current - 1, current, current + 1, 200, 202]) {
          await files.writeOnlineChapter(book, at(i), '有效正文 $i');
        }
        final badFile = (await files.findOnlineChapter(book, at(200)))!;
        await badFile.writeAsString('502 Bad Gateway');
        final api = _ChapterContentApi(BookSourceRepository())
          ..disconnected = true;
        final cache = _MeasuredCache(api);
        final reader = BookReadingService(chapterCacheService: cache);
        await reader.openBook(
          book,
          config: ReadConfig.defaultConfig.copyWith(reverseToc: reverse),
        );
        await reader.finishPreloading();
        expect(reader.currentChapterContent, contains('有效正文 $current'));
        expect(cache.checked, isEmpty, reason: '首章不可遍历整本缓存');
        expect(reader.chapters[current - 1].isCached, isTrue);
        expect(reader.chapters[current + 1].isCached, isTrue);
        expect(reader.chapters[200].isCached, isFalse);
        expect(
          await reader.refreshCacheRange(200, 203, isCurrent: () => true),
          isTrue,
        );
        expect(cache.checked, [200, 201, 202]);
        expect(reader.chapters[200].isCached, isFalse);
        expect(reader.chapters[201].isCached, isFalse);
        expect(reader.chapters[202].isCached, isTrue);
        expect(api.requestedChapters, isEmpty);
        await expectLater(
          reader.loadOfflineChapter(199),
          throwsA(isA<ReaderConnectionFailure>()),
        );
        final recovery = reader.offlineRecovery;
        expect(await recovery, 202);
        expect(reader.offlineRecovery, same(recovery));
        expect(reader.currentChapterIndex, 199);
        expect(await reader.loadOfflineChapter(202), contains('有效正文 202'));
        expect(api.requestedChapters, isEmpty);
        final goodFile = (await files.findOnlineChapter(book, at(202)))!;
        await goodFile.delete();
        final checksBeforeClosing = cache.checked.length;
        expect(
          await reader.refreshCacheRange(200, 203, isCurrent: () => false),
          isFalse,
        );
        expect(cache.checked.length, checksBeforeClosing);
        expect(
          await reader.refreshCacheRange(200, 203, isCurrent: () => true),
          isTrue,
        );
        expect(reader.chapters[202].isCached, isFalse);
      },
    );
  }

  test('reversed TOC opens the original indexed cache offline', () async {
    final book = Book(
      bookUrl: 'https://source.example/reversed-legacy',
      origin: 'https://source.example',
      name: '倒序缓存',
    );
    final chapters = [
      for (var i = 0; i < 2; i++)
        BookChapter(
          bookUrl: book.bookUrl,
          url: '${book.bookUrl}/$i',
          title: '章节 $i',
          index: i,
        ),
    ];
    await ChapterRepository().insertOrUpdateChapters(chapters);
    final repository = ChapterCacheRepository();
    final directory = await repository.getBookCacheDirectory(book.bookUrl);
    await File('${directory.path}/chapter_0.txt').writeAsString('前一章正文');
    await File('${directory.path}/chapter_1.txt').writeAsString('后一章正文');

    final service = BookReadingService();
    await service.openBook(
      book,
      config: ReadConfig.defaultConfig.copyWith(reverseToc: true),
    );
    expect(service.currentChapterContent, contains('后一章正文'));
    expect(await service.loadChapter(1), contains('前一章正文'));
  });

  test(
    'TOC insertion keeps old files bound to the original chapters',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/inserted-legacy',
        origin: 'https://source.example',
        name: '插章缓存',
      );
      await BookRepository().insertOrUpdateBook(book);
      final chapters = ChapterRepository();
      final cache = ChapterCacheRepository();
      final oldChapter = BookChapter(
        bookUrl: book.bookUrl,
        url: '${book.bookUrl}/old',
        title: '原章节',
        index: 0,
      );
      final inserted = oldChapter.copyWith(
        url: '${book.bookUrl}/inserted',
        title: '新插章',
      );
      await chapters.insertOrUpdateChapter(oldChapter);
      final directory = await cache.getBookCacheDirectory(book.bookUrl);
      await File('${directory.path}/chapter_0.txt').writeAsString('原章节正文');

      await chapters.deleteChaptersByBookUrl(book.bookUrl);
      final moved = oldChapter.copyWith(index: 1);
      await chapters.insertOrUpdateChapters([inserted, moved]);
      expect(await cache.readOnlineChapter(book, inserted), isNull);
      expect(await cache.readOnlineChapter(book, moved), '原章节正文');
    },
  );

  test('automatic expiration removes old source-keyed chapter files', () async {
    final book = Book(
      bookUrl: 'https://source.example/expiration',
      origin: 'https://source.example',
      name: '过期缓存',
    );
    final chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: '${book.bookUrl}/chapter',
      title: '缓存章',
      index: 0,
    );
    final cache = ChapterCacheRepository();
    final fresh = chapter.copyWith(url: '${book.bookUrl}/fresh');
    await cache.writeOnlineChapter(book, chapter, '旧正文');
    await cache.writeOnlineChapter(book, fresh, '新正文');
    final old = (await cache.findOnlineChapter(book, chapter))!;
    await old.setLastAccessed(DateTime.now().subtract(const Duration(days: 2)));

    expect(await cache.autoCleanOldCache(const Duration(days: 1)), 1);
    expect(await cache.readOnlineChapter(book, chapter), isNull);
    expect(await cache.readOnlineChapter(book, fresh), '新正文');
  });

  test(
    'section headings keep their TOC positions without breaking continuous reading',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/sections',
        origin: 'https://source.example',
        name: '分卷阅读',
        totalChapterNum: 4,
      );
      await BookRepository().insertOrUpdateBook(book);
      final chapters = [
        for (var i = 0; i < 4; i++)
          BookChapter(
            bookUrl: book.bookUrl,
            title: i.isEven ? '分卷' : '第${(i + 1) ~/ 2}章',
            index: i,
            url: i.isEven ? '分卷$i' : '${book.bookUrl}/$i',
            isVolume: i.isEven,
          ),
      ];
      await ChapterRepository().insertOrUpdateChapters(chapters);
      final api = _ChapterContentApi(BookSourceRepository());
      final reader = BookReadingService(
        chapterCacheService: _MeasuredCache(api),
      );
      await reader.openBook(book);
      await reader.finishPreloading();
      expect(reader.chapters, hasLength(4));
      expect(reader.currentChapterIndex, 1);
      expect(reader.getChapterProgress(), 0.5);
      expect(api.requestedChapters, [1, 3]);
      expect(await reader.previousChapter(), isFalse);
      expect(await reader.nextChapter(), isTrue);
      expect(reader.currentChapterIndex, 3);
      expect(reader.getChapterProgress(), 1);
      await reader.finishPreloading();
      expect(await reader.previousChapter(), isTrue);
      expect(reader.currentChapterIndex, 1);
      await reader.finishPreloading();
      expect(api.requestedChapters, [1, 3]);
    },
  );

  test('offline volume title is not treated as a missing chapter', () async {
    final book = Book(
      bookUrl: 'https://source.example/volume-book',
      origin: 'https://source.example',
      name: '卷标题',
      author: '作者',
      tocUrl: 'https://source.example/volume-toc',
    );
    await ChapterRepository(
      databaseService: databaseService,
    ).insertOrUpdateChapter(
      BookChapter(
        bookUrl: book.bookUrl,
        url: 'https://source.example/volume',
        title: '第一卷',
        index: 0,
        isVolume: true,
      ),
    );
    // Body lookup must use the cache, with no configured source to fetch from.
    final path = await ChapterCacheService().getChapterCacheFilePath(
      book.bookUrl,
      0,
    );
    await File(path).writeAsString('　　第一卷');
    final service = BookReadingService();
    await service.openBook(book);
    expect(service.currentChapterContent?.trim(), '第一卷');
    expect(service.currentChapterHasBody, isFalse);
  });

  test(
    'failed chapter switch preserves progress and permits offline recovery',
    () async {
      final file = File('${environment.tempDir.path}/recover_previous.txt');
      await file.writeAsString('第1章\n保存过的正文内容。\n第2章\n暂时未缓存的正文内容。\n');
      final book = Book(
        bookUrl: file.path,
        origin: 'local',
        name: '上一可读章',
        author: '',
        charset: 'utf-8',
        tocRule: r'^第\d+章$',
        durChapterPos: 4,
      );
      final repository = BookRepository(databaseService: databaseService);
      await repository.insertOrUpdateBook(book);
      final service = BookReadingService();
      await service.openBook(book);
      await file.delete();
      await expectLater(
        service.loadChapter(1, forceRefresh: true, cancelToken: CancelToken()),
        throwsA(isA<LocalBookUnavailable>()),
      );
      expect(service.currentChapterContent, isNull);
      await service.saveProgress(chapterIndex: 1, chapterPos: 0);
      expect((await repository.getBookByUrl(book.bookUrl))!.durChapterPos, 4);
      await service.loadChapter(0, cancelToken: CancelToken());
      expect(service.currentChapterContent, contains('保存过的正文内容'));
      expect(service.availabilityFailure, isNull);
    },
  );

  test('failed forced TOC refresh restores the previous chapters', () async {
    final repository = ChapterRepository(databaseService: databaseService);
    final book = Book(
      bookUrl: 'https://source.example/book/1',
      origin: 'https://source.example',
      name: '旧目录书',
      author: '作者',
      tocUrl: 'https://source.example/toc',
    );
    final oldChapter = BookChapter(
      bookUrl: book.bookUrl,
      url: 'https://source.example/chapter/old',
      title: '旧章节',
      index: 0,
    );
    await repository.insertOrUpdateChapter(oldChapter);
    final cachePath = await ChapterCacheService().getChapterCacheFilePath(
      book.bookUrl,
      0,
    );
    await File(cachePath).writeAsString('旧目录可离线阅读。');

    final source = BookSource(
      bookSourceUrl: book.origin,
      bookSourceName: '测试源',
    );
    final sourceRepository = _FixedBookSourceRepository(source);
    final sourceService = _StubBookSourceService(
      sourceRepository,
      (_) async => throw StateError('remote TOC failed'),
    );
    final readingService = BookReadingService(
      bookSourceRepository: sourceRepository,
      bookSourceService: sourceService,
    );
    await readingService.openBook(book);

    await expectLater(
      readingService.loadChapters(forceRefresh: true),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'remote TOC failed',
        ),
      ),
    );

    expect(readingService.chapters.map((chapter) => chapter.url), [
      oldChapter.url,
    ]);
    final persisted = await repository.getChaptersByBookUrl(book.bookUrl);
    expect(persisted.map((chapter) => chapter.url), [oldChapter.url]);
    expect(readingService.currentChapterContent, '旧目录可离线阅读。');
    expect(await File(cachePath).readAsString(), '旧目录可离线阅读。');
  });

  test('cancelled forced TOC refresh keeps the previous chapters', () async {
    final repository = ChapterRepository(databaseService: databaseService);
    final book = Book(
      bookUrl: 'https://source.example/book/1',
      origin: 'https://source.example',
      name: '可取消目录书',
      author: '作者',
      tocUrl: 'https://source.example/toc',
    );
    final oldChapter = BookChapter(
      bookUrl: book.bookUrl,
      url: 'https://source.example/chapter/old',
      title: '旧章节',
      index: 0,
    );
    await repository.insertOrUpdateChapter(oldChapter);
    final cachePath = await ChapterCacheService().getChapterCacheFilePath(
      book.bookUrl,
      0,
    );
    await File(cachePath).writeAsString('刷新取消前可离线阅读。');

    final source = BookSource(
      bookSourceUrl: book.origin,
      bookSourceName: '测试源',
    );
    final sourceRepository = _FixedBookSourceRepository(source);
    final requestStarted = Completer<void>();
    final sourceService = _StubBookSourceService(sourceRepository, (
      cancelToken,
    ) async {
      requestStarted.complete();
      await cancelToken!.whenCancel;
      return <BookChapter>[];
    });
    final readingService = BookReadingService(
      bookSourceRepository: sourceRepository,
      bookSourceService: sourceService,
    );
    await readingService.openBook(book);

    final cancelToken = CancelToken();
    final refresh = readingService.loadChapters(
      forceRefresh: true,
      cancelToken: cancelToken,
    );
    await requestStarted.future;
    expect(
      (await repository.getChaptersByBookUrl(book.bookUrl)).single.url,
      oldChapter.url,
    );
    cancelToken.cancel('Reader page left');
    await expectLater(refresh, throwsA(isA<DioException>()));

    expect(readingService.chapters.map((chapter) => chapter.url), [
      oldChapter.url,
    ]);
    final persisted = await repository.getChaptersByBookUrl(book.bookUrl);
    expect(persisted.map((chapter) => chapter.url), [oldChapter.url]);
  });

  test('刷新遇到跨卷歧义保留原目录与进度，稳定链接可重新定位', () async {
    final book = Book(
      bookUrl: 'https://source.example/ambiguous',
      origin: 'https://source.example',
      name: '重名章节',
      durChapterTitle: '第1章',
      durChapterIndex: 1,
      durChapterPos: 73,
    );
    final books = BookRepository(databaseService: databaseService);
    final repository = ChapterRepository(databaseService: databaseService);
    await books.insertOrUpdateBook(book);
    BookChapter row(int i, String title, {bool volume = false}) => BookChapter(
      bookUrl: book.bookUrl,
      url: '${book.bookUrl}/$i',
      title: title,
      index: i,
      isVolume: volume,
    );
    final old = row(1, '第1章').copyWith(url: 'old/1');
    await repository.insertOrUpdateChapters([row(0, '序章'), old]);
    final incoming = [
      row(0, '第二卷', volume: true),
      row(1, '第2章'),
      row(2, '第1章'),
      row(3, '第一卷', volume: true),
      row(4, '第1章'),
    ];
    await expectLater(
      repository.replaceToc(book, incoming, reversed: false),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'reason',
          contains('章节位置不明确'),
        ),
      ),
    );
    expect(
      (await repository.getChaptersByBookUrl(book.bookUrl)).last.url,
      old.url,
    );
    final saved = await books.getBookByUrl(book.bookUrl);
    expect(saved?.durChapterTitle, old.title);
    expect(saved?.durChapterIndex, 1);
    expect(saved?.durChapterPos, 73);
    incoming[4] = incoming[4].copyWith(url: old.url);
    final updated = await repository.replaceToc(
      book,
      incoming,
      reversed: false,
    );
    expect(updated.durChapterIndex, 4);
    expect(updated.durChapterPos, 73);
    expect(matchChapter('第一章', incoming, reversed: false).ambiguous, isTrue);
    final reordered = [
      incoming[3],
      incoming[4].copyWith(url: 'new/1'),
      incoming[0],
      incoming[2],
      incoming[1],
    ];
    final moved = await repository.replaceToc(
      updated,
      reordered,
      reversed: false,
    );
    expect(moved.durChapterIndex, 1);
    expect(moved.durChapterTitle, '第1章');
    expect(moved.durChapterPos, 0);
  });

  test('已知旧卷号时，置顶同名章不能代替缺失的原卷', () async {
    final book = Book(
      bookUrl: 'https://source.example/pinned-volume',
      name: '置顶章节',
      durChapterIndex: 1,
      durChapterTitle: '第1章',
      durChapterPos: 25,
    );
    final repository = ChapterRepository(databaseService: databaseService);
    await BookRepository(
      databaseService: databaseService,
    ).insertOrUpdateBook(book);
    BookChapter row(int index, String title, String url) => BookChapter(
      bookUrl: book.bookUrl,
      index: index,
      title: title,
      url: url,
      isVolume: title.endsWith('卷'),
    );
    final old = [row(0, '第一卷', 'old/volume'), row(1, '第1章', 'old/1')];
    await repository.insertOrUpdateChapters(old);
    final incoming = [
      row(0, '第1章', 'pinned/1'),
      row(1, '第二卷', 'new/volume2'),
      row(2, '第1章', 'new/2'),
    ];
    await expectLater(
      repository.replaceToc(book, incoming, reversed: false),
      throwsA(isA<StateError>()),
    );
    expect(
      (await repository.getChaptersByBookUrl(book.bookUrl)).last.url,
      'old/1',
    );
    final updated = await repository.replaceToc(book, [
      ...incoming,
      row(3, '第一卷', 'new/volume1'),
      row(4, '第一章', 'new/1'),
    ], reversed: false);
    expect(updated.durChapterIndex, 4);
  });

  test('最新章节分组不覆盖完整卷序，非数字分组仍保留原顺序和指定标题', () {
    List<BookChapter> rows(List<String> titles) => [
      for (final (index, title) in titles.indexed)
        BookChapter(
          bookUrl: 'book',
          url: 'toc/$index',
          index: index,
          title: title,
          isVolume: index.isEven,
        ),
    ];
    final volumes = rows(['最新章节', '第1章', '第二卷', '第1章', '第一卷', '第1章']);
    for (final reversed in [false, true]) {
      final order = reversed ? volumes.reversed.toList() : volumes;
      expect(order[latestChapterIndex(order, reversed: reversed)].url, 'toc/3');
    }
    final named = rows(['最新章节', '第9章', '正文', '第1章']);
    expect(resolveLatestChapterTitle(named), '第1章');
    expect(resolveLatestChapterTitle(named, preferredTitle: '第9章'), '第9章');
  });

  for (final reverse in [false, true]) {
    test('每卷只有一章时，倒排目录与打开最新一致（反转 $reverse）', () async {
      final book = Book(
        bookUrl: 'https://source.example/volume-latest',
        origin: 'https://source.example',
        name: '分卷小说',
        totalChapterNum: 4,
      );
      final rows = [
        for (final (index, title) in ['第二卷', '第1章 新', '第一卷', '第1章 旧'].indexed)
          BookChapter(
            bookUrl: book.bookUrl,
            url: '${book.bookUrl}/$index',
            title: title,
            index: index,
            isVolume: index.isEven,
          ),
      ];
      expect(resolveLatestChapterTitle(rows), '第1章 新');
      expect(
        resolveLatestChapterTitle([...rows.skip(2), ...rows.take(2)]),
        '第1章 新',
      );
      await ChapterRepository().insertOrUpdateChapters(rows);
      final api = _ChapterContentApi(BookSourceRepository());
      final reader = BookReadingService(
        openLatest: true,
        chapterCacheService: ChapterCacheService(bookContentApi: api),
      );
      await reader.openBook(
        book,
        config: ReadConfig.defaultConfig.copyWith(reverseToc: reverse),
      );
      expect(reader.currentChapter?.url, rows[1].url);
      await reader.finishPreloading();
    });
  }

  test('换源和最新章考虑卷号，重复章号不能跨卷自动匹配', () {
    final rows = [
      for (final (index, title) in [
        '第一卷 第1章 雨夜',
        '第一卷 第2章',
        '第二卷 第1章 归途',
      ].indexed)
        BookChapter(
          bookUrl: 'book',
          url: 'toc/$index',
          title: title,
          index: index,
        ),
    ];
    for (final reversed in [false, true]) {
      final order = reversed ? rows.reversed.toList() : rows;
      final match = matchChapter('第1卷 第一章', order, reversed: reversed);
      expect(order[match.index].url, 'toc/0');
      expect(match.reason, ChapterMatch.sameNumber);
      for (final title in ['第1章', '第三卷 第1章']) {
        final uncertain = matchChapter(
          title,
          order,
          reversed: reversed,
          oldIndex: 1,
        );
        expect(uncertain.reason, ChapterMatch.sameIndex);
        expect(uncertain.index, 1);
      }
      expect(resolveLatestChapterTitle(order), rows.last.title);
      expect(
        resolveLatestChapterTitle(order, preferredTitle: rows.first.title),
        rows.first.title,
      );
    }
  });

  test(
    'pinned chapters do not skew alignment or latest chapter resolution',
    () {
      BookChapter chapter(String title, String url, int index) => BookChapter(
        bookUrl: 'https://source.example/book/pinned',
        title: title,
        url: url,
        index: index,
      );
      final pinned = chapter('第3章', 'pinned/3', 0);
      final one = chapter('第1章', 'toc/1', 1);
      final two = chapter('第2章', 'toc/2', 2);
      final three = chapter('第3章', 'toc/3', 3);
      final asc = [pinned, one, two, three];
      final desc = [pinned, three, two, one];
      final reverse = desc.reversed.toList();
      expect(
        reverse[matchChapter('第3章', reverse, reversed: true).index].url,
        three.url,
      );
      expect(resolveLatestChapterTitle(asc), three.title);
      expect(resolveLatestChapterTitle(desc), three.title);
      expect(desc[latestChapterIndex(desc)].url, three.url);
      expect(
        reverse[latestChapterIndex(reverse, reversed: true)].url,
        three.url,
      );
      expect(
        resolveLatestChapterTitle(desc, preferredTitle: '未知章节'),
        three.title,
      );
    },
  );

  test(
    'initial TOC keeps the first displayed chapter and leaves book off shelf',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/book/not-on-shelf',
        origin: 'https://source.example',
        name: '书架外目录',
        author: '作者',
      );
      final books = BookRepository(databaseService: databaseService);
      final chapters = ChapterRepository(databaseService: databaseService);
      final first = BookChapter(
        bookUrl: book.bookUrl,
        url: 'toc/1',
        title: '第1章',
        index: 0,
      );
      final second = BookChapter(
        bookUrl: book.bookUrl,
        url: 'toc/2',
        title: '第2章',
        index: 1,
      );
      final updated = await chapters.replaceToc(book, [
        first,
        second,
      ], reversed: true);
      expect(updated.durChapterIndex, 0);
      expect(updated.durChapterTitle, second.title);
      expect(await books.getBookByUrl(book.bookUrl), isNull);
      expect(
        (await chapters.getChaptersByBookUrl(
          book.bookUrl,
        )).map((row) => row.url),
        [first.url, second.url],
      );
    },
  );

  test(
    'TOC transaction rolls back chapters when the shelf update fails',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/book/rollback',
        origin: 'https://source.example',
        name: '事务书',
        author: '作者',
        totalChapterNum: 1,
        durChapterTitle: '第1章',
        durChapterPos: 37,
      );
      final books = BookRepository(databaseService: databaseService);
      final chapters = ChapterRepository(databaseService: databaseService);
      await books.insertOrUpdateBook(book);
      final old = BookChapter(
        bookUrl: book.bookUrl,
        url: 'old/1',
        title: '第1章',
        index: 0,
      );
      await chapters.insertOrUpdateChapter(old);
      final db = await databaseService.database;
      await db.execute('''
      CREATE TEMP TRIGGER reject_toc_update BEFORE UPDATE OF total_chapter_num ON books
      BEGIN SELECT RAISE(ABORT, 'forced transaction failure'); END
    ''');
      try {
        await expectLater(
          chapters.replaceToc(book, [
            old.copyWith(url: 'replacement'),
          ], reversed: false),
          throwsA(isA<Exception>()),
        );
        expect(
          (await chapters.getChaptersByBookUrl(book.bookUrl)).single.url,
          old.url,
        );
        final saved = await books.getBookByUrl(book.bookUrl);
        expect(saved?.durChapterPos, 37);
        expect(saved?.durChapterTitle, '第1章');
      } finally {
        await db.execute('DROP TRIGGER reject_toc_update');
      }
    },
  );

  test(
    'inserted chapters relocate reverse progress and preserve old cache on reopen',
    () async {
      final book = Book(
        bookUrl: 'https://source.example/book/relocation',
        origin: 'https://source.example',
        name: '倒序书',
        author: '作者',
        tocUrl: 'https://source.example/toc',
        totalChapterNum: 2,
        durChapterTitle: '第1章',
        durChapterIndex: 1,
        durChapterPos: 9,
      );
      final books = BookRepository(databaseService: databaseService);
      final chapters = ChapterRepository(databaseService: databaseService);
      BookChapter chapter(int number, int index, {String? title}) =>
          BookChapter(
            bookUrl: book.bookUrl,
            url: 'https://source.example/chapter/$number',
            title: title ?? '第$number章',
            index: index,
          );
      final first = chapter(1, 0);
      final second = chapter(2, 1);
      await books.insertOrUpdateBook(book);
      await chapters.insertOrUpdateChapters([first, second]);
      final cache = ChapterCacheService();
      final path = await cache.getChapterCacheFilePath(book.bookUrl, 0);
      await File(path).writeAsString('原本第1章的缓存正文');
      final inserted = chapter(3, 0);
      final updated = await chapters.replaceToc(book, [
        inserted,
        second,
        first,
      ], reversed: true);
      expect(updated.durChapterIndex, 0);
      expect(updated.durChapterPos, 9);
      expect(updated.latestChapterTitle, inserted.title);
      final config = ReadConfig.defaultConfig.copyWith(reverseToc: true);
      final reader = BookReadingService();
      await reader.openBook(book, config: config);
      expect(reader.currentChapter?.url, first.url);
      expect(reader.currentChapterContent, contains('原本第1章的缓存正文'));
      expect(await cache.getCachedOnlineChapter(book, inserted), isNull);
      final unchanged = await chapters.replaceToc(updated, [
        inserted,
        second,
        first,
      ], reversed: true);
      expect(unchanged.durChapterPos, 9);
      final renamed = chapter(1, 0, title: '第一章 新标题');
      final byNumber = await chapters.replaceToc(updated, [
        renamed,
        second,
        inserted,
      ], reversed: true);
      expect(byNumber.durChapterIndex, 2);
      expect(byNumber.durChapterTitle, renamed.title);
      expect(byNumber.durChapterPos, 0);
      final deleted = await chapters.replaceToc(byNumber, [
        inserted,
        second,
      ], reversed: true);
      expect(deleted.durChapterTitle, second.title);
      expect(deleted.durChapterIndex, 0);
      expect(deleted.durChapterPos, 0);
    },
  );
}

List<int> _emptyBodyEpub() {
  final files = {
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': '''
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
    'content.opf': '''
<package version="2.0" unique-identifier="bookid" xmlns="http://www.idpf.org/2007/opf">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="bookid">empty-body-test</dc:identifier>
    <dc:title>Empty Body</dc:title>
    <dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx"><itemref idref="chapter"/></spine>
</package>''',
    'toc.ncx': '''
<ncx version="2005-1" xmlns="http://www.daisy.org/z3986/2005/ncx/">
  <head><meta name="dtb:uid" content="empty-body-test"/></head>
  <docTitle><text>Empty Body</text></docTitle>
  <navMap>
    <navPoint id="chapter" playOrder="1">
      <navLabel><text>Empty chapter</text></navLabel>
      <content src="chapter.xhtml"/>
    </navPoint>
  </navMap>
</ncx>''',
    'chapter.xhtml': '''
<html xmlns="http://www.w3.org/1999/xhtml">
  <head><title>Empty chapter</title></head>
  <body> </body>
</html>''',
  };
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return ZipEncoder().encode(archive)!;
}

class _UnavailableCacheDirectory extends ChapterCacheService {
  @override
  Future<Directory> getCacheDirectory(String bookUrl) async =>
      throw const FileSystemException('synthetic unavailable cache path');
}
