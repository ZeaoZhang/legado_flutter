import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/providers/book_info_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import 'package:mockito/mockito.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/source_change_mocks.dart';
import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment environment;
  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    environment = await TestEnvironment.setup();
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    await environment.tearDown();
  });

  for (final failure in ['shelf', 'source', 'both']) {
    test(
      'changed details publish a coherent edition after $failure lookup failure',
      () async {
        final books = MockBookRepository();
        final sources = MockBookSourceRepository();
        final service = MockBookSourceService();
        final provider = BookInfoProvider(
          bookRepository: books,
          bookSourceRepository: sources,
          bookSourceService: service,
        );
        addTearDown(provider.dispose);
        final oldSource = BookSource(
          bookSourceUrl: 'https://old.example',
          bookSourceName: 'Old source',
        );
        final newSource = BookSource(
          bookSourceUrl: 'https://new.example',
          bookSourceName: 'New source',
        );
        final old = Book(
          bookUrl: '${oldSource.bookSourceUrl}/book',
          origin: oldSource.bookSourceUrl,
          name: 'Old title',
          intro: 'Old intro',
        );
        final replacement = Book(
          bookUrl: '${newSource.bookSourceUrl}/book',
          origin: newSource.bookSourceUrl,
          name: 'New title',
        );
        final shelfFails = failure != 'source';
        final sourceFails = failure != 'shelf';
        final shelf = Completer<Book?>();
        final source = Completer<BookSource?>();
        when(books.getBookByUrl(old.bookUrl)).thenAnswer((_) async => old);
        when(
          sources.getBookSourceByUrl(old.origin),
        ).thenAnswer((_) async => oldSource);
        when(
          service.getBookInfo(
            oldSource,
            old.bookUrl,
            cancelToken: anyNamed('cancelToken'),
          ),
        ).thenAnswer(
          (_) async => throw NeedsLoginException.loginPage(
            bookSourceName: oldSource.bookSourceName,
            bookSourceUrl: oldSource.bookSourceUrl,
            loginUrl: '${oldSource.bookSourceUrl}/login',
          ),
        );
        when(
          books.getBookByUrl(replacement.bookUrl),
        ).thenAnswer((_) => shelf.future);
        when(
          sources.getBookSourceByUrl(replacement.origin),
        ).thenAnswer((_) => source.future);

        await provider.loadBookInfo(old.bookUrl);
        expect(await provider.refreshBookInfo(), isFalse);
        expect(provider.needsLoginException, isNotNull);
        var notifications = 0;
        provider.addListener(() => notifications++);

        final applied = provider.applyChangedBook(
          replacement.copyWith(
            bookUrl: TrialBookUrl.scoped(
              replacement.bookUrl,
              replacement.origin,
            ),
          ),
        );
        if (shelfFails) {
          shelf.completeError(StateError('shelf query error'));
        } else {
          shelf.complete(replacement.copyWith(durChapterPos: 68));
        }
        await Future<void>.delayed(Duration.zero);
        expect(provider.book, same(old));
        expect(provider.bookSource, same(oldSource));
        expect(provider.isInBookshelf, isTrue);
        expect(notifications, 0);

        if (sourceFails) {
          source.completeError(StateError('source query error'));
        } else {
          source.complete(newSource);
        }
        await applied;
        expect(notifications, 1);
        expect(provider.book?.bookUrl, replacement.bookUrl);
        expect(provider.book?.name, replacement.name);
        expect(provider.book?.intro, isNull);
        expect(provider.book?.durChapterPos, shelfFails ? 0 : 68);
        expect(provider.bookSource, sourceFails ? isNull : same(newSource));
        expect(provider.isInBookshelf, !shelfFails);
        expect(provider.needsLoginException, isNull);
        expect(provider.errorMessage, isNull);
      },
    );
  }

  for (final loadLatest in [false, true]) {
    test(
      'pending changed edition cannot replace a newer ${loadLatest ? 'load' : 'change'}',
      () async {
        final books = MockBookRepository();
        final sources = MockBookSourceRepository();
        final provider = BookInfoProvider(
          bookRepository: books,
          bookSourceRepository: sources,
          bookSourceService: MockBookSourceService(),
        );
        addTearDown(provider.dispose);

        const sharedUrl = 'https://example.com/shared';
        final staleSource = BookSource(
          bookSourceUrl: 'https://stale.example',
          bookSourceName: 'Stale source',
        );
        final latestSource = BookSource(
          bookSourceUrl: 'https://latest.example',
          bookSourceName: 'Latest source',
        );
        final stale = Book(
          bookUrl: sharedUrl,
          origin: staleSource.bookSourceUrl,
        );
        final latest = stale.copyWith(origin: latestSource.bookSourceUrl);
        final waiting = Completer<void>();
        final pending = Completer<BookSource?>();
        when(books.getBookByUrl(sharedUrl)).thenAnswer((_) async => latest);
        when(
          sources.getBookSourceByUrl(latest.origin),
        ).thenAnswer((_) async => latestSource);
        when(sources.getBookSourceByUrl(stale.origin)).thenAnswer((_) {
          waiting.complete();
          return pending.future;
        });
        final staleChange = provider.applyChangedBook(stale);
        await waiting.future;
        if (loadLatest) {
          await provider.loadBookInfo(sharedUrl, snapshot: latest);
        } else {
          await provider.applyChangedBook(latest);
        }

        var notifications = 0;
        provider.addListener(() => notifications++);
        pending.complete(staleSource);
        await staleChange;
        expect(notifications, 0);
        expect(provider.book, same(latest));
        expect(provider.bookSource, same(latestSource));
        expect(provider.isInBookshelf, isTrue);
      },
    );
  }

  test(
    'a late old-source refresh cannot restore the old login prompt',
    () async {
      final books = MockBookRepository();
      final sources = MockBookSourceRepository();
      final service = MockBookSourceService();
      final provider = BookInfoProvider(
        bookRepository: books,
        bookSourceRepository: sources,
        bookSourceService: service,
      );
      addTearDown(provider.dispose);
      final oldSource = BookSource(
        bookSourceUrl: 'https://old.example',
        bookSourceName: 'Old source',
      );
      final newSource = BookSource(
        bookSourceUrl: 'https://new.example',
        bookSourceName: 'New source',
      );
      final old = Book(
        bookUrl: 'https://example.com/book',
        origin: oldSource.bookSourceUrl,
      );
      final replacement = old.copyWith(origin: newSource.bookSourceUrl);
      final waiting = Completer<void>();
      final pending = Completer<Book?>();
      when(books.getBookByUrl(old.bookUrl)).thenAnswer((_) async => null);
      when(
        sources.getBookSourceByUrl(old.origin),
      ).thenAnswer((_) async => oldSource);
      when(
        sources.getBookSourceByUrl(replacement.origin),
      ).thenAnswer((_) async => newSource);
      when(
        service.getBookInfo(
          oldSource,
          old.bookUrl,
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer((_) {
        waiting.complete();
        return pending.future;
      });

      await provider.loadBookInfo(old.bookUrl, snapshot: old);
      final refreshing = provider.refreshBookInfo();
      await waiting.future;
      expect(provider.isRefreshing, isTrue);
      await provider.applyChangedBook(replacement);
      expect(provider.isRefreshing, isFalse);

      pending.completeError(
        NeedsLoginException.loginPage(
          bookSourceName: oldSource.bookSourceName,
          bookSourceUrl: oldSource.bookSourceUrl,
        ),
      );
      expect(await refreshing, isFalse);
      expect(provider.book, same(replacement));
      expect(provider.bookSource, same(newSource));
      expect(provider.needsLoginException, isNull);
      expect(provider.errorMessage, isNull);
    },
  );

  test(
    'add from stale details keeps the shelf row and adopts its progress',
    () async {
      final repository = BookRepository(databaseService: dbService);
      final sources = BookSourceRepository(databaseService: dbService);
      final provider = BookInfoProvider(
        bookRepository: repository,
        bookSourceRepository: sources,
        bookSourceService: _PlaceholderBookSourceService(sources),
      );
      addTearDown(provider.dispose);
      final stale = Book(bookUrl: 'https://example.com/race', name: 'Book');
      await provider.applyChangedBook(stale);
      expect(provider.isInBookshelf, isFalse);

      await repository.insertOrUpdateBook(
        stale.copyWith(durChapterIndex: 7, durChapterPos: 125),
      );

      expect(await provider.addToBookshelf(), isFalse);
      expect(provider.isInBookshelf, isTrue);
      expect(provider.book?.durChapterIndex, 7);
      expect(provider.book?.durChapterPos, 125);
      expect(
        (await repository.getBookByUrl(stale.bookUrl))?.durChapterPos,
        125,
      );
    },
  );

  test(
    'continuing a second shelf edition preserves both progress records',
    () async {
      final repository = BookRepository(databaseService: dbService);
      final sources = BookSourceRepository(databaseService: dbService);
      final provider = BookInfoProvider(
        bookRepository: repository,
        bookSourceRepository: sources,
        bookSourceService: _PlaceholderBookSourceService(sources),
      );
      addTearDown(provider.dispose);
      final first = Book(
        bookUrl: 'https://example.com/editions/first',
        name: '同名书',
        author: '同一作者',
        durChapterIndex: 2,
        durChapterPos: 25,
        durChapterTitle: '第 2 章',
      );
      final second = first.copyWith(
        bookUrl: 'https://example.com/editions/second',
        durChapterIndex: 8,
        durChapterPos: 85,
        durChapterTitle: '第 8 章',
      );
      await repository.insertOrUpdateBook(first);
      await repository.insertOrUpdateBook(second);
      await provider.loadBookInfo(second.bookUrl);
      final advanced = second.copyWith(durChapterIndex: 14, durChapterPos: 140);
      await repository.insertOrUpdateBook(advanced);

      for (final edition in [advanced, first]) {
        if (edition == first) await provider.loadBookInfo(first.bookUrl);
        final ready = await provider.prepareBookForRead(provider.book!);
        expect(ready?.bookUrl, edition.bookUrl);
        expect(ready?.durChapterIndex, edition.durChapterIndex);
        expect(ready?.durChapterPos, edition.durChapterPos);
      }
      for (final expected in [first, advanced]) {
        final stored = await repository.getBookByUrl(expected.bookUrl);
        expect(stored?.durChapterIndex, expected.durChapterIndex);
        expect(stored?.durChapterPos, expected.durChapterPos);
        expect(stored?.durChapterTitle, expected.durChapterTitle);
      }
    },
  );

  test(
    'audio progress does not leak into a text preview or a shelved comic',
    () async {
      final repository = BookRepository(databaseService: dbService);
      final sources = BookSourceRepository(databaseService: dbService);
      final provider = BookInfoProvider(
        bookRepository: repository,
        bookSourceRepository: sources,
        bookSourceService: _PlaceholderBookSourceService(sources),
      );
      addTearDown(provider.dispose);
      final audio = Book(
        bookUrl: 'https://example.com/audio',
        name: '同一作品',
        author: '同一作者',
        type: BookType.legacyAudio,
        durChapterIndex: 3,
        durChapterPos: 42000,
      );
      final preview = audio.copyWith(
        bookUrl: 'https://example.com/text',
        type: BookType.text,
        durChapterIndex: 0,
        durChapterPos: 0,
      );
      final comic = preview.copyWith(
        bookUrl: 'https://example.com/comic',
        type: BookType.image,
        durChapterIndex: 6,
        durChapterPos: 12,
      );
      await repository.insertOrUpdateBook(audio);
      await provider.applyChangedBook(preview);

      final trial = await provider.prepareBookForRead(provider.book!);
      expect(trial?.type, BookType.text);
      expect(trial?.durChapterPos, 0);
      expect(provider.isInBookshelf, isFalse);
      expect(await repository.getBookByUrl(preview.bookUrl), isNull);

      await repository.insertOrUpdateBook(comic);
      await provider.loadBookInfo(comic.bookUrl);
      final ready = await provider.prepareBookForRead(provider.book!);
      expect(ready?.type, BookType.image);
      expect(ready?.durChapterIndex, 6);
      expect((await repository.getBookByUrl(comic.bookUrl))?.durChapterPos, 12);
      expect(
        (await repository.getBookByUrl(audio.bookUrl))?.durChapterPos,
        42000,
      );
    },
  );

  test('ordinary add refuses to save an undownloaded WebFile', () async {
    final repository = BookRepository(databaseService: dbService);
    final sources = BookSourceRepository(databaseService: dbService);
    final provider = BookInfoProvider(
      bookRepository: repository,
      bookSourceRepository: sources,
      bookSourceService: _PlaceholderBookSourceService(sources),
    );
    addTearDown(provider.dispose);
    final book = Book(
      bookUrl: 'https://example.com/download',
      origin: 'https://example.com/source',
      type: BookType.legacyFile,
    );
    await provider.applyChangedBook(book);

    await expectLater(provider.addToBookshelf(), throwsStateError);
    expect(await repository.getBookByUrl(book.bookUrl), isNull);
    expect(provider.isInBookshelf, isFalse);
  });

  for (final fail in [false, true]) {
    test('试读检测到目录缺口，补拉${fail ? "失败保留原目录" : "成功原子替换且不入架"}', () async {
      final sources = BookSourceRepository(databaseService: dbService);
      final chapters = ChapterRepository(databaseService: dbService);
      final books = BookRepository(databaseService: dbService);
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试源',
      );
      await sources.insertOrUpdateBookSource(source);
      final service = _PendingChapterListService(sources);
      final provider = BookInfoProvider(
        bookRepository: books,
        bookSourceRepository: sources,
        bookSourceService: service,
        chapterRepository: chapters,
      );
      addTearDown(provider.dispose);
      final book = Book(
        bookUrl: 'https://example.com/book/1',
        tocUrl: 'https://example.com/book/1/toc',
        name: '试读',
        author: '作者',
        origin: source.bookSourceUrl,
        totalChapterNum: 2,
      );
      final trialUrl = TrialBookUrl.scoped(book.bookUrl, book.origin);
      BookChapter entry(int i) =>
          BookChapter(bookUrl: trialUrl, index: i, url: '/$i', title: '章$i');
      await chapters.insertOrUpdateChapters([entry(0), entry(2)]);
      await provider.applyChangedBook(book);
      final request = provider.validateChaptersAvailable();
      await Future.any([request, service.started.future]);
      expect(service.started.isCompleted, isTrue);
      if (fail) {
        service.response.completeError(TimeoutException('page 2'));
      } else {
        service.response.complete([entry(0), entry(1)]);
      }
      expect((await request).success, !fail);
      final stored = await chapters.getChaptersByBookUrl(trialUrl);
      expect(stored.map((c) => c.url), fail ? ['/0', '/2'] : ['/0', '/1']);
      expect(await books.getBookByUrl(book.bookUrl), isNull);
      if (!fail) {
        // A complete cached TOC remains usable while book details are pending.
        final details = Completer<void>();
        final cached = await provider
            .validateChaptersAvailable(beforeRemote: details.future)
            .timeout(const Duration(seconds: 2));
        expect(cached.chapters.map((c) => c.url), ['/0', '/1']);
      }
    });
  }

  for (final dispose in [false, true]) {
    final exit = dispose ? 'disposal' : 'exit';
    test('late chapters are discarded after $exit', () async {
      final sources = BookSourceRepository(databaseService: dbService);
      final chapters = ChapterRepository(databaseService: dbService);
      final source = BookSource(
        bookSourceUrl: 'https://example.com/source',
        bookSourceName: '试读书源',
      );
      await sources.insertOrUpdateBookSource(source);
      final service = _PendingChapterListService(sources);
      final provider = _TrackingBookInfoProvider(
        bookRepository: BookRepository(databaseService: dbService),
        bookSourceRepository: sources,
        bookSourceService: service,
        chapterRepository: chapters,
      );
      if (!dispose) addTearDown(provider.dispose);
      final book = Book(
        bookUrl: 'https://example.com/book/preview',
        tocUrl: 'https://example.com/book/preview/toc',
        origin: source.bookSourceUrl,
        name: '试读书籍',
        author: '作者',
      );
      await provider.applyChangedBook(book);
      final validation = provider.validateChaptersAvailable();
      final token = await service.started.future;
      if (dispose) {
        provider.dispose();
      } else {
        provider.cancelChapterValidation();
        expect(provider.isValidatingChapters, isFalse);
      }
      final notificationsBeforeCompletion = provider.notifications;
      expect(token?.isCancelled, isTrue);
      expect((await validation).success, isFalse);

      service.response.complete([
        BookChapter(
          bookUrl: book.bookUrl,
          url: 'https://example.com/book/preview/1',
          title: '第一章',
          index: 0,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(
        await chapters.getChaptersByBookUrl(
          TrialBookUrl.scoped(book.bookUrl, book.origin),
        ),
        isEmpty,
      );
      expect(provider.notifications, notificationsBeforeCompletion);
    });
  }

  group('BookInfoProvider metadata fallback', () {
    for (final switchDuringPreparation in [false, true]) {
      test(
        'cached read keeps its source when enrichment switches '
        '${switchDuringPreparation ? 'during' : 'before'} preparation',
        () async {
          final books = _PendingReadBookRepository(databaseService: dbService);
          final sources = BookSourceRepository(databaseService: dbService);
          final chapters = ChapterRepository(databaseService: dbService);
          final primary = BookSource(
            bookSourceUrl: 'https://primary.example',
            bookSourceName: 'Primary',
          );
          final alternate = BookSource(
            bookSourceUrl: 'https://alternate.example',
            bookSourceName: 'Alternate',
          );
          await sources.insertOrUpdateBookSource(primary);
          await sources.insertOrUpdateBookSource(alternate);
          final alternateBook = Book(
            bookUrl: '${alternate.bookSourceUrl}/book',
            tocUrl: '${alternate.bookSourceUrl}/toc',
            origin: alternate.bookSourceUrl,
            name: 'Cached book',
          );
          final service = _PendingEnrichmentService(sources, alternateBook);
          final provider = BookInfoProvider(
            bookRepository: books,
            bookSourceRepository: sources,
            bookSourceService: service,
            chapterRepository: chapters,
          );
          addTearDown(provider.dispose);
          final search = SearchBook(
            bookUrl: '${primary.bookSourceUrl}/book',
            name: alternateBook.name,
            origin: primary.bookSourceUrl,
            originName: primary.bookSourceName,
            sourceCandidates: [
              BookSourceCandidate(
                sourceUrl: alternate.bookSourceUrl,
                sourceName: alternate.bookSourceName,
                bookUrl: alternateBook.bookUrl,
                tocUrl: alternateBook.tocUrl,
                type: alternateBook.type,
              ),
            ],
          );
          final trialUrl = TrialBookUrl.scoped(search.bookUrl, search.origin);
          await chapters.insertOrUpdateChapters([
            BookChapter(
              bookUrl: trialUrl,
              index: 0,
              url: '/chapter/1',
              title: 'Cached chapter',
            ),
          ]);
          final details = provider.loadBookInfoFromSearchResult(search);
          final hold = books.readLookup;
          try {
            await Future.any([details, service.started.future]);
            expect(service.started.isCompleted, isTrue);
            final validation = await provider
                .validateChaptersAvailable(beforeRemote: details)
                .timeout(const Duration(seconds: 2));
            expect(validation.chapters.single.bookUrl, trialUrl);
            final validated = validation.validatedBook!;

            if (!switchDuringPreparation) {
              service.primaryResponse.complete(null);
              await details;
            }
            books.holdNextLookup = true;
            final preparation = provider.prepareBookForRead(validated);
            if (switchDuringPreparation) {
              service.primaryResponse.complete(null);
              await details;
            }
            expect(provider.book?.bookUrl, alternateBook.bookUrl);
            hold.complete(null);

            final ready = await preparation;
            expect(books.preparationUrl, search.bookUrl);
            expect(ready?.bookUrl, trialUrl);
            expect(ready?.origin, primary.bookSourceUrl);
            expect(provider.book?.bookUrl, alternateBook.bookUrl);
            expect(provider.book?.origin, alternate.bookSourceUrl);
          } finally {
            if (!hold.isCompleted) hold.complete(null);
            if (!service.primaryResponse.isCompleted) {
              service.primaryResponse.complete(null);
            }
            await details;
          }
        },
      );
    }

    test('搜索结果进入详情时用搜索元数据兜底占位详情字段', () async {
      final sourceRepository = BookSourceRepository(databaseService: dbService);
      final source = BookSource(
        bookSourceUrl: 'https://example.com/source',
        bookSourceName: '纵横中文网',
      );
      await sourceRepository.insertOrUpdateBookSource(source);

      final provider = BookInfoProvider(
        bookRepository: BookRepository(databaseService: dbService),
        bookSourceRepository: sourceRepository,
        bookSourceService: _PlaceholderBookSourceService(sourceRepository),
      );
      addTearDown(provider.dispose);

      await provider.loadBookInfoFromSearchResult(
        SearchBook.create(
          bookUrl: 'https://example.com/book/1',
          name: '完美世界',
          author: '辰东',
          kind: '玄幻',
          originName: source.bookSourceName,
          origin: source.bookSourceUrl,
          coverUrl: 'https://example.com/cover.jpg',
          intro: '一粒尘可填海，一根草斩尽日月星辰。',
          latestChapterTitle: '第一章 大荒',
          type: 1,
        ),
      );

      expect(provider.errorMessage, isNull);
      expect(provider.isLoading, isFalse);
      expect(provider.isInBookshelf, isFalse);
      expect(provider.bookSource?.bookSourceName, source.bookSourceName);

      final book = provider.book;
      expect(book, isNotNull);
      expect(book!.name, '完美世界');
      expect(book.author, '辰东');
      expect(book.kind, '玄幻');
      expect(book.coverUrl, 'https://example.com/cover.jpg');
      expect(book.intro, '一粒尘可填海，一根草斩尽日月星辰。');
      expect(book.latestChapterTitle, '第一章 大荒');
      expect(book.type, 1);
      expect(book.tocUrl, 'https://example.com/toc/1');
    });

    test('详情名覆盖遵循 canReName 双重 gate', () async {
      var sourceIndex = 0;

      Future<Book?> loadBook({
        required String? ruleCanReName,
        required bool callerCanReName,
        required String searchName,
        required String searchAuthor,
        required String detailName,
        required String detailAuthor,
      }) async {
        final sourceUrl = 'https://example.com/source/${sourceIndex++}';
        final source = BookSource(
          bookSourceUrl: sourceUrl,
          bookSourceName: '测试书源',
          ruleBookInfo: BookInfoRule(canReName: ruleCanReName),
        );
        final sourceRepository = BookSourceRepository(
          databaseService: dbService,
        );
        await sourceRepository.insertOrUpdateBookSource(source);

        final provider = BookInfoProvider(
          bookRepository: BookRepository(databaseService: dbService),
          bookSourceRepository: sourceRepository,
          bookSourceService: _PlaceholderBookSourceService(
            sourceRepository,
            responseBook: Book(
              bookUrl: 'https://example.com/book/$sourceIndex',
              origin: sourceUrl,
              originName: source.bookSourceName,
              name: detailName,
              author: detailAuthor,
              type: 1,
            ),
          ),
        );
        addTearDown(provider.dispose);

        await provider.loadBookInfoFromSearchResult(
          SearchBook.create(
            bookUrl: 'https://example.com/book/$sourceIndex',
            name: searchName,
            author: searchAuthor,
            origin: sourceUrl,
            originName: source.bookSourceName,
            type: 1,
          ),
          canReName: callerCanReName,
        );
        return provider.book;
      }

      final markerEmpty = await loadBook(
        ruleCanReName: '',
        callerCanReName: true,
        searchName: '搜索书名',
        searchAuthor: '搜索作者',
        detailName: '详情书名',
        detailAuthor: '详情作者',
      );
      expect(markerEmpty?.name, '搜索书名');
      expect(markerEmpty?.author, '搜索作者');

      final markerAndCallerAllow = await loadBook(
        ruleCanReName: '1',
        callerCanReName: true,
        searchName: '搜索书名',
        searchAuthor: '搜索作者',
        detailName: '详情书名',
        detailAuthor: '详情作者',
      );
      expect(markerAndCallerAllow?.name, '详情书名');
      expect(markerAndCallerAllow?.author, '详情作者');

      final callerDenied = await loadBook(
        ruleCanReName: '1',
        callerCanReName: false,
        searchName: '搜索书名',
        searchAuthor: '搜索作者',
        detailName: '详情书名',
        detailAuthor: '详情作者',
      );
      expect(callerDenied?.name, '搜索书名');
      expect(callerDenied?.author, '搜索作者');

      final previousFieldsEmpty = await loadBook(
        ruleCanReName: '',
        callerCanReName: false,
        searchName: '',
        searchAuthor: '',
        detailName: '详情书名',
        detailAuthor: '详情作者',
      );
      expect(previousFieldsEmpty?.name, '详情书名');
      expect(previousFieldsEmpty?.author, '详情作者');
    });

    test('刷新详情时更新 transient downloadUrls', () async {
      final source = BookSource(
        bookSourceUrl: 'https://example.com/source/downloads',
        bookSourceName: '下载源',
        ruleBookInfo: BookInfoRule(downloadUrls: r'$.files[*]'),
      );
      final sourceRepository = BookSourceRepository(databaseService: dbService);
      await sourceRepository.insertOrUpdateBookSource(source);

      final provider = BookInfoProvider(
        bookRepository: BookRepository(databaseService: dbService),
        bookSourceRepository: sourceRepository,
        bookSourceService: _SequentialBookSourceService(sourceRepository, [
          Book(
            bookUrl: 'https://example.com/book/1',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            name: '下载书',
            type: 1,
            downloadUrls: ['https://example.com/old.epub'],
          ),
          Book(
            bookUrl: 'https://example.com/book/1',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            name: '下载书',
            type: 1,
            downloadUrls: ['https://example.com/new.epub'],
          ),
          Book(
            bookUrl: 'https://example.com/book/1',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            name: '下载书',
            type: 1,
          ),
        ]),
      );
      addTearDown(provider.dispose);

      await provider.loadBookInfoFromSearchResult(
        SearchBook.create(
          bookUrl: 'https://example.com/book/1',
          name: '下载书',
          author: '作者',
          originName: source.bookSourceName,
          origin: source.bookSourceUrl,
          type: 1,
        ),
      );
      expect(provider.book?.downloadUrls, ['https://example.com/old.epub']);

      expect(await provider.refreshBookInfo(), isTrue);
      expect(provider.book?.downloadUrls, ['https://example.com/new.epub']);

      expect(await provider.refreshBookInfo(), isTrue);
      expect(provider.book?.downloadUrls, isNull);
    });
  });
}

class _TrackingBookInfoProvider extends BookInfoProvider {
  _TrackingBookInfoProvider({
    required super.bookRepository,
    required super.bookSourceRepository,
    required super.bookSourceService,
    required super.chapterRepository,
  });

  int notifications = 0;

  @override
  void notifyListeners() {
    notifications++;
    super.notifyListeners();
  }
}

class _PendingReadBookRepository extends BookRepository {
  _PendingReadBookRepository({super.databaseService});

  final readLookup = Completer<Book?>();
  bool holdNextLookup = false;
  String? preparationUrl;

  @override
  Future<Book?> getBookByUrl(String bookUrl) {
    if (!holdNextLookup) return super.getBookByUrl(bookUrl);
    holdNextLookup = false;
    preparationUrl = bookUrl;
    return readLookup.future;
  }
}

class _PendingEnrichmentService extends BookSourceService {
  _PendingEnrichmentService(super.bookSourceRepository, this.alternateBook);

  final Book alternateBook;
  final started = Completer<void>();
  final primaryResponse = Completer<Book?>();

  @override
  Future<Book?> getBookInfo(
    BookSource source,
    String bookUrl, {
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    if (source.bookSourceUrl == alternateBook.origin) return alternateBook;
    started.complete();
    return primaryResponse.future;
  }
}

class _PendingChapterListService extends BookSourceService {
  _PendingChapterListService(super.bookSourceRepository);

  final started = Completer<CancelToken?>();
  final response = Completer<List<BookChapter>>();

  @override
  Future<List<BookChapter>> getChapterList(
    BookSource source,
    Book book, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) {
    started.complete(cancelToken);
    return response.future;
  }
}

class _SequentialBookSourceService extends BookSourceService {
  _SequentialBookSourceService(super.bookSourceRepository, this.responses);

  final List<Book> responses;
  var _responseIndex = 0;

  @override
  Future<Book?> getBookInfo(
    BookSource source,
    String bookUrl, {
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    final response = responses[_responseIndex++];
    return response.copyWith(bookUrl: bookUrl);
  }
}

class _PlaceholderBookSourceService extends BookSourceService {
  _PlaceholderBookSourceService(
    super.bookSourceRepository, {
    this.responseBook,
  });

  final Book? responseBook;

  @override
  Future<Book?> getBookInfo(
    BookSource source,
    String bookUrl, {
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    final responseBook = this.responseBook;
    if (responseBook != null) {
      return responseBook.copyWith(bookUrl: bookUrl);
    }

    return Book(
      bookUrl: bookUrl,
      tocUrl: 'https://example.com/toc/1',
      origin: source.bookSourceUrl,
      originName: source.bookSourceName,
      name: '未知书名 [${source.bookSourceName}]',
      author: '佚名',
      coverUrl: '',
      intro: '',
      type: 0,
    );
  }
}
