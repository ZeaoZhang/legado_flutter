import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';

/// A BookSourceEngine that throws after a configurable delay.
class _ThrowingEngine extends BookSourceEngine {
  final Object _error;
  final Duration _delay;

  _ThrowingEngine(this._error, {Duration delay = Duration.zero})
    : _delay = delay;

  @override
  Future<List<SearchBook>> searchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
    CancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 5),
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    if (_delay > Duration.zero) {
      await Future<void>.delayed(_delay);
    }
    throw _error;
  }
}

/// A BookSourceEngine that throws DioException with cancel type.
class _CancellingEngine extends BookSourceEngine {
  _CancellingEngine();

  @override
  Future<List<SearchBook>> searchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
    CancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 5),
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    throw DioException(
      requestOptions: RequestOptions(path: ''),
      type: DioExceptionType.cancel,
      message: 'user stopped search',
    );
  }
}

/// A BookSourceEngine that returns results successfully.
class _SuccessEngine extends BookSourceEngine {
  @override
  Future<List<SearchBook>> searchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
    CancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 5),
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    return [
      SearchBook(
        name: 'Test Book',
        author: 'Test Author',
        bookUrl: 'https://example.com/book/1',
      ),
    ];
  }
}

class _CancellationAwareSearchEngine extends BookSourceEngine {
  final Completer<void> entered = Completer<void>();
  bool settledAfterCancellation = false;

  @override
  Future<List<SearchBook>> searchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
    CancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 30),
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    entered.complete();
    await cancelToken!.whenCancel;
    settledAfterCancellation = true;
    // Model a transport that races with cancellation and still produces a
    // result; the service must discard it after the timeout has fired.
    return <SearchBook>[
      SearchBook(
        name: '迟到结果',
        author: '测试作者',
        bookUrl: 'https://example.com/late',
      ),
    ];
  }
}

class _ChapterContentEngine extends BookSourceEngine {
  final Future<String> Function() _handler;

  _ChapterContentEngine(this._handler);

  @override
  Future<String> getChapterContent(
    BookSource source,
    BookChapter chapter, {
    Book? book,
    String? nextChapterUrl,
    BookSourceRequestContext? requestContext,
  }) {
    return _handler();
  }
}

BookSource _testSource({
  String name = '测试源',
  String url = 'https://test.example',
}) {
  return BookSource(
    bookSourceName: name,
    bookSourceUrl: url,
    searchUrl: 'https://test.example/search?q={{key}}',
  );
}

Book _testBook() {
  return Book(bookUrl: 'https://test.example/book/1');
}

BookChapter _testChapter() {
  return BookChapter(
    bookUrl: 'https://test.example/book/1',
    url: 'https://test.example/chapter/1',
    title: '第一章',
    index: 0,
  );
}

void main() {
  late StreamSubscription<BookSourceSearchFailure> failureSub;
  final capturedFailures = <BookSourceSearchFailure>[];

  setUp(() {
    capturedFailures.clear();
    failureSub = BookSourceService.searchFailures.listen(capturedFailures.add);
  });

  tearDown(() async {
    await failureSub.cancel();
  });

  group('search outcome classification', () {
    test('timeout cancels and settles source work before returning', () async {
      final engine = _CancellationAwareSearchEngine();
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: engine,
      );

      final resultsFuture = service.searchBook(
        _testSource(),
        '斗破苍穹',
        timeout: const Duration(milliseconds: 20),
        searchId: 'timeout-cleanup',
      );
      await engine.entered.future;
      final results = await resultsFuture;

      expect(results, isEmpty);
      expect(engine.settledAfterCancellation, isTrue);
      expect(capturedFailures, hasLength(1));
      expect(
        capturedFailures.single.type,
        BookSourceSearchOutcomeType.timedOut,
      );
    });

    test(
      'a cancelled search settling past its deadline emits no timeout',
      () async {
        final token = CancelToken();
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ThrowingEngine(
            StateError('late completion'),
            delay: const Duration(milliseconds: 55),
          ),
        );
        final result = service.searchBook(
          _testSource(),
          '测试',
          timeout: const Duration(milliseconds: 15),
          cancelToken: token,
        );
        token.cancel('reset search view state');
        expect(await result, isEmpty);
        expect(capturedFailures, isEmpty);
      },
    );

    test('user cancellation returns [] and emits no failure event', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _CancellingEngine(),
      );
      final source = _testSource();

      final results = await service.searchBook(
        source,
        '斗破苍穹',
        searchId: 'search-1',
      );

      expect(results, isEmpty);
      // Allow a short settle for any async emission
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(capturedFailures, isEmpty);
    });

    test(
      'DioException cancel with user stopped search message emits no failure',
      () async {
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ThrowingEngine(
            DioException(
              requestOptions: RequestOptions(path: ''),
              type: DioExceptionType.cancel,
              message: 'user stopped search',
            ),
          ),
        );
        final source = _testSource();

        final results = await service.searchBook(
          source,
          '斗破苍穹',
          searchId: 'search-2',
        );

        expect(results, isEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(capturedFailures, isEmpty);
      },
    );

    test(
      'DioException cancel with user paused search message emits no failure',
      () async {
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ThrowingEngine(
            DioException(
              requestOptions: RequestOptions(path: ''),
              type: DioExceptionType.cancel,
              message: 'user paused search',
            ),
          ),
        );
        final source = _testSource();

        final results = await service.searchBook(
          source,
          '斗破苍穹',
          searchId: 'search-3',
        );

        expect(results, isEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(capturedFailures, isEmpty);
      },
    );

    test(
      'DioException cancel with reset search view state emits no failure',
      () async {
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ThrowingEngine(
            DioException(
              requestOptions: RequestOptions(path: ''),
              type: DioExceptionType.cancel,
              message: 'reset search view state',
            ),
          ),
        );
        final source = _testSource();

        final results = await service.searchBook(
          source,
          '斗破苍穹',
          searchId: 'search-4',
        );

        expect(results, isEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(capturedFailures, isEmpty);
      },
    );

    test('source search timeout emits exactly one timedOut event', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ThrowingEngine(
          DioException(
            requestOptions: RequestOptions(path: ''),
            type: DioExceptionType.cancel,
            message: 'source search timeout',
          ),
        ),
      );
      final source = _testSource();

      final results = await service.searchBook(
        source,
        '斗破苍穹',
        searchId: 'search-5',
      );

      expect(results, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(capturedFailures.length, 1);
      expect(capturedFailures.first.type, BookSourceSearchOutcomeType.timedOut);
      expect(capturedFailures.first.sourceName, '测试源');
      expect(capturedFailures.first.searchId, 'search-5');
      expect(capturedFailures.first.elapsedMs, greaterThanOrEqualTo(0));
      expect(capturedFailures.first.traceId, isNotEmpty);
    });

    test(
      'WebViewUnavailableException emits exactly one webViewUnavailable event',
      () async {
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ThrowingEngine(
            const WebViewUnavailableException(
              'No implementation found for method loadUrl',
              stage: 'loadUrl',
              platform: 'macos',
            ),
          ),
        );
        final source = _testSource();

        final results = await service.searchBook(
          source,
          '斗破苍穹',
          searchId: 'search-6',
        );

        expect(results, isEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(capturedFailures.length, 1);
        expect(
          capturedFailures.first.type,
          BookSourceSearchOutcomeType.webViewUnavailable,
        );
        expect(capturedFailures.first.searchId, 'search-6');
        expect(capturedFailures.first.traceId, isNotEmpty);
        expect(capturedFailures.first.elapsedMs, greaterThanOrEqualTo(0));
      },
    );

    test('rule/config exception emits exactly one ruleInvalid event', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ThrowingEngine(
          BookSourceConfigException(
            message: '书源没有配置搜索地址',
            bookSourceName: '测试源',
            bookSourceUrl: 'https://test.example',
            fieldName: 'searchUrl',
          ),
        ),
      );
      final source = _testSource();

      final results = await service.searchBook(
        source,
        '斗破苍穹',
        searchId: 'search-7',
      );

      expect(results, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(capturedFailures.length, 1);
      expect(
        capturedFailures.first.type,
        BookSourceSearchOutcomeType.ruleInvalid,
      );
      expect(capturedFailures.first.searchId, 'search-7');
      expect(capturedFailures.first.traceId, isNotEmpty);
      expect(capturedFailures.first.elapsedMs, greaterThanOrEqualTo(0));
    });

    test('JS exception emits exactly one ruleInvalid event', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ThrowingEngine(
          BookSourceJsException(message: 'JS execution failed'),
        ),
      );
      final source = _testSource();

      final results = await service.searchBook(
        source,
        '斗破苍穹',
        searchId: 'search-8',
      );

      expect(results, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(capturedFailures.length, 1);
      expect(
        capturedFailures.first.type,
        BookSourceSearchOutcomeType.ruleInvalid,
      );
    });

    test('generic network exception emits exactly one failed event', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ThrowingEngine(
          DioException(
            requestOptions: RequestOptions(path: 'https://test.example'),
            type: DioExceptionType.connectionTimeout,
          ),
        ),
      );
      final source = _testSource();

      final results = await service.searchBook(
        source,
        '斗破苍穹',
        searchId: 'search-9',
      );

      expect(results, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(capturedFailures.length, 1);
      expect(capturedFailures.first.type, BookSourceSearchOutcomeType.failed);
      expect(capturedFailures.first.searchId, 'search-9');
      expect(capturedFailures.first.traceId, isNotEmpty);
      expect(capturedFailures.first.elapsedMs, greaterThanOrEqualTo(0));
    });

    test('successful search does not emit any failure event', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _SuccessEngine(),
      );
      final source = _testSource();

      final results = await service.searchBook(
        source,
        '斗破苍穹',
        searchId: 'search-10',
      );

      expect(results.length, 1);
      expect(results.first.name, 'Test Book');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(capturedFailures, isEmpty);
    });

    test(
      'NeedsLoginException rethrows and does not emit failure event',
      () async {
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ThrowingEngine(
            NeedsLoginException(
              message: '需要登录',
              bookSourceName: '测试源',
              bookSourceUrl: 'https://test.example',
              domain: 'test.example',
              cookieKey: 'token',
            ),
          ),
        );
        final source = _testSource();

        expect(
          () => service.searchBook(source, '斗破苍穹', searchId: 'search-11'),
          throwsA(isA<NeedsLoginException>()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(capturedFailures, isEmpty);
      },
    );

    test('failure event never contains plaintext keyword', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ThrowingEngine(
          BookSourceNetworkException(message: '网络错误'),
        ),
      );
      final source = _testSource();

      await service.searchBook(source, '斗破苍穹', searchId: 'search-12');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(capturedFailures.length, 1);
      final failure = capturedFailures.first;
      // The message must not contain the raw keyword
      expect(failure.message.contains('斗破苍穹'), isFalse);
      expect(failure.sourceUrl, 'https://test.example');
      expect(failure.sourceHost, 'test.example');
    });

    test('expected cancellation is suppressed by lower diagnostic loggers', () {
      final cancelError = DioException(
        requestOptions: RequestOptions(
          path: 'https://example.com/search?q=secret',
        ),
        type: DioExceptionType.cancel,
        message: 'reset search view state',
      );

      expect(HttpClient.shouldSuppressErrorLogForTesting(cancelError), isTrue);
      for (final reason in ['source search timeout', '书源验证超时']) {
        final deadline = CancelToken()..cancel(reason);
        expect(
          HttpClient.shouldSuppressErrorLogForTesting(deadline.cancelError!),
          isFalse,
        );
      }
    });
  });

  group('chapter content exception handling', () {
    test('returns chapter content on success', () async {
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ChapterContentEngine(() async => '正文内容'),
      );

      final content = await service.getChapterContent(
        _testSource(),
        _testBook(),
        _testChapter(),
      );

      expect(content, '正文内容');
    });

    test(
      'timeout throws BookSourceTimeoutException with source metadata',
      () async {
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ChapterContentEngine(
            () => Completer<String>().future,
          ),
        );
        final source = _testSource();

        expect(
          () => service.getChapterContent(
            source,
            _testBook(),
            _testChapter(),
            timeout: Duration.zero,
          ),
          throwsA(
            isA<BookSourceTimeoutException>()
                .having((e) => e.operation, 'operation', 'getChapterContent')
                .having((e) => e.timeout, 'timeout', Duration.zero)
                .having((e) => e.bookSourceName, 'bookSourceName', '测试源')
                .having(
                  (e) => e.bookSourceUrl,
                  'bookSourceUrl',
                  'https://test.example',
                ),
          ),
        );
      },
    );

    test('NeedsLoginException is preserved', () async {
      final exception = NeedsLoginException(
        message: '需要登录',
        bookSourceName: '测试源',
        bookSourceUrl: 'https://test.example',
        domain: 'test.example',
        cookieKey: 'token',
      );
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ChapterContentEngine(() => Future.error(exception)),
      );

      expect(
        () => service.getChapterContent(
          _testSource(),
          _testBook(),
          _testChapter(),
        ),
        throwsA(same(exception)),
      );
    });

    test('BookSourceException is preserved', () async {
      const exception = BookSourceParseException(message: '解析失败');
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: _ChapterContentEngine(() => Future.error(exception)),
      );

      expect(
        () => service.getChapterContent(
          _testSource(),
          _testBook(),
          _testChapter(),
        ),
        throwsA(same(exception)),
      );
    });

    test(
      'unknown exception is wrapped as BookSourceNetworkException',
      () async {
        final source = _testSource();
        final error = StateError('boom');
        final service = BookSourceService(
          BookSourceRepository(),
          bookSourceEngine: _ChapterContentEngine(() => Future.error(error)),
        );

        expect(
          () => service.getChapterContent(source, _testBook(), _testChapter()),
          throwsA(
            isA<BookSourceNetworkException>()
                .having((e) => e.cause, 'cause', same(error))
                .having((e) => e.bookSourceName, 'bookSourceName', '测试源')
                .having(
                  (e) => e.bookSourceUrl,
                  'bookSourceUrl',
                  'https://test.example',
                ),
          ),
        );
      },
    );
  });
}
