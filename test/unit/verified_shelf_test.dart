import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/providers/book_info_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/verified_shelf_service.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final database = DatabaseService.instance;
  late TestEnvironment environment;
  late Database db;
  late BookRepository books;
  late BookSourceRepository sources;
  late ChapterRepository chapters;
  late _DirectorySource engine;
  late BookInfoProvider provider;
  late Book book;
  late BookChapter chapter;
  late BookSource source;

  setUp(() async {
    environment = await TestEnvironment.setup();
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await database.recreateSchemaForTest(db);
    await database.setTestDatabase(db);
    books = BookRepository(databaseService: database);
    sources = BookSourceRepository(databaseService: database);
    chapters = ChapterRepository(databaseService: database);
    engine = _DirectorySource(sources);
    provider = BookInfoProvider(
      bookRepository: books,
      bookSourceRepository: sources,
      bookSourceService: engine,
      chapterRepository: chapters,
    );
    source = BookSource(
      bookSourceUrl: 'https://chosen.example',
      bookSourceName: 'Chosen',
    );
    await sources.insertOrUpdateBookSource(source);
    book = Book(
      bookUrl: '${source.bookSourceUrl}/book',
      tocUrl: '${source.bookSourceUrl}/toc',
      origin: source.bookSourceUrl,
      name: 'Example book',
    );
    chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: '${source.bookSourceUrl}/one',
      title: 'One',
      index: 0,
    );
  });

  tearDown(() async {
    provider.dispose();
    database.clearTestDatabase();
    await db.close();
    await environment.tearDown();
  });

  Widget details(SearchBook result) => MultiProvider(
    providers: [
      Provider<BookRepository>.value(value: books),
      Provider<BookSourceRepository>.value(value: sources),
      Provider<ChapterRepository>.value(value: chapters),
      Provider<BookSourceService>.value(value: engine),
      ChangeNotifierProvider(
        create: (_) => BookshelfProvider(databaseService: database),
      ),
    ],
    child: MaterialApp(home: BookInfoPage.fromSearchResult(result)),
  );

  for (final comparison in [false, true]) {
    testWidgets(
      '${comparison ? "comparison" : "ordinary"} detail honors the supplied candidate routes',
      (tester) async {
        const alternate = BookSourceCandidate(
          sourceUrl: 'https://alternate.example',
          sourceName: '备用',
          bookUrl: 'https://alternate.example/book',
          tocUrl: 'https://alternate.example/toc',
          type: BookType.text,
          variable: '{"edition":"alternate"}',
        );
        final primary = BookSourceCandidate(
          sourceUrl: book.origin,
          sourceName: source.bookSourceName,
          bookUrl: book.bookUrl,
          tocUrl: book.tocUrl,
          type: book.type,
        );
        await tester.runAsync(() async {
          await sources.insertOrUpdateBookSource(
            BookSource(
              bookSourceUrl: alternate.sourceUrl,
              bookSourceName: alternate.sourceName,
            ),
          );
        });
        if (comparison) engine.detailByRoute[book.bookUrl] = book;
        engine.detailByRoute[alternate.bookUrl] = book.copyWith(
          bookUrl: alternate.bookUrl,
          intro: '备用书源详情',
        );
        final result = SearchBook(
          bookUrl: book.bookUrl,
          tocUrl: book.tocUrl,
          name: book.name,
          origin: book.origin,
          sourceCandidates: [primary, alternate],
        );
        await tester.pumpWidget(
          details(comparison ? result.edition(primary) : result),
        );
        final info = await _waitForDetail(tester);
        expect(
          info.book?.bookUrl,
          comparison ? primary.bookUrl : alternate.bookUrl,
        );
        if (!comparison) {
          expect(info.book?.intro, '备用书源详情');
          expect(info.book?.variable, alternate.variable);
        }
      },
    );
  }

  for (final replace in [false, true]) {
    testWidgets(
      'pending verification ${replace ? "removes the replaced same-URL edition only" : "refreshes the originating detail page"}',
      (tester) async {
        const key = 'book_shelf_pending_v1';
        final alternate = BookSourceCandidate(
          sourceUrl: 'https://alternate.example',
          sourceName: '备用',
          bookUrl: book.bookUrl,
          tocUrl: 'https://alternate.example/toc',
          type: book.type,
        );
        final unrelated = book.copyWith(
          origin: 'https://unrelated.example',
          name: 'Keep pending',
        );
        SharedPreferences.setMockInitialValues({
          key: [
            jsonEncode({
              'book': book.toJson(),
              'candidates': [alternate.toJson()],
            }),
            jsonEncode({'book': unrelated.toJson(), 'candidates': []}),
          ],
        });
        await tester.runAsync(() async {
          await sources.insertOrUpdateBookSource(
            BookSource(
              bookSourceUrl: alternate.sourceUrl,
              bookSourceName: alternate.sourceName,
            ),
          );
        });
        engine.directory = Future.value(replace ? [] : [chapter]);
        engine.detailByRoute[book.bookUrl] = book;
        await tester.pumpWidget(
          details(
            SearchBook(
              bookUrl: book.bookUrl,
              tocUrl: book.tocUrl,
              origin: book.origin,
              name: book.name,
            ),
          ),
        );
        await _waitForDetail(tester);
        expect(find.text('加入书架'), findsOneWidget);
        await tester.tap(find.byTooltip('书籍操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('收藏待查'));
        await _waitFor(
          tester,
          () => find.text('Keep pending').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(book.name));
        if (replace) {
          await _waitFor(
            tester,
            () => find.text('未加入书架').evaluate().isNotEmpty,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('换源'));
          await tester.pumpAndSettle();
          engine.directory = Future.value([chapter]);
          await tester.tap(find.text('备用'));
        }
        await _waitFor(tester, () => find.text(book.name).evaluate().isEmpty);
        await tester.pumpAndSettle();
        expect(find.text('Keep pending'), findsOneWidget);
        final saved = await tester.runAsync(
          () => books.getBookByUrl(book.bookUrl),
        );
        expect(saved?.origin, replace ? alternate.sourceUrl : book.origin);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text(replace ? '加入书架' : '已在书架'), findsOneWidget);
      },
    );
  }

  test('leaving details while loading ignores the late response', () async {
    final pending = Completer<Book?>();
    engine.pendingDetails = pending.future;
    final page = BookInfoProvider(
      bookRepository: books,
      bookSourceRepository: sources,
      bookSourceService: engine,
      chapterRepository: chapters,
    );
    final lookup = page.loadBookInfoFromSearchResult(
      SearchBook(bookUrl: book.bookUrl, origin: book.origin, name: book.name),
    );
    await engine.detailStarted.future;
    page.dispose();
    pending.complete(book);
    await lookup;
  });

  test('a cancelled lookup cannot supply a later shelf add', () async {
    await sources.insertOrUpdateBookSource(
      source.copyWith(ruleBookInfo: BookInfoRule(tocUrl: '.catalog@href')),
    );
    final pending = Completer<Book?>();
    engine.pendingDetails = pending.future;
    final lookup = provider.loadBookInfoFromSearchResult(
      SearchBook(bookUrl: book.bookUrl, origin: book.origin, name: book.name),
    );
    await engine.detailStarted.future;
    provider.cancelAllRequests();
    engine.pendingDetails = null;
    engine.detailByRoute[book.bookUrl] = book;
    engine.directory = Future.value([chapter]);
    final save = provider.addVerifiedBook(CancelToken());
    pending.complete(book.copyWith(tocUrl: 'https://stale.example/old'));
    await lookup;
    expect((await save).status, VerifiedShelfStatus.added);
    expect(engine.requested.single, (book.origin, book.tocUrl));
  });

  for (final cancel in [false, true]) {
    test(
      'a quick shelf add reuses the pending detail request (cancel=$cancel)',
      () async {
        await sources.insertOrUpdateBookSource(
          source.copyWith(ruleBookInfo: BookInfoRule(tocUrl: '.catalog@href')),
        );
        final pending = Completer<Book?>();
        engine.pendingDetails = pending.future;
        engine.directory = Future.value([chapter]);
        final details = provider.loadBookInfoFromSearchResult(
          SearchBook(
            bookUrl: book.bookUrl,
            origin: book.origin,
            name: book.name,
          ),
        );
        await engine.detailStarted.future;
        final token = CancelToken();
        final save = provider.addVerifiedBook(token);
        if (cancel) {
          token.cancel('closed shelf dialog');
          expect((await save).status, VerifiedShelfStatus.cancelled);
        }
        pending.complete(book);
        await details;
        if (cancel) {
          expect(await books.getBookByUrl(book.bookUrl), isNull);
          expect(engine.requested, isEmpty);
          expect(provider.book?.tocUrl, book.tocUrl);
        } else {
          expect((await save).status, VerifiedShelfStatus.added);
          expect(engine.requested.single, (book.origin, book.tocUrl));
          expect((await books.getBookByUrl(book.bookUrl))?.tocUrl, book.tocUrl);
        }
        expect(engine.detailCalls, 1);
      },
    );
  }

  for (final fromSearch in [false, true]) {
    Future<void> prepare() async {
      if (fromSearch) {
        provider.prepareSearchBookForShelf(
          SearchBook(
            bookUrl: book.bookUrl,
            tocUrl: book.tocUrl,
            origin: book.origin,
            name: book.name,
          ),
        );
      } else {
        await provider.applyChangedBook(book);
      }
    }

    group(fromSearch ? 'search result' : 'book details', () {
      test(
        'valid directory adds once without requesting body and preserves progress',
        () async {
          await prepare();
          final pending = Completer<List<BookChapter>>();
          engine.directory = pending.future;
          final first = provider.addVerifiedBook(CancelToken());
          await engine.entered.future;
          final second = await provider.addVerifiedBook(CancelToken());
          expect(second.status, VerifiedShelfStatus.cancelled);
          pending.complete([chapter]);
          expect((await first).status, VerifiedShelfStatus.added);
          expect(provider.isInBookshelf, isTrue);
          expect(engine.requested.single, (book.origin, book.tocUrl));
          expect(
            (await chapters.getChaptersByBookUrl(book.bookUrl)).single.url,
            chapter.url,
          );
          await books.updateBookProgress(
            bookUrl: book.bookUrl,
            chapterIndex: 0,
            chapterPos: 98,
          );
          expect(
            (await provider.addVerifiedBook(CancelToken())).status,
            VerifiedShelfStatus.existing,
          );
          expect(provider.book?.durChapterPos, 98);
          expect(engine.requested, hasLength(1));
        },
      );

      test(
        'an empty directory, login requirement and timeout leave the shelf empty',
        () async {
          await prepare();
          engine.directory = Future.value([]);
          expect(
            (await provider.addVerifiedBook(CancelToken())).error,
            contains('有效目录'),
          );
          engine.problem = NeedsLoginException(
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            domain: 'chosen.example',
            cookieKey: 'session',
            message: 'login',
          );
          expect(
            (await provider.addVerifiedBook(
              CancelToken(),
            )).loginSource?.bookSourceUrl,
            book.origin,
          );
          engine.problem = BookSourceTimeoutException(
            message: 'timeout',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            timeout: Duration.zero,
            operation: 'getChapterList',
          );
          expect(
            (await provider.addVerifiedBook(CancelToken())).error,
            contains('超时'),
          );
          expect(await books.getBookByUrl(book.bookUrl), isNull);
          expect(provider.isInBookshelf, isFalse);
        },
      );

      test('cancellation ignores a chapter list completed later', () async {
        await prepare();
        final pending = Completer<List<BookChapter>>();
        engine.directory = pending.future;
        final cancel = CancelToken();
        final request = provider.addVerifiedBook(cancel);
        await engine.entered.future;
        cancel.cancel();
        expect((await request).status, VerifiedShelfStatus.cancelled);
        pending.complete([chapter]);
        expect(await books.getBookByUrl(book.bookUrl), isNull);
        expect(await chapters.getChaptersByBookUrl(book.bookUrl), isEmpty);
      });

      test(
        'chapter database failure rolls back the shelf row and permits retry',
        () async {
          await prepare();
          await db.execute(
            'CREATE TRIGGER reject_shelf_toc BEFORE INSERT ON book_chapters '
            "BEGIN SELECT RAISE(ABORT, 'reject toc'); END",
          );
          engine.directory = Future.value([chapter]);
          expect(
            (await provider.addVerifiedBook(CancelToken())).error,
            contains('保存到书架失败'),
          );
          expect(await books.getBookByUrl(book.bookUrl), isNull);
          expect(provider.isInBookshelf, isFalse);
          await db.execute('DROP TRIGGER reject_shelf_toc');
          expect(
            (await provider.addVerifiedBook(CancelToken())).status,
            VerifiedShelfStatus.added,
          );
        },
      );
    });
  }

  test(
    'complete same-edition trial directory is sufficient and a missing index is not',
    () async {
      final trialUrl = TrialBookUrl.scoped(book.bookUrl, book.origin);
      await chapters.insertOrUpdateChapters([
        chapter.copyWith(bookUrl: trialUrl),
      ]);
      await provider.applyChangedBook(book.copyWith(totalChapterNum: 2));
      engine.directory = Future.value([]);
      expect(
        (await provider.addVerifiedBook(CancelToken())).status,
        VerifiedShelfStatus.failed,
      );
      await provider.applyChangedBook(book.copyWith(totalChapterNum: 1));
      expect(
        (await provider.addVerifiedBook(CancelToken())).status,
        VerifiedShelfStatus.added,
      );
      expect(engine.requested, hasLength(1));
      expect(
        (await chapters.getChaptersByBookUrl(book.bookUrl)).single.url,
        chapter.url,
      );
    },
  );

  test(
    'verified shelf rejects a complete TOC owned by another edition or legacy orphan',
    () async {
      final otherTrialUrl = TrialBookUrl.scoped(
        book.bookUrl,
        'https://other.example',
      );
      await chapters.insertOrUpdateChapters([
        chapter.copyWith(bookUrl: otherTrialUrl, title: 'Other trial'),
        chapter.copyWith(title: 'Legacy orphan'),
      ]);
      provider.prepareBookForShelf(book.copyWith(totalChapterNum: 1));
      engine.directory = Future.value([]);

      expect(
        (await provider.addVerifiedBook(CancelToken())).status,
        VerifiedShelfStatus.failed,
      );
      expect(await books.getBookByUrl(book.bookUrl), isNull);
      expect(engine.requested.single.$1, book.origin);
      expect(
        (await chapters.getChaptersByBookUrl(book.bookUrl)).single.title,
        'Legacy orphan',
      );
    },
  );

  test(
    'same URL trial keeps each edition TOC, rules, variables and shelf progress separate',
    () async {
      final other = BookSource(
        bookSourceUrl: 'https://other.example',
        bookSourceName: 'Other',
      );
      await sources.insertOrUpdateBookSource(other);
      final testEngine = _EditionEngine(source.bookSourceUrl);
      final service = BookSourceService(sources, bookSourceEngine: testEngine);
      final trial = BookInfoProvider(
        bookRepository: books,
        bookSourceRepository: sources,
        bookSourceService: service,
        chapterRepository: chapters,
      );
      addTearDown(trial.dispose);
      final first = book.copyWith(variable: '{"edition":"A"}');
      final second = book.copyWith(
        origin: other.bookSourceUrl,
        variable: '{"edition":"B"}',
      );

      await trial.applyChangedBook(first);
      final firstCheck = await trial.validateChaptersAvailable();
      expect(firstCheck.success, isTrue);
      final firstUrl = (await trial.prepareBookForRead(
        firstCheck.validatedBook!,
      ))!.bookUrl;
      await trial.applyChangedBook(second);
      final secondCheck = await trial.validateChaptersAvailable();
      expect(secondCheck.success, isTrue);
      final secondUrl = (await trial.prepareBookForRead(
        secondCheck.validatedBook!,
      ))!.bookUrl;
      expect(secondUrl, isNot(firstUrl));
      expect((await chapters.getChaptersByBookUrl(firstUrl)).single.title, 'A');
      expect(
        (await chapters.getChaptersByBookUrl(secondUrl)).single.title,
        'B',
      );
      expect(await books.getBookByUrl(book.bookUrl), isNull);

      await books.insertOrUpdateBook(first.copyWith(durChapterPos: 87));
      await chapters.insertOrUpdateChapters([
        chapter.copyWith(title: 'Shelved A'),
      ]);
      await trial.applyChangedBook(second);
      final check = await trial.validateChaptersAvailable();
      expect(check.chapters.single.title, 'B');
      final reading = (await trial.prepareBookForRead(check.validatedBook!))!;
      expect(trial.isInBookshelf, isFalse);
      expect(reading.bookUrl, secondUrl);
      expect(reading.durChapterPos, 0);
      final directory = await service.getChapterList(other, reading);
      expect(directory.single.url, '${book.bookUrl}/same-chapter');
      final cache = ChapterCacheRepository(databaseService: database);
      final cachedChapter = directory.single.copyWith(bookUrl: firstUrl);
      await cache.writeOnlineChapter(
        first.copyWith(bookUrl: firstUrl),
        cachedChapter,
        'A body',
      );
      expect(await cache.readOnlineChapter(reading, directory.single), isNull);
      final body = await service.getChapterContent(
        other,
        reading,
        directory.single.copyWith(bookUrl: secondUrl),
      );
      expect(
        body,
        'B|${book.bookUrl}|${book.bookUrl}|${second.variable}|B chapter variable',
      );
      expect(
        (await service.getBookInfo(other, secondUrl))?.bookUrl,
        book.bookUrl,
      );
      await cache.writeOnlineChapter(reading, directory.single, body!);
      final reader = BookReadingService(
        bookRepository: books,
        bookSourceRepository: sources,
        bookSourceService: service,
      );
      await reader.openBook(reading);
      expect(reader.currentBook?.origin, other.bookSourceUrl);
      expect(reader.currentChapter?.title, 'B');
      expect(reader.currentChapterContent, contains('B chapter variable'));
      await reader.saveProgress(chapterIndex: 0, chapterPos: 20);
      expect(reader.currentBook?.durChapterPos, 20);
      expect(await books.getBookByUrl(secondUrl), isNull);
      final stored = await books.getBookByUrl(book.bookUrl);
      expect(stored?.variable, first.variable);
      expect(stored?.durChapterPos, 87);
      expect(
        (await chapters.getChaptersByBookUrl(book.bookUrl)).single.title,
        'Shelved A',
      );
    },
  );

  test(
    'same URL from a different source stays selected and cannot displace the shelf row',
    () async {
      await books.insertOrUpdateBook(
        book.copyWith(origin: 'https://other.example', durChapterPos: 87),
      );
      await provider.loadBookInfoFromSearchResult(
        SearchBook(
          bookUrl: book.bookUrl,
          tocUrl: book.tocUrl,
          origin: book.origin,
          name: book.name,
        ),
      );
      expect(provider.book?.origin, book.origin);
      expect(provider.isInBookshelf, isFalse);
      final result = await provider.addVerifiedBook(CancelToken());
      expect(result.status, VerifiedShelfStatus.failed);
      final stored = await books.getBookByUrl(book.bookUrl);
      expect(stored?.origin, 'https://other.example');
      expect(stored?.durChapterPos, 87);
      expect(engine.requested, isEmpty);
    },
  );

  test(
    'a shelf row written while validation runs keeps its progress and TOC',
    () async {
      provider.prepareBookForShelf(book);
      final pending = Completer<List<BookChapter>>();
      engine.directory = pending.future;
      final request = provider.addVerifiedBook(CancelToken());
      await engine.entered.future;
      await books.insertOrUpdateBook(book.copyWith(durChapterPos: 95));
      final saved = chapter.copyWith(title: 'Stored directory');
      await db.transaction((txn) => chapters.insertLocalChapters(txn, [saved]));
      pending.complete([chapter]);
      expect((await request).status, VerifiedShelfStatus.existing);
      expect(provider.book?.durChapterPos, 95);
      expect(
        (await chapters.getChaptersByBookUrl(book.bookUrl)).single.title,
        saved.title,
      );
    },
  );

  test(
    'online file and unimported local book require their dedicated flow',
    () async {
      for (final file in [
        book.copyWith(type: BookType.legacyFile),
        book.copyWith(origin: 'local'),
      ]) {
        await provider.applyChangedBook(file);
        expect(
          (await provider.addVerifiedBook(CancelToken())).status,
          VerifiedShelfStatus.file,
        );
        expect(await books.getBookByUrl(file.bookUrl), isNull);
      }
      expect(engine.requested, isEmpty);
    },
  );
}

Future<BookInfoProvider> _waitForDetail(WidgetTester tester) async {
  final details = find.byType(BookInfoPage);
  late BookInfoProvider info;
  await _waitFor(tester, () {
    final title = find.descendant(of: details, matching: find.byType(Scaffold));
    if (title.evaluate().isEmpty) return false;
    info = tester.element(title.first).read<BookInfoProvider>();
    return info.book != null && !info.isLoading && info.bookSource != null;
  });
  return info;
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
}

class _EditionEngine extends BookSourceEngine {
  _EditionEngine(this.firstOrigin);

  final String firstOrigin;

  @override
  Future<Book> getBookInfo(
    BookSource source,
    String bookUrl, {
    BookSourceRequestContext? requestContext,
  }) async => Book(bookUrl: bookUrl, origin: source.bookSourceUrl);

  @override
  Future<List<BookChapter>> getBookChapters(
    BookSource source,
    Book book, {
    bool allowFallback = true,
    BookSourceRequestContext? requestContext,
    int maxTocPages = 1000,
  }) async {
    final edition = source.bookSourceUrl == firstOrigin ? 'A' : 'B';
    return [
      BookChapter(
        bookUrl: book.bookUrl,
        url: '${book.bookUrl}/same-chapter',
        title: edition,
        variable: '$edition chapter variable',
        index: 0,
      ),
    ];
  }

  @override
  Future<String> getChapterContent(
    BookSource source,
    BookChapter chapter, {
    Book? book,
    String? nextChapterUrl,
    BookSourceRequestContext? requestContext,
  }) async =>
      '${chapter.title}|${book!.bookUrl}|${chapter.bookUrl}|${book.variable}|${chapter.variable}';
}

class _DirectorySource extends BookSourceService {
  _DirectorySource(super.repository);

  final entered = Completer<void>();
  final requested = <(String, String)>[];
  final detailByRoute = <String, Book>{};
  final detailStarted = Completer<void>();
  Future<Book?>? pendingDetails;
  int detailCalls = 0;
  Future<List<BookChapter>>? directory;
  Object? problem;

  @override
  Future<Book?> getBookInfo(
    BookSource source,
    String bookUrl, {
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    detailCalls++;
    if (!detailStarted.isCompleted) detailStarted.complete();
    if (pendingDetails != null) return await pendingDetails;
    return detailByRoute[bookUrl];
  }

  @override
  Future<List<BookChapter>> getChapterList(
    BookSource source,
    Book book, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) async {
    requested.add((source.bookSourceUrl, book.tocUrl));
    if (!entered.isCompleted) entered.complete();
    if (problem case final error?) throw error;
    return await directory ?? [];
  }

  @override
  Future<String?> getChapterContent(
    BookSource source,
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    Duration timeout = const Duration(seconds: 60),
    CancelToken? cancelToken,
  }) async =>
      throw StateError('Adding to the shelf must not request chapter text');
}
