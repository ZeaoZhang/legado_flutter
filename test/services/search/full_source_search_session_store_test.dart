import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/full_source_search_runner.dart';
import 'package:legado_ios/services/search/full_source_search_session_store.dart';

class _FakeBookSourceService extends BookSourceService {
  _FakeBookSourceService({required this.delay}) : super(BookSourceRepository());

  final Duration delay;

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
    await Future<void>.delayed(delay);
    if (cancelToken?.isCancelled == true) {
      return const <SearchBook>[];
    }
    return [
      SearchBook.create(
        bookUrl: '${source.bookSourceUrl}/book',
        name: name,
        author: '作者',
        originName: source.bookSourceName,
        origin: source.bookSourceUrl,
      ),
    ];
  }
}

void main() {
  test(
    'store keeps async session progress addressable by id and keyword',
    () async {
      final store = FullSourceSearchSessionStore(
        runner: FullSourceSearchRunner(
          bookSourceService: _FakeBookSourceService(
            delay: const Duration(milliseconds: 10),
          ),
        ),
      );

      final started = store.start(
        keyword: '斗破苍穹',
        sources: [_source('源A'), _source('源B')],
        maxConcurrent: 1,
        timeout: const Duration(seconds: 1),
      );

      expect(started.status, FullSourceSearchStatus.searching);
      expect(store.get(started.sessionId), isNotNull);
      expect(store.getLatestByKeyword('斗破苍穹')?.sessionId, started.sessionId);

      FullSourceSearchSnapshot? completed;
      for (var i = 0; i < 20; i++) {
        completed = store.get(started.sessionId);
        if (completed?.status == FullSourceSearchStatus.completed) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(completed, isNotNull);
      expect(completed!.status, FullSourceSearchStatus.completed);
      expect(completed.completedSources, completed.totalSources);
      expect(completed.resultCount, 2);
    },
  );

  test('store cancels a running session without losing the snapshot', () async {
    final store = FullSourceSearchSessionStore(
      runner: FullSourceSearchRunner(
        bookSourceService: _FakeBookSourceService(
          delay: const Duration(milliseconds: 50),
        ),
      ),
    );

    final started = store.start(
      keyword: '诡秘之主',
      sources: [_source('源A'), _source('源B')],
      maxConcurrent: 1,
      timeout: const Duration(seconds: 1),
    );

    expect(store.cancel(started.sessionId), isTrue);

    FullSourceSearchSnapshot? cancelled;
    for (var i = 0; i < 20; i++) {
      cancelled = store.get(started.sessionId);
      if (cancelled?.status == FullSourceSearchStatus.cancelled) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(cancelled, isNotNull);
    expect(cancelled!.status, FullSourceSearchStatus.cancelled);
    expect(store.get(started.sessionId), isNotNull);
  });
}

BookSource _source(String name) {
  return BookSource(
    bookSourceUrl: 'https://$name.example',
    bookSourceName: name,
    searchUrl: 'https://$name.example/search?q={{key}}',
  );
}
