import 'package:flutter_test/flutter_test.dart';
import 'dart:async';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_keyword.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/search_session.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/repositories/search_session_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/ui/widgets/empty_state_widget.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

@GenerateMocks([BookSourceService, BookSourceRepository])
import 'book_search_provider_state_reset_test.mocks.dart';

void main() {
  late MockBookSourceService mockBookSourceService;
  late MockBookSourceRepository mockBookSourceRepository;
  late BookSearchProvider provider;

  final searchableSource = BookSource(
    bookSourceUrl: 'https://source.example',
    bookSourceName: '测试书源',
    searchUrl: 'https://source.example/search?q={{key}}',
  );

  final searchResult = SearchBook(
    bookUrl: 'https://source.example/book/1',
    name: '测试书籍',
    author: '测试作者',
    origin: searchableSource.bookSourceUrl,
    originName: searchableSource.bookSourceName,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    mockBookSourceService = MockBookSourceService();
    mockBookSourceRepository = MockBookSourceRepository();

    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: _FakeBookRepository(),
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(),
    );
  });

  test('resetSearchViewState clears transient search state', () async {
    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => <BookSource>[searchableSource]);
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
    ).thenAnswer((_) async => <SearchBook>[searchResult]);

    await provider.searchBooksWithOptions(
      '测试',
      options: const BookSearchOptions.all(),
    );

    expect(provider.hasResults, isTrue);
    expect(provider.searchResults, hasLength(1));
    expect(provider.currentKeyword, '测试');
    expect(provider.totalSources, 1);
    expect(
      provider.sourceStatus,
      containsPair(searchableSource.bookSourceUrl, true),
    );

    provider.resetSearchViewState();

    expect(provider.hasResults, isFalse);
    expect(provider.searchResults, isEmpty);
    expect(provider.currentKeyword, isEmpty);
    expect(provider.isSearching, isFalse);
    expect(provider.isPaused, isFalse);
    expect(provider.error, isNull);
    expect(provider.totalSources, 0);
    expect(provider.completedSources, 0);
    expect(provider.sourceStatus, isEmpty);
    expect(provider.hasMoreSources, isFalse);
    expect(provider.sortType, SortType.defaultOrder);
    expect(provider.currentSearchOptions, const BookSearchOptions.all());
    expect(provider.currentSession, isNull);
  });

  test('resetSearchViewState can clear state without notifying listeners', () {
    var notificationCount = 0;
    provider.addListener(() {
      notificationCount++;
    });

    provider.resetSearchViewState(notify: false);

    expect(notificationCount, 0);
    expect(provider.hasResults, isFalse);
    expect(provider.isSearching, isFalse);
    expect(provider.currentKeyword, isEmpty);
  });

  test(
    'resetSearchViewState preserves resumable paused session by default',
    () async {
      final repository = SearchSessionRepository();
      await repository.initialize();

      final session = SearchSession(
        id: 'paused-session',
        keyword: '斗破苍穹',
        results: <SearchBook>[searchResult],
        status: SearchSessionStatus.paused,
        progress: 0.5,
        completedSourceCount: 1,
        totalSourceCount: 2,
        currentBatchStart: 1,
        createdAt: DateTime(2026, 3, 28),
        updatedAt: DateTime(2026, 3, 28),
        batchSize: 16,
        processedSourceUrls: <String>{searchableSource.bookSourceUrl},
      );

      await repository.saveSession(session);

      final loadedSession = await provider.loadResumableSession();
      expect(loadedSession?.id, session.id);
      expect(provider.isPaused, isTrue);
      expect(provider.currentSession?.id, session.id);

      provider.resetSearchViewState();

      expect(provider.isPaused, isFalse);
      expect(provider.hasResults, isFalse);
      expect(provider.currentKeyword, isEmpty);
      expect(provider.currentSession?.id, session.id);

      final resumedSession = await provider.loadResumableSession();
      expect(resumedSession?.id, session.id);
      expect(provider.isPaused, isTrue);
      expect(provider.currentSession?.id, session.id);
    },
  );

  test('stopSearch during active search emits no error state', () async {
    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => <BookSource>[searchableSource]);

    // Use a completer so we can control when the search completes
    final searchCompleter = Completer<List<SearchBook>>();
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
    ).thenAnswer((_) => searchCompleter.future);

    // Start search (don't await — it hangs on the completer)
    final searchFuture = provider.searchBooksWithOptions(
      '测试',
      options: const BookSearchOptions.all(),
    );

    // Let the provider enter the search loop
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // Stop while searching
    provider.stopSearch();

    // Release the hanging search
    searchCompleter.complete(<SearchBook>[searchResult]);

    // Wait for the search future to settle
    await searchFuture;

    // Verify no error state after stop
    expect(
      provider.error,
      isNull,
      reason: 'stopSearch must not set error state',
    );
    expect(
      provider.emptyStateType,
      isNot(equals(EmptyStateType.error)),
      reason: 'stopSearch must not set error empty-state type',
    );
    expect(provider.isSearching, isFalse);
  });

  test(
    'resetSearchViewState during active search emits no error state',
    () async {
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => <BookSource>[searchableSource]);

      final searchCompleter = Completer<List<SearchBook>>();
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
      ).thenAnswer((_) => searchCompleter.future);

      final searchFuture = provider.searchBooksWithOptions(
        '测试',
        options: const BookSearchOptions.all(),
      );

      await Future<void>.delayed(const Duration(milliseconds: 100));

      provider.resetSearchViewState();

      searchCompleter.complete(<SearchBook>[searchResult]);
      await searchFuture;

      expect(
        provider.error,
        isNull,
        reason: 'resetSearchViewState must not set error state',
      );
      expect(
        provider.emptyStateType,
        isNot(equals(EmptyStateType.error)),
        reason: 'resetSearchViewState must not set error empty-state type',
      );
      expect(provider.isSearching, isFalse);
    },
  );

  test(
    'closing the search while sources load does not retain the catalog',
    () async {
      final started = Completer<void>();
      final sources = Completer<List<BookSource>>();
      when(mockBookSourceRepository.getAllBookSources()).thenAnswer((_) {
        started.complete();
        return sources.future;
      });

      final search = provider.searchBooksWithOptions(
        '测试',
        options: const BookSearchOptions.all(),
      );
      await started.future;
      provider.resetSearchViewState();
      sources.complete([searchableSource]);
      await search;

      expect(provider.totalSearchableSources, 0);
      expect(provider.currentKeyword, isEmpty);
      expect(provider.getSearchStats().sourceCount, 0);
    },
  );

  test('pauseSearch during active search emits no error state', () async {
    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => <BookSource>[searchableSource]);

    final searchCompleter = Completer<List<SearchBook>>();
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
    ).thenAnswer((_) => searchCompleter.future);

    final searchFuture = provider.searchBooksWithOptions(
      '测试',
      options: const BookSearchOptions.all(),
    );

    await Future<void>.delayed(const Duration(milliseconds: 100));

    final pauseFuture = provider.pauseSearch();

    searchCompleter.complete(<SearchBook>[searchResult]);
    await pauseFuture;
    await searchFuture;

    expect(
      provider.error,
      isNull,
      reason: 'pauseSearch must not set error state',
    );
    expect(
      provider.emptyStateType,
      isNot(equals(EmptyStateType.error)),
      reason: 'pauseSearch must not set error empty-state type',
    );
    expect(provider.isSearching, isFalse);
    expect(provider.isPaused, isTrue);
  });

  test(
    'resume does not request another page after the source cap was reached',
    () async {
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => <BookSource>[searchableSource]);
      final repository = SearchSessionRepository();
      await repository.initialize();
      final now = DateTime(2026, 10, 20);
      final session = SearchSession(
        id: 'source-cap-already-reached',
        keyword: '测试',
        results: <SearchBook>[searchResult],
        status: SearchSessionStatus.paused,
        progress: 0,
        completedSourceCount: 0,
        totalSourceCount: 1,
        currentBatchStart: 0,
        createdAt: now,
        updatedAt: now,
        batchSize: 1,
        maxBooksPerSource: 1,
        sourceFingerprints: {
          searchableSource.bookSourceUrl: SearchCandidates.fingerprint(
            searchableSource,
          ),
        },
        processedSourceUrls: const <String>{},
        snapshotVersion: 2,
        sourceUrls: <String>[searchableSource.bookSourceUrl],
        waveSourceUrls: <String>[searchableSource.bookSourceUrl],
        sourceNextPages: <String, int>{searchableSource.bookSourceUrl: 2},
        sourcePageFingerprints: <String, String>{
          searchableSource.bookSourceUrl: 'page-one',
        },
        sourcePageFingerprintHistory: <String, Set<String>>{
          searchableSource.bookSourceUrl: <String>{'page-one'},
        },
        sourceResultCounts: <String, int>{searchableSource.bookSourceUrl: 1},
        options: const BookSearchOptions.all(),
        currentPage: 2,
      );
      await repository.saveSession(session);

      final loaded = await provider.loadResumableSession();
      expect(loaded?.id, session.id);

      await provider.resumeSearch();

      verifyNever(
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
      );
      expect(provider.hasMorePages, isFalse);
      expect(provider.resultsMayBeLimited, isTrue);
      expect(provider.isSearching, isFalse);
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
