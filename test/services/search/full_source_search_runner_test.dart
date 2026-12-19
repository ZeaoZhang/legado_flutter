import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/full_source_search_runner.dart';

class _FakeBookSourceService extends BookSourceService {
  _FakeBookSourceService({
    required this.responses,
    this.errors = const <String, Object>{},
    this.delays = const <String, Duration>{},
    this.onSearchStarted,
    this.onSearchFinished,
    this.onSearchInvoked,
  }) : super(BookSourceRepository());

  final Map<String, List<SearchBook>> responses;
  final Map<String, Object> errors;
  final Map<String, Duration> delays;
  final void Function(BookSource source)? onSearchStarted;
  final void Function(BookSource source)? onSearchFinished;
  final void Function(
    BookSource source,
    CancelToken? cancelToken,
    String? searchId,
  )?
  onSearchInvoked;

  @override
  Future<List<SearchBook>> searchBook(
    BookSource source,
    String name, {
    String? author,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
    int maxResults = 0,
    int page = 1,
    String? searchId,
  }) async {
    onSearchInvoked?.call(source, cancelToken, searchId);
    onSearchStarted?.call(source);
    try {
      final delay = delays[source.bookSourceName] ?? Duration.zero;
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      final error = errors[source.bookSourceName];
      if (error != null) {
        throw error;
      }
      return responses[source.bookSourceName] ?? const <SearchBook>[];
    } finally {
      onSearchFinished?.call(source);
    }
  }
}

void main() {
  test(
    'runner completes every source and records per-source failures',
    () async {
      final sources = <BookSource>[
        _source('源A'),
        _source('源B'),
        _source('源C'),
        _source('源D'),
      ];
      final service = _FakeBookSourceService(
        responses: {
          '源A': [
            SearchBook.create(
              bookUrl: 'https://source-a.example/book',
              name: '斗破苍穹',
              author: '天蚕土豆',
              originName: '源A',
              origin: 'https://source-a.example',
            ),
          ],
          '源B': const <SearchBook>[],
        },
        errors: {
          '源C': StateError('JSON Parse error: Unexpected EOF'),
          '源D': NeedsLoginException(
            bookSourceName: '源D',
            bookSourceUrl: 'https://source-d.example',
            domain: 'source-d.example',
            cookieKey: 'sid',
            message: 'missing sid',
          ),
        },
      );
      final runner = FullSourceSearchRunner(bookSourceService: service);
      final snapshots = <FullSourceSearchSnapshot>[];

      final result = await runner.run(
        sessionId: 'test-session',
        keyword: '斗破苍穹',
        sources: sources,
        maxConcurrent: 2,
        timeout: const Duration(seconds: 1),
        onUpdate: snapshots.add,
      );

      expect(result.status, FullSourceSearchStatus.completed);
      expect(result.totalSources, sources.length);
      expect(result.completedSources, sources.length);
      expect(result.resultCount, 1);
      expect(result.errorCount, 2);
      expect(result.errors.map((e) => e.sourceName), containsAll(['源C', '源D']));
      expect(
        snapshots.map((snapshot) => snapshot.completedSources),
        contains(sources.length),
      );
    },
  );

  test('runner reports cancellation without throwing', () async {
    final sources = <BookSource>[_source('源A'), _source('源B')];
    final token = CancelToken();
    final service = _FakeBookSourceService(
      responses: {'源A': const <SearchBook>[], '源B': const <SearchBook>[]},
      delays: {'源A': const Duration(milliseconds: 20)},
    );
    final runner = FullSourceSearchRunner(bookSourceService: service);

    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 5)).then((_) {
        token.cancel('test cancel');
      }),
    );

    final result = await runner.run(
      sessionId: 'cancel-session',
      keyword: '斗破苍穹',
      sources: sources,
      maxConcurrent: 1,
      timeout: const Duration(seconds: 1),
      cancelToken: token,
    );

    expect(result.status, FullSourceSearchStatus.cancelled);
    expect(result.completedSources, lessThanOrEqualTo(result.totalSources));
  });

  test(
    'runner keeps session alive when one source cancels its own token',
    () async {
      final sessionToken = CancelToken();
      final sources = <BookSource>[_source('慢源'), _source('源B')];
      final service = _FakeBookSourceService(
        responses: {
          '慢源': const <SearchBook>[],
          '源B': [
            SearchBook.create(
              bookUrl: 'https://source-b.example/book',
              name: '斗破苍穹',
              author: '天蚕土豆',
              originName: '源B',
              origin: 'https://source-b.example',
            ),
          ],
        },
        onSearchInvoked: (source, sourceToken, _) {
          if (source.bookSourceName == '慢源') {
            sourceToken?.cancel('source timeout');
          }
        },
      );
      final runner = FullSourceSearchRunner(bookSourceService: service);

      final result = await runner.run(
        sessionId: 'source-cancel-session',
        keyword: '斗破苍穹',
        sources: sources,
        maxConcurrent: 1,
        timeout: const Duration(seconds: 1),
        cancelToken: sessionToken,
      );

      expect(sessionToken.isCancelled, isFalse);
      expect(result.status, FullSourceSearchStatus.completed);
      expect(result.completedSources, sources.length);
      expect(result.resultCount, 1);
    },
  );

  test('runner limits JavaScript-heavy sources to one active search', () async {
    var activeJsHeavySources = 0;
    var sawOverlappingJsHeavySources = false;
    final sources = <BookSource>[
      _source('JS源A', searchUrl: '@js: java.ajax("https://a.example")'),
      _source('JS源B', searchUrl: '@js: java.ajax("https://b.example")'),
      _source('普通源', searchUrl: 'https://plain.example/search?q={{key}}'),
    ];
    final service = _FakeBookSourceService(
      responses: const <String, List<SearchBook>>{},
      delays: {
        'JS源A': const Duration(milliseconds: 30),
        'JS源B': const Duration(milliseconds: 30),
        '普通源': const Duration(milliseconds: 30),
      },
      onSearchStarted: (source) {
        if (source.bookSourceName.startsWith('JS')) {
          activeJsHeavySources++;
          if (activeJsHeavySources > 1) {
            sawOverlappingJsHeavySources = true;
          }
        }
      },
      onSearchFinished: (source) {
        if (source.bookSourceName.startsWith('JS')) {
          activeJsHeavySources--;
        }
      },
    );
    final runner = FullSourceSearchRunner(bookSourceService: service);

    final result = await runner.run(
      sessionId: 'js-heavy-session',
      keyword: '斗破苍穹',
      sources: sources,
      maxConcurrent: 3,
      timeout: const Duration(seconds: 1),
    );

    expect(result.status, FullSourceSearchStatus.completed);
    expect(result.completedSources, sources.length);
    expect(sawOverlappingJsHeavySources, isFalse);
  });

  test(
    'runner ignores global failure events from another same-keyword session',
    () async {
      final source = _source('源A');
      final service = _FakeBookSourceService(
        responses: const <String, List<SearchBook>>{},
        delays: {'源A': const Duration(milliseconds: 20)},
      );
      final runner = FullSourceSearchRunner(bookSourceService: service);

      final searchFuture = runner.run(
        sessionId: 'owned-session',
        keyword: '斗破苍穹',
        sources: [source],
        maxConcurrent: 1,
        timeout: const Duration(seconds: 1),
      );

      BookSourceService.reportSearchFailureForTesting(
        BookSourceSearchFailure(
          traceId: 'trace-other',
          searchId: 'other-session',
          sourceName: source.bookSourceName,
          sourceUrl: source.bookSourceUrl,
          sourceHost: 'source-65.example',
          type: BookSourceSearchOutcomeType.ruleInvalid,
          errorType: 'StateError',
          message: 'other session failure',
          elapsedMs: 0,
          timestamp: DateTime.now(),
        ),
      );

      final result = await searchFuture;

      expect(result.status, FullSourceSearchStatus.completed);
      expect(result.completedSources, 1);
      expect(result.errorCount, 0);
    },
  );
}

BookSource _source(String name, {String? searchUrl}) {
  final code = name.codeUnits.last;
  return BookSource(
    bookSourceUrl: 'https://source-$code.example',
    bookSourceName: name,
    searchUrl: searchUrl ?? 'https://source-$code.example/search?q={{key}}',
  );
}
