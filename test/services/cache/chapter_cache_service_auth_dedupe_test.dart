import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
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
    final bookContentApi = _BlockingAuthBookContentApi(
      bookSourceRepository,
      authException,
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
      propagateAuthException: true,
    );
    final manualExpectation = expectLater(manual, throwsA(same(authException)));

    bookContentApi.release.complete();

    expect(await preload, isFalse);
    await manualExpectation;
    expect(bookContentApi.callCount, 1);
  });
}

class _BlockingAuthBookContentApi extends BookContentApi {
  _BlockingAuthBookContentApi(
    BookSourceRepository bookSourceRepository,
    this.authException,
  ) : super(
        bookSourceRepository: bookSourceRepository,
        bookSourceService: BookSourceService(bookSourceRepository),
      );

  final NeedsLoginException authException;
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
    throw authException;
  }
}
