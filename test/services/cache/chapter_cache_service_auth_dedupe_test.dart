import 'dart:async';

import 'package:dio/dio.dart' show CancelToken, DioException;
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';

import '../../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment environment;

  setUp(() async {
    environment = await TestEnvironment.setup();
  });

  tearDown(() async {
    await environment.tearDown();
  });

  test('manual cache preserves auth error from an in-flight preload', () async {
    final bookSourceRepository = BookSourceRepository();
    final authException = NeedsLoginException(
      bookSourceName: '测试书源',
      bookSourceUrl: 'https://source.example',
      domain: 'source.example',
      cookieKey: 'session',
      message: '需要登录',
    );
    final bookContentApi = _BlockingBookContentApi(
      bookSourceRepository,
      authException: authException,
    );
    final service = ChapterCacheService(bookContentApi: bookContentApi);
    final book = Book(
      bookUrl: 'https://book.example/1',
      origin: 'https://source.example',
      name: '并发鉴权测试',
    );
    final chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: 'https://book.example/1/chapter/1',
      title: '第一章',
      index: 0,
    );

    final preload = service.cacheChapter(book, chapter);
    await bookContentApi.started.future;

    final manual = service.cacheChapter(
      book,
      chapter,
      forceRefresh: true,
      propagateAuthException: true,
    );
    final manualExpectation = expectLater(manual, throwsA(same(authException)));

    bookContentApi.release.complete();

    expect(await preload, isFalse);
    await manualExpectation;
    expect(bookContentApi.callCount, 1);
  });

  for (final refreshFails in [false, true]) {
    test(
      'refreshes bypass a pending disk hit (failure: $refreshFails)',
      () async {
        const cachedBody = '之前缓存的正文';
        const freshBody = '新下载的正文';
        final book = Book(
          bookUrl: 'https://book.example/refresh-race',
          origin: 'https://source.example',
          name: '并发刷新测试',
        );
        final chapter = BookChapter(
          bookUrl: book.bookUrl,
          url: '${book.bookUrl}/1',
          title: '第一章',
          index: 0,
        );
        final failure = NeedsLoginException.loginPage(
          bookSourceName: '测试书源',
          bookSourceUrl: book.origin,
        );
        final cache = _PausedCacheRead();
        await cache.writeOnlineChapter(book, chapter, cachedBody);
        final api = _BlockingBookContentApi(
          BookSourceRepository(),
          authException: refreshFails ? failure : null,
          body: freshBody,
        );
        final service = ChapterCacheService(
          chapterCacheRepository: cache,
          bookContentApi: api,
        );

        final preload = service.getChapterContent(book, chapter);
        await cache.readStarted.future;
        final cancelledToken = CancelToken();
        final cancelled = service.getChapterContent(
          book,
          chapter,
          useCache: false,
          cancelToken: cancelledToken,
        );
        final cancelledExpectation = expectLater(
          cancelled,
          throwsA(
            isA<DioException>().having(CancelToken.isCancel, 'cancelled', true),
          ),
        );
        final refresh = service.getChapterContent(
          book,
          chapter,
          useCache: false,
          propagateAuthException: true,
        );
        final refreshExpectation = refreshFails
            ? expectLater(refresh, throwsA(same(failure)))
            : expectLater(refresh, completion(freshBody));
        final concurrentRefresh = service.getChapterContent(
          book,
          chapter,
          useCache: false,
        );

        cancelledToken.cancel();
        await cancelledExpectation;
        cache.releaseRead.complete();
        expect(await preload, cachedBody);
        api.release.complete();

        await refreshExpectation;
        expect(await concurrentRefresh, refreshFails ? isNull : freshBody);
        expect(api.callCount, 1);
        expect(
          await cache.readOnlineChapter(book, chapter),
          refreshFails ? cachedBody : freshBody,
        );
      },
    );
  }
}

class _PausedCacheRead extends ChapterCacheRepository {
  final readStarted = Completer<void>();
  final releaseRead = Completer<void>();

  @override
  Future<String?> readOnlineChapter(Book book, BookChapter chapter) async {
    if (!readStarted.isCompleted) {
      readStarted.complete();
      await releaseRead.future;
    }
    return super.readOnlineChapter(book, chapter);
  }
}

class _BlockingBookContentApi extends BookContentApi {
  _BlockingBookContentApi(
    BookSourceRepository bookSourceRepository, {
    this.authException,
    this.body,
  }) : super(
         bookSourceRepository: bookSourceRepository,
         bookSourceService: BookSourceService(bookSourceRepository),
       );

  final NeedsLoginException? authException;
  final String? body;
  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();
  int callCount = 0;

  @override
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    CancelToken? cancelToken,
  }) async {
    callCount++;
    if (!started.isCompleted) {
      started.complete();
    }
    await release.future;
    if (authException case final error?) throw error;
    return body;
  }
}
