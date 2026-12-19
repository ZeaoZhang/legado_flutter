import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_controllers/search_controller.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/search/full_source_search_runner.dart';
import 'package:legado_ios/services/search/full_source_search_session_store.dart';

class _FakeBookRepository extends BookRepository {
  _FakeBookRepository() : super(databaseService: DatabaseService.instance);
}

class _FakeSearchRepository extends SearchRepository {
  _FakeSearchRepository() : super(databaseService: DatabaseService.instance);

  final recorded = <String>[];

  @override
  Future<void> recordSearch(String word) async {
    recorded.add(word);
  }
}

class _FakeBookSourceRepository extends BookSourceRepository {
  _FakeBookSourceRepository(this.sources)
    : super(databaseService: DatabaseService.instance);

  final List<BookSource> sources;

  @override
  Future<List<BookSource>> getEnabledSources({String? orderBy}) async {
    return sources.where((source) => source.enabled).toList();
  }

  @override
  Future<List<BookSource>> getSourcesByGroup(
    String? group, {
    String? orderBy,
  }) async {
    return sources.where((source) {
      return source.enabled && source.bookSourceGroup == group;
    }).toList();
  }

  @override
  Future<BookSource?> getBookSourceByUrl(String sourceUrl) async {
    for (final source in sources) {
      if (source.bookSourceUrl == sourceUrl) {
        return source;
      }
    }
    return null;
  }
}

class _FakeBookSourceService extends BookSourceService {
  _FakeBookSourceService() : super(BookSourceRepository());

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
    'online search starts async full-source session and exposes results',
    () async {
      final sources = <BookSource>[
        _source('源A', 'https://a.example'),
        _source('源B', 'https://b.example'),
        _source('无搜索源', 'https://empty.example', searchUrl: null),
        _source('禁用源', 'https://disabled.example', enabled: false),
      ];
      final searchRepository = _FakeSearchRepository();
      final controller = _controller(
        sources: sources,
        searchRepository: searchRepository,
      );

      final start = await controller.searchOnline(
        jsonEncode({'keyword': '斗破苍穹', 'maxConcurrent': 1}),
      );

      expect(start.isSuccess, isTrue);
      final startData = start.data!;
      expect(startData['sessionId'], isA<String>());
      expect(startData['status'], FullSourceSearchStatus.searching);
      expect(startData['totalSources'], 2);
      expect(startData['completedSources'], 0);
      expect(startData['resultCount'], 0);
      expect(searchRepository.recorded, ['斗破苍穹']);

      final sessionId = startData['sessionId'] as String;
      Map<String, dynamic> resultData = const <String, dynamic>{};
      for (var i = 0; i < 20; i++) {
        final response = await controller.getSearchResults({
          'sessionId': sessionId,
        });
        resultData = response.data!;
        if (resultData['status'] == FullSourceSearchStatus.completed) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(resultData['status'], FullSourceSearchStatus.completed);
      expect(resultData['completedSources'], 2);
      expect(resultData['totalSources'], 2);
      expect(resultData['resultCount'], 2);
      expect(resultData['results'], hasLength(2));
      final firstResult = (resultData['results'] as List).first as Map;
      expect(firstResult['bookUrl'], 'https://a.example/book');
      expect(firstResult['book_url'], 'https://a.example/book');
      expect(firstResult['originName'], '源A');
      expect(firstResult['origin_name'], '源A');
    },
  );

  test('results can fall back to latest keyword session', () async {
    final controller = _controller(
      sources: [_source('源A', 'https://a.example')],
    );

    await controller.searchOnline(jsonEncode({'keyword': '诡秘之主'}));
    Map<String, dynamic> resultData = const <String, dynamic>{};
    for (var i = 0; i < 20; i++) {
      final response = await controller.getSearchResults({'keyword': '诡秘之主'});
      resultData = response.data!;
      if (resultData['status'] == FullSourceSearchStatus.completed) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(resultData['keyword'], '诡秘之主');
    expect(resultData['completedSources'], 1);
  });

  test('online search rejects empty searchable source set', () async {
    final controller = _controller(
      sources: [_source('无搜索源', 'https://empty.example', searchUrl: null)],
    );

    expect(
      () => controller.searchOnline(jsonEncode({'keyword': '斗破苍穹'})),
      throwsA(isA<Exception>()),
    );
  });
}

SearchWebController _controller({
  required List<BookSource> sources,
  _FakeSearchRepository? searchRepository,
}) {
  final service = _FakeBookSourceService();
  return SearchWebController(
    databaseService: DatabaseService.instance,
    bookRepository: _FakeBookRepository(),
    searchRepository: searchRepository ?? _FakeSearchRepository(),
    sourceRepository: _FakeBookSourceRepository(sources),
    searchSessionStore: FullSourceSearchSessionStore(
      runner: FullSourceSearchRunner(bookSourceService: service),
    ),
  );
}

BookSource _source(
  String name,
  String url, {
  bool enabled = true,
  String? searchUrl = 'https://example.com/search?q={{key}}',
}) {
  return BookSource(
    bookSourceUrl: url,
    bookSourceName: name,
    enabled: enabled,
    searchUrl: searchUrl,
  );
}
