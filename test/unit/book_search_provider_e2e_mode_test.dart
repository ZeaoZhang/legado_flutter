import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_keyword.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'book_search_provider_batched_search_test.mocks.dart';

const bool _isE2eMode = bool.fromEnvironment(
  'LEGADO_E2E_MODE',
  defaultValue: false,
);
const bool _disableBatchPauseForE2e = bool.fromEnvironment(
  'LEGADO_E2E_DISABLE_BATCH_PAUSE',
  defaultValue: false,
);

void main() {
  if (!_isE2eMode) {
    return;
  }

  late MockBookSourceService mockBookSourceService;
  late MockBookSourceRepository mockBookSourceRepository;
  late BookSearchProvider provider;
  late List<BookSource> searchableSources;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    mockBookSourceService = MockBookSourceService();
    mockBookSourceRepository = MockBookSourceRepository();

    searchableSources = List<BookSource>.generate(3, (int index) {
      final int id = index + 1;
      return BookSource(
        bookSourceUrl: 'https://source$id.example',
        bookSourceName: '测试书源$id',
        searchUrl: 'https://source$id.example/search?q={{key}}',
      );
    });

    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: _FakeBookRepository(),
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(
        searchBatchSize: 1,
        maxSearchConcurrent: 1,
        searchResultBatchSize: 1,
      ),
    );
  });

  test(
    'E2E mode keeps normal batch pause unless explicitly disabled',
    () async {
      if (_disableBatchPauseForE2e) {
        return;
      }

      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources);

      when(
        mockBookSourceService.searchBook(
          any,
          any,
          author: anyNamed('author'),
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
          maxResults: anyNamed('maxResults'),
          page: anyNamed('page'),
          searchId: anyNamed('searchId'),
        ),
      ).thenAnswer((Invocation invocation) async {
        final BookSource source =
            invocation.positionalArguments[0] as BookSource;
        return <SearchBook>[
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book',
            name: '真实历史默认游戏 ${source.bookSourceName}',
            author: '测试作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      });

      await provider.searchBooksWithOptions(
        '真实历史默认游戏',
        options: const BookSearchOptions.all(),
      );

      expect(provider.isSearching, isFalse);
      expect(provider.hasMoreSources, isTrue);
      expect(provider.completedSources, 1);
      expect(provider.totalSources, searchableSources.length);
      expect(provider.searchResults, hasLength(1));
    },
  );

  test(
    'E2E full sweep is opt-in through LEGADO_E2E_DISABLE_BATCH_PAUSE',
    () async {
      if (!_disableBatchPauseForE2e) {
        return;
      }

      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources);

      when(
        mockBookSourceService.searchBook(
          any,
          any,
          author: anyNamed('author'),
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
          maxResults: anyNamed('maxResults'),
          page: anyNamed('page'),
          searchId: anyNamed('searchId'),
        ),
      ).thenAnswer((Invocation invocation) async {
        final BookSource source =
            invocation.positionalArguments[0] as BookSource;
        return <SearchBook>[
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book',
            name: '真实历史默认游戏 ${source.bookSourceName}',
            author: '测试作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      });

      await provider.searchBooksWithOptions(
        '真实历史默认游戏',
        options: const BookSearchOptions.all(),
      );

      expect(provider.isSearching, isFalse);
      expect(provider.hasMoreSources, isFalse);
      expect(provider.completedSources, searchableSources.length);
      expect(provider.totalSources, searchableSources.length);
      expect(provider.searchResults, hasLength(searchableSources.length));
    },
  );
}

class _FakeBookRepository extends Fake implements BookRepository {
  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async => [];

  @override
  Future<List<Book>> searchBooks(String keyword, {int? limit}) async => [];
}

class _FakeSearchRepository extends Fake implements SearchRepository {
  @override
  Future<void> recordSearch(String word) async {}

  @override
  Future<int> deleteKeyword(String word) async => 0;

  @override
  Future<int> clearOldKeywords({int days = 30}) async => 0;

  @override
  Future<List<SearchKeyword>> getHotKeywords({
    int limit = 10,
    int minUsage = 3,
  }) async => [];
}
