import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test_utils/test_environment.dart';

class _AllowLoopback extends io.HttpOverrides {}

// Exercise the real HTTP parser and evidence recorder, with a deterministic
// rule-context write like a JS put() while the response is being handled.
class _ChapterStateEngine extends BookSourceEngine {
  _ChapterStateEngine() : super(httpClient: HttpClient());

  @override
  Future<String> getChapterContent(
    BookSource source,
    BookChapter chapter, {
    Book? book,
    String? nextChapterUrl,
    BookSourceRequestContext? requestContext,
  }) {
    requestContext!.ruleContext.setVariable('lastChapter', '1');
    return super.getChapterContent(
      source,
      chapter,
      book: book,
      nextChapterUrl: nextChapterUrl,
      requestContext: requestContext,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'HTTP 200 trial, retry and adjacent preload reject error pages before caching',
    () async {
      final previous = io.HttpOverrides.current;
      io.HttpOverrides.global = _AllowLoopback();
      addTearDown(() => io.HttpOverrides.global = previous);
      final env = await TestEnvironment.setup();
      addTearDown(env.tearDown);
      final server = await io.HttpServer.bind(
        io.InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      final origin = 'http://${server.address.host}:${server.port}/s2';
      final requested = <String>[];
      var firstBody = '502 Bad Gateway';
      server.listen((request) async {
        requested.add(request.uri.path);
        final body = request.uri.path.endsWith('/1')
            ? firstBody
            : '502 Bad Gateway';
        request.response
          ..headers.contentType = io.ContentType(
            'text',
            'html',
            charset: 'utf-8',
          )
          ..write('<html><body><div class="body">$body</div></body></html>');
        await request.response.close();
      });
      final db = await openDatabase(
        inMemoryDatabasePath,
        singleInstance: false,
      );
      final storage = DatabaseService.instance;
      addTearDown(() async {
        await BookSourceService.pendingVariableSaves;
        await SourceEvidence.instance.flush();
        storage.clearTestDatabase();
        await db.close();
      });
      await storage.recreateSchemaForTest(db);
      await storage.setTestDatabase(db);
      final source = BookSource(
        bookSourceUrl: origin,
        bookSourceName: '本地海港02',
        enabledCookieJar: false,
        ruleContent: ContentRule(content: '.body@text'),
      );
      await BookSourceRepository(
        databaseService: storage,
      ).insertOrUpdateBookSource(source);
      final book = Book(
        bookUrl: '$origin/book/04',
        origin: origin,
        originName: source.bookSourceName,
        name: '海港04',
        totalChapterNum: 2,
      );
      final chapters = [
        for (var i = 0; i < 2; i++)
          BookChapter(
            bookUrl: book.bookUrl,
            url: '$origin/read/04/${i + 1}',
            title: '第${i + 1}章 小船',
            index: i,
          ),
      ];
      await ChapterRepository(
        databaseService: storage,
      ).insertOrUpdateChapters(chapters);
      final cache = ChapterCacheRepository(databaseService: storage);
      final reader = BookReadingService(
        chapterCacheService: ChapterCacheService(
          databaseService: storage,
          chapterCacheRepository: cache,
        ),
      );
      addTearDown(reader.finishPreloading);
      await expectLater(
        reader.openBook(book),
        throwsA(isA<BookSourceNetworkException>()),
      );
      await reader.finishPreloading();
      expect(reader.availabilityFailure, isA<ReaderConnectionFailure>());
      expect(reader.currentChapterHasBody, isFalse);
      expect(reader.currentChapterContent, isNull);
      expect(requested, ['/s2/read/04/1']);
      expect(await cache.findOnlineChapter(book, chapters.first), isNull);
      expect(
        await BookRepository(
          databaseService: storage,
        ).getBookByUrl(book.bookUrl),
        isNull,
      );

      firstBody = '请登录后阅读';
      await expectLater(
        reader.refreshCurrentChapter(),
        throwsA(
          isA<NeedsLoginException>().having(
            (e) => e.bookSourceUrl,
            'login source',
            origin,
          ),
        ),
      );
      firstBody = '本章暂无内容';
      await expectLater(
        reader.refreshCurrentChapter(),
        throwsA(isA<ChapterBodyUnavailable>()),
      );
      expect(reader.availabilityFailure, isA<ChapterBodyUnavailable>());
      expect(await cache.findOnlineChapter(book, chapters.first), isNull);

      firstBody = '屏幕显示“502 Bad Gateway”，小船靠岸了。';
      expect(await reader.refreshCurrentChapter(), contains('小船靠岸了'));
      await reader.finishPreloading();
      expect(requested.where((url) => url.endsWith('/2')), ['/s2/read/04/2']);
      expect(reader.chapters.last.isCached, isFalse);
      expect(await cache.findOnlineChapter(book, chapters.last), isNull);
      expect(
        await cache.readOnlineChapter(book, chapters.first),
        contains('小船靠岸了'),
      );
      expect(reader.currentChapterHasBody, isTrue);
      expect(reader.availabilityFailure, isNull);
    },
  );

  test('online directory and chapter responses produce stage evidence', () async {
    final previous = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowLoopback();
    addTearDown(() => io.HttpOverrides.global = previous);
    SharedPreferences.setMockInitialValues({});
    final evidence = SourceEvidence.instance;
    await evidence.load();
    addTearDown(evidence.flush);
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://${server.address.host}:${server.port}';
    server.listen((request) async {
      final body = switch (request.uri.path) {
        '/toc' =>
          '<a href="/login">First</a><a href="/gateway">Second</a>'
              '<a href="/unavailable">Third</a><a href="/body">Fourth</a>',
        '/gateway' => '<p id="content">502 Bad Gateway</p>',
        '/unavailable' => '<p id="content">503 Service Unavailable</p>',
        '/login' => '<p id="content">请登录后阅读</p>',
        '/body' =>
          '<p id="content">“Bad Gateway,” said the machine. It began to rain.</p>',
        _ => '<p>No chapters present.</p>',
      };
      request.response
        ..headers.contentType = io.ContentType('text', 'html', charset: 'utf-8')
        ..write('<html><body>$body</body></html>');
      await request.response.close();
    });
    final source = BookSource(
      bookSourceUrl: base,
      bookSourceName: 'Evidence source',
      enabledCookieJar: false,
      ruleToc: TocRule(
        chapterList: 'a',
        chapterName: 'text',
        chapterUrl: 'href',
      ),
      ruleContent: ContentRule(content: '@css:#content@text'),
    );
    final book = Book(
      bookUrl: '$base/book',
      tocUrl: '$base/toc',
      origin: base,
      originName: source.bookSourceName,
      name: 'Evidence book',
      author: 'Author',
    );
    final engine = BookSourceEngine(httpClient: HttpClient());
    final chapters = await engine.getBookChapters(source, book);
    expect(evidence.summary(source, bookUrl: book.bookUrl).state, '目录可开');

    final login = chapters.singleWhere(
      (chapter) => chapter.url.endsWith('/login'),
    );
    await engine.getChapterContent(source, login, book: book);
    expect(evidence.summary(source, bookUrl: book.bookUrl).state, '需登录');

    for (final (path, expected) in [
      ('/gateway', '502 Bad Gateway'),
      ('/unavailable', '503 Service Unavailable'),
    ]) {
      final chapter = chapters.singleWhere(
        (chapter) => chapter.url.endsWith(path),
      );
      expect(
        await engine.getChapterContent(source, chapter, book: book),
        '　　$expected', // 保留正文规则原有的段首缩进，只改变健康证据。
      );
      final summary = evidence.summary(source, bookUrl: book.bookUrl);
      expect(summary.state, '待检查', reason: expected);
      expect(summary.details, contains('正文网络错误'));
    }

    final readable = chapters.singleWhere(
      (chapter) => chapter.url.endsWith('/body'),
    );
    final db = await openDatabase(inMemoryDatabasePath);
    final storage = DatabaseService.instance;
    addTearDown(() async {
      storage.clearTestDatabase();
      await db.close();
    });
    await storage.recreateSchemaForTest(db);
    await storage.setTestDatabase(db);
    final repository = BookSourceRepository(databaseService: storage);
    await repository.insertOrUpdateBookSource(source);
    final service = BookSourceService(
      repository,
      bookSourceEngine: _ChapterStateEngine(),
    );
    expect(
      await service.getChapterContent(source, book, readable),
      contains('It began to rain.'),
    );
    await BookSourceService.pendingVariableSaves;
    final reloaded = (await repository.getBookSourceByUrl(base))!;
    expect(reloaded.variableStore, contains('lastChapter'));
    expect(evidence.summary(reloaded, bookUrl: book.bookUrl).rank, 3);
    expect(evidence.summary(source, bookUrl: book.bookUrl).label, '曾读通某章');
    expect(evidence.summary(source, bookUrl: '$base/other').rank, 0);
  });
}
