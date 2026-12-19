import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_keyword.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/ui/widgets/empty_state_widget.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

@GenerateMocks([BookSourceService, BookSourceRepository])
import 'book_search_provider_batched_search_test.mocks.dart';

void main() {
  late MockBookSourceService mockBookSourceService;
  late MockBookSourceRepository mockBookSourceRepository;
  late BookSearchProvider provider;
  late List<BookSource> searchableSources;
  late _FakeBookRepository bookRepository;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    mockBookSourceService = MockBookSourceService();
    mockBookSourceRepository = MockBookSourceRepository();

    searchableSources = List<BookSource>.generate(3, (index) {
      final id = index + 1;
      return BookSource(
        bookSourceUrl: 'https://source$id.example',
        bookSourceName: '测试书源$id',
        searchUrl: 'https://source$id.example/search?q={{key}}',
      );
    });

    bookRepository = _FakeBookRepository();
    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: bookRepository,
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(
        searchBatchSize: 1,
        maxSearchConcurrent: 1,
        searchResultBatchSize: 1,
      ),
    );
  });

  test(
    'zero candidates tell missing, disabled, misconfigured and excluded sources apart',
    () {
      final source = searchableSources.first;
      String reason(
        List<BookSource> sources, [
        BookSearchOptions options = const BookSearchOptions.all(),
      ]) => SearchCandidates.select(sources, options).title;
      expect(reason([]), contains('还没有添加'));
      expect(reason([source.copyWith(enabled: false)]), contains('全部停用'));
      expect(reason([source.copyWith(searchUrl: ' ')]), contains('搜索地址'));
      expect(
        reason([source], const BookSearchOptions.group('empty')),
        contains('范围已空'),
      );
      expect(
        reason([
          source,
        ], const BookSearchOptions.all(type: BookSourceType.audio)),
        contains('类型'),
      );
      expect(
        reason([source], const BookSearchOptions.singleSource('missing')),
        contains('不存在'),
      );
      expect(
        SearchCandidates.select([
          source.copyWith(enabled: false),
        ], BookSearchOptions.singleSource(source.bookSourceUrl)).count,
        1,
      );
    },
  );

  test(
    'a group union grows on fresh import, not a URL list; cancellation never dispatches',
    () async {
      final first = searchableSources.first.copyWith(bookSourceGroup: 'A');
      final second = searchableSources[1].copyWith(bookSourceGroup: ' b , A');
      final all = [first, second, first, searchableSources.last];
      final explicit = [first.bookSourceUrl];
      expect(
        SearchCandidates.select(
          all,
          BookSearchOptions.customList(explicit),
        ).urls,
        {first.bookSourceUrl},
      );
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => all);
      final dispatched = <String>[];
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
      ).thenAnswer((call) async {
        dispatched.add(
          (call.positionalArguments.first as BookSource).bookSourceUrl,
        );
        return [];
      });
      await provider.searchBooksWithOptions(
        '原词',
        options: const BookSearchOptions.all(),
        confirm: (snapshot) async {
          expect(snapshot.count, 3);
          return false;
        },
      );
      expect(dispatched, isEmpty);
      await provider.searchBooksWithOptions(
        '原词',
        options: BookSearchOptions.customList(
          explicit,
          groupNames: const ['A', 'b'],
        ),
      );
      expect(dispatched, [first.bookSourceUrl, second.bookSourceUrl]);
      expect(provider.totalSources, dispatched.length);
    },
  );

  test(
    'static search destinations use request host, not ID or private parameters',
    () {
      final source = searchableSources.first;
      String display(String raw) =>
          SearchCandidates.destination(source.copyWith(searchUrl: raw));
      expect(
        display(
          'https://user:pass@api.example:8080/find?q={{key}},{"method":"POST"}',
        ),
        'https://api.example:8080',
      );
      expect(display('//other.example/search'), 'https://other.example');
      expect(display('/books?q={{key}}'), source.bookSourceUrl);
      expect(display('@js:source.getVariable()'), contains('动态地址'));
      expect(display('https://{{host}}/search'), contains('动态地址'));
      expect(
        display('https://api.example/search?q={{java.encodeURI(key)}}'),
        contains('动态脚本'),
      );
    },
  );

  test(
    'import dispatches the approved snapshot without a second selection; stale waves are retired',
    () async {
      final visible = List.of(searchableSources);
      final requested = <String>[];
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => visible);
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
      ).thenAnswer((call) async {
        final source = call.positionalArguments.first as BookSource;
        requested.add(source.bookSourceUrl);
        return [
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/title',
            name: '目标',
            author: source.bookSourceName,
          ),
        ];
      });
      const options = BookSearchOptions.all();
      final shown = SearchCandidates.select(visible, options);
      await provider.searchBooksWithOptions(
        '目标',
        options: options,
        imported: shown,
        confirm: (candidates) async => identical(shown, candidates),
      );
      verifyNever(mockBookSourceRepository.getAllBookSources());
      expect(provider.totalSources, 3);
      provider.keepResultOrder();
      final firstRow = provider.searchResults.single;
      visible[1] = visible[1].copyWith(
        searchUrl: 'https://unexpected.example/search',
      );
      await provider.loadMoreSources();
      expect(provider.hasMoreSources, isFalse);
      expect(provider.searchResults.first.bookUrl, firstRow.bookUrl);
      expect(requested, [
        searchableSources.first.bookSourceUrl,
        searchableSources.last.bookSourceUrl,
      ]);
      expect(provider.hasMorePages, isTrue);
      visible.removeLast();
      visible[0] = visible[0].copyWith(enabled: false);
      await provider.searchMore();
      expect(provider.hasMorePages, isFalse);
      expect(provider.sessionNotice, contains('变化'));
      expect(requested.length, 2);
      expect(provider.searchResults.first.bookUrl, firstRow.bookUrl);
    },
  );

  test(
    'resuming drops a deleted source page cursor and never adds new group members',
    () async {
      final started = Completer<void>();
      final late = Completer<List<SearchBook>>();
      final calls = <String>[];
      final visible = [
        for (final source in searchableSources.take(2))
          source.copyWith(bookSourceGroup: 'A'),
      ];
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => visible);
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
      ).thenAnswer((call) async {
        final source = call.positionalArguments.first as BookSource;
        calls.add(source.bookSourceUrl);
        if (calls.length == 2) {
          started.complete();
          return late.future;
        }
        return calls.length == 1
            ? [SearchBook(bookUrl: 'book', name: '目标')]
            : [];
      });
      await provider.searchBooksWithOptions(
        '目标',
        options: const BookSearchOptions.group('A'),
      );
      final wave = provider.loadMoreSources();
      await started.future;
      final pause = provider.pauseSearch();
      late.complete([]);
      await Future.wait([wave, pause]);
      visible.removeAt(0);
      visible.add(searchableSources.last.copyWith(bookSourceGroup: 'A'));
      await provider.resumeSearch();
      expect(provider.hasMorePages, isFalse);
      expect(provider.hasMoreSources, isFalse);
      expect(calls, [
        searchableSources.first.bookSourceUrl,
        visible.first.bookSourceUrl,
        visible.first.bookSourceUrl,
      ]);
      expect(provider.searchResults.single.bookUrl, 'book');
    },
  );

  test(
    'exact title precedes readable fuzzy match; missing creators never coalesce',
    () async {
      final source = searchableSources.first;
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => [source]);
      final entries = [
        for (final (url, name, author) in [
          ('a', '月', 'A'),
          ('b', '月', 'B'),
          ('c', '月色', 'C'),
          ('d', '月色', ''),
          ('e', '月色', ''),
        ])
          SearchBook(bookUrl: url, name: name, author: author),
      ];
      await SourceEvidence.instance.load();
      for (final id in ['b', 'c']) {
        SourceEvidence.instance.recordContent(source, id, 'chapter');
      }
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
      ).thenAnswer((_) async => entries);
      await provider.searchBooks('月');
      expect(provider.searchResults.map((e) => e.bookUrl), [
        'b',
        'a',
        'c',
        'd',
        'e',
      ]);
    },
  );

  test(
    'pause retries only interrupted work; stopping between waves discards remaining sources',
    () async {
      final started = Completer<void>();
      final late = Completer<List<SearchBook>>();
      final calls = <String>[];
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
      ).thenAnswer((call) async {
        final source = call.positionalArguments.first as BookSource;
        calls.add(source.bookSourceUrl);
        if (calls.length == 2) {
          started.complete();
          return late.future;
        }
        return [
          SearchBook(bookUrl: source.bookSourceUrl, name: '暂停', author: '作者'),
        ];
      });
      await provider.searchBooks('暂停');
      final loading = provider.loadMoreSources();
      await started.future;
      final paused = provider.pauseSearch();
      late.complete([SearchBook(bookUrl: 'stale', name: '暂停')]);
      await Future.wait([loading, paused]);
      expect(provider.canResume, isTrue);
      expect(provider.searchResults.single.originCount, 1);
      await provider.resumeSearch();
      expect(calls, [
        searchableSources[0].bookSourceUrl,
        searchableSources[1].bookSourceUrl,
        searchableSources[1].bookSourceUrl,
      ]);
      expect(provider.searchResults.single.originCount, 2);
      expect(provider.hasMoreSources, isTrue);
      provider.stopSearch();
      await provider.loadMoreSources();
      expect(calls.length, 3);
      expect(provider.isStopped, isTrue);
      expect(provider.canResume, isFalse);
    },
  );

  test(
    'shelf fallback accepts only a unique edition of the same medium',
    () async {
      final text = Book(
        bookUrl: 'https://example.com/first',
        name: '同名书',
        author: '同一作者',
      );
      final otherText = text.copyWith(
        bookUrl: 'https://example.com/second',
        durChapterTime: 300,
      );
      final audio = text.copyWith(
        bookUrl: 'https://example.com/audio',
        type: BookType.legacyAudio,
      );
      bookRepository.books = [text, otherText, audio];
      await provider.refreshBookshelfStatus();
      addTearDown(provider.dispose);

      SearchBook result(
        int type, [
        String url = 'https://other.example/book',
      ]) => SearchBook(
        bookUrl: url,
        name: text.name,
        author: text.author,
        type: type,
      );

      expect(
        provider.bookshelfMatch(result(BookType.text, text.bookUrl)),
        text,
      );
      expect(provider.isInBookshelf(result(BookType.text)), isFalse);
      expect(provider.isInBookshelf(result(BookType.image)), isFalse);
      expect(provider.bookshelfMatch(result(BookType.audio)), audio);
    },
  );

  test(
    'retry after import keeps the original keyword and source scope',
    () async {
      final selected = searchableSources[1];
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => <BookSource>[]);
      final options = BookSearchOptions.customList([selected.bookSourceUrl]);
      await provider.searchBooksWithOptions('导入后找这本书', options: options);
      expect(provider.emptyStateType, EmptyStateType.noSources);

      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources);
      when(
        mockBookSourceService.searchBook(
          selected,
          '导入后找这本书',
          author: anyNamed('author'),
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
          maxResults: anyNamed('maxResults'),
          page: anyNamed('page'),
          searchId: anyNamed('searchId'),
        ),
      ).thenAnswer(
        (_) async => [
          SearchBook(
            bookUrl: '${selected.bookSourceUrl}/book',
            name: '导入后找这本书',
            origin: selected.bookSourceUrl,
            originName: selected.bookSourceName,
          ),
        ],
      );
      await provider.retrySearch();
      expect(provider.searchResults.single.origin, selected.bookSourceUrl);
      expect(provider.totalSources, 1);
      expect(provider.currentSearchOptions.sourceUrls, [
        selected.bookSourceUrl,
      ]);
    },
  );

  test(
    'scrolled results stay in place until an explicit timestamp sort',
    () async {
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
      ).thenAnswer((invocation) async {
        final source = invocation.positionalArguments.first as BookSource;
        final index = searchableSources.indexOf(source);
        return [
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book',
            name: const ['更新 Z', '更新 A', '更新 B'][index],
            author: '作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
            latestChapterTitle: const ['大结局', '第一章', '最新章'][index],
            latestChapterTime: const <int?>[1000, 2000, null][index],
          ),
        ];
      });

      await provider.searchBooksWithOptions(
        '更新',
        options: const BookSearchOptions.all(),
      );
      expect(provider.searchResults.first.name, '更新 Z');
      provider.keepResultOrder();
      await provider.loadMoreSources();
      await provider.loadMoreSources();
      expect(provider.searchResults.first.name, '更新 Z');

      provider.sortResults(SortType.byLatest);
      expect(provider.searchResults.map((book) => book.name), [
        '更新 A',
        '更新 Z',
        '更新 B',
      ]);
    },
  );

  test(
    'searchBooksWithOptions pauses after the first batch until loadMoreSources is called',
    () async {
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
      ).thenAnswer((invocation) async {
        final source = invocation.positionalArguments[0] as BookSource;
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

      await provider.loadMoreSources();

      expect(provider.isSearching, isFalse);
      expect(provider.hasMoreSources, isTrue);
      expect(provider.completedSources, 2);
      expect(provider.searchResults, hasLength(2));

      await provider.loadMoreSources();

      expect(provider.isSearching, isFalse);
      expect(provider.hasMoreSources, isFalse);
      expect(provider.completedSources, searchableSources.length);
      expect(provider.searchResults, hasLength(searchableSources.length));

      verify(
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
      ).called(searchableSources.length);
    },
  );

  test(
    'precision search filters over-broad invalid-keyword source results',
    () async {
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources.take(1).toList());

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
      ).thenAnswer((invocation) async {
        final source = invocation.positionalArguments[0] as BookSource;
        return <SearchBook>[
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-a',
            name: '热门玄幻榜单',
            author: '站点推荐',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-b',
            name: '完美世界',
            author: '辰东',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-c',
            name: '斗破苍穹',
            author: '天蚕土豆',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-d',
            name: '遮天',
            author: '辰东',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      });

      await provider.searchBooksWithOptions(
        '这是一个不存在的书名12345xyz',
        options: const BookSearchOptions.all(),
      );

      expect(provider.isSearching, isFalse);
      expect(provider.searchResults, isEmpty);
      expect(provider.emptyStateType, EmptyStateType.noSearchResults);

      verify(
        mockBookSourceService.searchBook(
          any,
          '这是一个不存在的书名12345xyz',
          author: anyNamed('author'),
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
          maxResults: anyNamed('maxResults'),
          page: anyNamed('page'),
          searchId: anyNamed('searchId'),
        ),
      ).called(1);
    },
  );

  test(
    'precision matching accepts title and author substrings while fuzzy mode passes through',
    () async {
      final source = searchableSources.first;
      searchableSources = [source];
      var precisionSearch = true;
      provider = BookSearchProvider(
        bookSourceService: mockBookSourceService,
        bookSourceRepository: mockBookSourceRepository,
        bookRepository: _FakeBookRepository(),
        searchRepository: _FakeSearchRepository(),
        getSourceSettings: () => SourceSettings(
          precisionSearch: precisionSearch,
          searchBatchSize: 1,
          maxSearchConcurrent: 1,
          searchResultBatchSize: 20,
        ),
      );
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources);

      final results = <SearchBook>[
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/title-match',
          name: '前缀命中关键词后缀',
          author: '无关作者',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/author-match',
          name: '无关书名',
          author: '命中关键词作家',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/unrelated',
          name: '无关书名',
          author: '无关作者',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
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
      ).thenAnswer((_) async => results);

      await provider.searchBooksWithOptions(
        '命中关键词',
        options: const BookSearchOptions.all(),
      );
      expect(provider.searchResults.map((book) => book.bookUrl), [
        results[0].bookUrl,
        results[1].bookUrl,
      ]);

      precisionSearch = false;
      await provider.searchBooksWithOptions(
        '命中关键词',
        options: const BookSearchOptions.all(),
      );
      expect(provider.searchResults.map((book) => book.bookUrl), [
        for (final result in results) result.bookUrl,
      ]);
    },
  );

  test(
    'group scope trims whitespace and compares names without case sensitivity',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://group.example',
        bookSourceName: '分组测试书源',
        searchUrl: 'https://group.example/search?q={{key}}',
        bookSourceGroup: '默认, Manga ',
      );
      searchableSources = [source];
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
      ).thenAnswer(
        (_) async => <SearchBook>[
          SearchBook(
            bookUrl: 'https://group.example/book',
            name: '测试书籍',
            author: '作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ],
      );

      await provider.searchBooksWithOptions(
        '测试书籍',
        options: const BookSearchOptions.group(' mAnGa '),
      );

      expect(provider.searchResults, hasLength(1));
      verify(
        mockBookSourceService.searchBook(
          source,
          '测试书籍',
          author: anyNamed('author'),
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
          maxResults: anyNamed('maxResults'),
          page: anyNamed('page'),
          searchId: anyNamed('searchId'),
        ),
      ).called(1);
    },
  );

  test(
    'pagination stops when a source cycles back to any earlier page',
    () async {
      final source = searchableSources.first;
      searchableSources = [source];
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources);

      final requestedPages = <int>[];
      Completer<List<SearchBook>>? pendingPage;
      final nextPageStarted = Completer<void>();
      SearchBook result(String suffix) => SearchBook(
        bookUrl: '${source.bookSourceUrl}/$suffix',
        name: '真实历史默认游戏 $suffix',
        author: '测试作者',
        origin: source.bookSourceUrl,
        originName: source.bookSourceName,
      );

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
      ).thenAnswer((invocation) async {
        final page = invocation.namedArguments[#page] as int;
        requestedPages.add(page);
        if (page == 2 && pendingPage != null) {
          nextPageStarted.complete();
          return pendingPage.future;
        }
        return <SearchBook>[result(page == 2 ? 'B' : 'A')];
      });

      await provider.searchBooksWithOptions(
        '真实历史默认游戏',
        options: const BookSearchOptions.all(),
      );
      expect(provider.hasMorePages, isTrue);

      await provider.searchMore();
      expect(provider.hasMorePages, isTrue);

      await provider.searchMore();

      expect(requestedPages, [1, 2, 3]);
      expect(provider.hasMorePages, isFalse);
      expect(provider.searchResults, hasLength(2));

      // Restart in a restricted scope, then stop with a next-page cursor
      // still available from page one.
      requestedPages.clear();
      pendingPage = Completer<List<SearchBook>>();
      final scope = BookSearchOptions.customList([source.bookSourceUrl]);
      await provider.searchBooksWithOptions('真实历史默认游戏', options: scope);
      final nextPage = provider.searchMore();
      await nextPageStarted.future;
      provider.stopSearch();
      expect(provider.hasMorePages, isFalse);
      pendingPage.complete([result('B')]);
      await nextPage;
      await provider.searchMore();
      expect(requestedPages, [1, 2]);
      expect(provider.searchResults.map((book) => book.name), [
        result('A').name,
      ]);
      await provider.retrySearch();
      expect(requestedPages, [1, 2, 1]);
      expect(provider.currentSearchOptions.scope, SearchScope.customList);
      expect(provider.currentSearchOptions.sourceUrls, [source.bookSourceUrl]);
    },
  );

  test('per-source result limit is cumulative across pages', () async {
    final source = searchableSources.first;
    searchableSources = [source];
    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: _FakeBookRepository(),
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(
        searchBatchSize: 1,
        maxSearchConcurrent: 1,
        maxBooksPerSource: 3,
        searchResultBatchSize: 20,
      ),
    );
    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => searchableSources);

    final requestedPages = <int>[];
    final requestedLimits = <int>[];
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
    ).thenAnswer((invocation) async {
      final page = invocation.namedArguments[#page] as int;
      requestedPages.add(page);
      requestedLimits.add(invocation.namedArguments[#maxResults] as int);
      return List<SearchBook>.generate(
        page == 1 ? 2 : 1,
        (index) => SearchBook(
          bookUrl: '${source.bookSourceUrl}/page-$page-book-$index',
          name: '真实历史默认游戏 $page-$index',
          author: '测试作者',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      );
    });

    await provider.searchBooksWithOptions(
      '真实历史默认游戏',
      options: const BookSearchOptions.all(),
    );
    expect(provider.hasMorePages, isTrue);

    await provider.searchMore();

    expect(requestedPages, [1, 2]);
    expect(requestedLimits, [3, 1]);
    expect(provider.searchResults, hasLength(3));
    expect(provider.hasMorePages, isFalse);
    expect(provider.resultsMayBeLimited, isTrue);
  });

  test('batch pause counts matched sources instead of matched books', () async {
    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => searchableSources);

    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: _FakeBookRepository(),
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(
        searchBatchSize: 1,
        maxSearchConcurrent: 1,
        searchResultBatchSize: 2,
      ),
    );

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
    ).thenAnswer((invocation) async {
      final source = invocation.positionalArguments[0] as BookSource;

      if (source.bookSourceUrl == searchableSources[0].bookSourceUrl) {
        return <SearchBook>[
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-a',
            name: '真实历史默认游戏 A',
            author: '测试作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-b',
            name: '真实历史默认游戏 B',
            author: '测试作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book-c',
            name: '真实历史默认游戏 C',
            author: '测试作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      }

      if (source.bookSourceUrl == searchableSources[1].bookSourceUrl) {
        return <SearchBook>[];
      }

      return <SearchBook>[
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book-d',
          name: '真实历史默认游戏 D',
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
    expect(provider.searchResults, hasLength(4));
  });

  test(
    'all 1000 distinct source URLs remain searchable across waves',
    () async {
      final sources = List.generate(
        1000,
        (i) => BookSource(
          bookSourceUrl: 'https://example.org/$i',
          bookSourceName: '来源$i',
          searchUrl: '/search?q={{key}}',
        ),
      );
      final requested = <String>[];
      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => sources);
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
      ).thenAnswer((invocation) async {
        final source = invocation.positionalArguments.first as BookSource;
        requested.add(source.bookSourceUrl);
        if (source != sources.last) return <SearchBook>[];
        return [
          SearchBook(
            bookUrl: 'https://example.org/999/book',
            name: '末源命中',
            author: '作者',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      });
      final large = BookSearchProvider(
        bookSourceService: mockBookSourceService,
        bookSourceRepository: mockBookSourceRepository,
        bookRepository: _FakeBookRepository(),
        searchRepository: _FakeSearchRepository(),
        getSourceSettings: () => const SourceSettings(
          searchBatchSize: 100,
          maxSearchConcurrent: 8,
          searchResultBatchSize: 20,
        ),
      );
      addTearDown(large.dispose);
      await large.searchBooksWithOptions(
        '末源命中',
        options: const BookSearchOptions.all(),
      );
      while (large.hasMoreSources) {
        final previous = large.completedSources;
        await large.loadMoreSources();
        expect(large.completedSources, greaterThan(previous));
      }
      expect(
        requested,
        unorderedEquals(sources.map((source) => source.bookSourceUrl)),
      );
      expect(large.searchResults.single.origin, sources.last.bookSourceUrl);
    },
  );

  test('stopSearch prevents remaining sources from continuing', () async {
    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => searchableSources);

    final firstSourceCompleter = Completer<List<SearchBook>>();
    var invocationCount = 0;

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
    ).thenAnswer((invocation) {
      invocationCount++;
      final source = invocation.positionalArguments[0] as BookSource;
      if (source.bookSourceUrl == searchableSources.first.bookSourceUrl) {
        return firstSourceCompleter.future;
      }

      return Future<List<SearchBook>>.value(<SearchBook>[
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book',
          name: '真实历史默认游戏 ${source.bookSourceName}',
          author: '测试作者',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ]);
    });

    final searchFuture = provider.searchBooksWithOptions(
      '真实历史默认游戏',
      options: const BookSearchOptions.all(),
    );

    await Future<void>.delayed(Duration.zero);
    expect(invocationCount, 1);
    expect(provider.isSearching, isTrue);

    provider.stopSearch();
    expect(provider.isSearching, isFalse);

    firstSourceCompleter.complete(<SearchBook>[
      SearchBook(
        bookUrl: '${searchableSources.first.bookSourceUrl}/book',
        name: '真实历史默认游戏 ${searchableSources.first.bookSourceName}',
        author: '测试作者',
        origin: searchableSources.first.bookSourceUrl,
        originName: searchableSources.first.bookSourceName,
      ),
    ]);

    await searchFuture;

    expect(invocationCount, 1);
    expect(provider.completedSources, 0);
    expect(provider.hasMoreSources, isFalse);
  });

  test('JS-heavy sources run through the search queue one at a time', () async {
    searchableSources = List<BookSource>.generate(3, (index) {
      final id = index + 1;
      return BookSource(
        bookSourceUrl: 'https://missevan$id.example',
        bookSourceName: '猫耳有声（优）$id',
        searchUrl: 'https://missevan$id.example/search?q={{key}}',
        ruleSearch: SearchRule(
          bookList: r'$.data@js:JSON.parse(result)',
          name: 'name',
          author: 'author',
          bookUrl: 'url',
        ),
      );
    });

    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: _FakeBookRepository(),
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(
        searchBatchSize: 8,
        maxSearchConcurrent: 8,
        searchResultBatchSize: 20,
      ),
    );

    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => searchableSources);

    var activeCalls = 0;
    var maxActiveCalls = 0;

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
    ).thenAnswer((invocation) async {
      activeCalls++;
      maxActiveCalls = activeCalls > maxActiveCalls
          ? activeCalls
          : maxActiveCalls;
      await Future<void>.delayed(const Duration(milliseconds: 1));
      activeCalls--;

      final source = invocation.positionalArguments[0] as BookSource;
      return <SearchBook>[
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book',
          name: '诡秘之主 ${source.bookSourceName}',
          author: '爱潜水的乌贼',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
    });

    await provider.searchBooksWithOptions(
      '诡秘之主',
      options: const BookSearchOptions.all(),
    );

    expect(maxActiveCalls, 1);
    expect(provider.completedSources, searchableSources.length);
    expect(provider.searchResults, hasLength(searchableSources.length));
  });

  test('dynamic JS searchUrl templates are treated as JS-heavy', () async {
    searchableSources = List<BookSource>.generate(3, (index) {
      final id = index + 1;
      return BookSource(
        bookSourceUrl: 'https://dynamic$id.example',
        bookSourceName: '动态模板书源$id',
        searchUrl:
            '{{url=source.getKey();\njava.ajax(url).match(/action="(.+?)"/)[1]}},{\n'
            '"method":"POST","body":"keyword={{key}}"\n}',
      );
    });

    provider = BookSearchProvider(
      bookSourceService: mockBookSourceService,
      bookSourceRepository: mockBookSourceRepository,
      bookRepository: _FakeBookRepository(),
      searchRepository: _FakeSearchRepository(),
      getSourceSettings: () => const SourceSettings(
        searchBatchSize: 8,
        maxSearchConcurrent: 8,
        searchResultBatchSize: 20,
      ),
    );

    when(
      mockBookSourceRepository.getAllBookSources(),
    ).thenAnswer((_) async => searchableSources);

    var activeCalls = 0;
    var maxActiveCalls = 0;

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
    ).thenAnswer((invocation) async {
      activeCalls++;
      maxActiveCalls = math.max(maxActiveCalls, activeCalls);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      activeCalls--;

      final source = invocation.positionalArguments[0] as BookSource;
      return <SearchBook>[
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book',
          name: '遮天 ${source.bookSourceName}',
          author: '辰东',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
    });

    await provider.searchBooksWithOptions(
      '遮天',
      options: const BookSearchOptions.all(),
    );

    expect(maxActiveCalls, 1);
    expect(provider.completedSources, searchableSources.length);
    expect(provider.searchResults, hasLength(searchableSources.length));
  });

  test(
    'ordinary sources can continue while a JS-heavy source is active',
    () async {
      final firstJsSource = BookSource(
        bookSourceUrl: 'https://missevan1.example',
        bookSourceName: '猫耳有声（优）1',
        searchUrl: 'https://missevan1.example/search?q={{key}}',
        ruleSearch: SearchRule(
          bookList: r'$.data@js:JSON.parse(result)',
          name: 'name',
          author: 'author',
          bookUrl: 'url',
        ),
      );
      final secondJsSource = BookSource(
        bookSourceUrl: 'https://missevan2.example',
        bookSourceName: '猫耳有声（优）2',
        searchUrl: 'https://missevan2.example/search?q={{key}}',
        ruleSearch: SearchRule(
          bookList: r'$.data@js:JSON.parse(result)',
          name: 'name',
          author: 'author',
          bookUrl: 'url',
        ),
      );
      final firstOrdinarySource = BookSource(
        bookSourceUrl: 'https://plain1.example',
        bookSourceName: '普通书源1',
        searchUrl: 'https://plain1.example/search?q={{key}}',
      );
      final secondOrdinarySource = BookSource(
        bookSourceUrl: 'https://plain2.example',
        bookSourceName: '普通书源2',
        searchUrl: 'https://plain2.example/search?q={{key}}',
      );

      searchableSources = [
        firstJsSource,
        secondJsSource,
        firstOrdinarySource,
        secondOrdinarySource,
      ];

      provider = BookSearchProvider(
        bookSourceService: mockBookSourceService,
        bookSourceRepository: mockBookSourceRepository,
        bookRepository: _FakeBookRepository(),
        searchRepository: _FakeSearchRepository(),
        getSourceSettings: () => const SourceSettings(
          searchBatchSize: 3,
          maxSearchConcurrent: 3,
          searchResultBatchSize: 20,
        ),
      );

      when(
        mockBookSourceRepository.getAllBookSources(),
      ).thenAnswer((_) async => searchableSources);

      final firstJsCompleter = Completer<List<SearchBook>>();
      final secondJsCompleter = Completer<List<SearchBook>>();
      final firstOrdinaryCompleter = Completer<List<SearchBook>>();
      final secondOrdinaryCompleter = Completer<List<SearchBook>>();
      final startedSources = <String>[];
      final firstThreeStarted = Completer<void>();
      final secondJsStarted = Completer<void>();
      var activeCalls = 0;
      var maxActiveCalls = 0;

      List<SearchBook> resultFor(BookSource source) {
        return <SearchBook>[
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book',
            name: '诡秘之主 ${source.bookSourceName}',
            author: '爱潜水的乌贼',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      }

      Future<List<SearchBook>> futureFor(BookSource source) {
        if (source.bookSourceUrl == firstJsSource.bookSourceUrl) {
          return firstJsCompleter.future;
        }
        if (source.bookSourceUrl == secondJsSource.bookSourceUrl) {
          return secondJsCompleter.future;
        }
        if (source.bookSourceUrl == firstOrdinarySource.bookSourceUrl) {
          return firstOrdinaryCompleter.future;
        }
        return secondOrdinaryCompleter.future;
      }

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
      ).thenAnswer((invocation) async {
        final source = invocation.positionalArguments[0] as BookSource;
        startedSources.add(source.bookSourceName);
        activeCalls++;
        maxActiveCalls = math.max(maxActiveCalls, activeCalls);
        if (startedSources.length == 3 && !firstThreeStarted.isCompleted) {
          firstThreeStarted.complete();
        }
        if (source.bookSourceUrl == secondJsSource.bookSourceUrl &&
            !secondJsStarted.isCompleted) {
          secondJsStarted.complete();
        }

        try {
          return await futureFor(source);
        } finally {
          activeCalls--;
        }
      });

      final searchFuture = provider.searchBooksWithOptions(
        '诡秘之主',
        options: const BookSearchOptions.all(),
      );

      await firstThreeStarted.future.timeout(const Duration(seconds: 1));

      expect(maxActiveCalls, 3);
      expect(startedSources, [
        firstJsSource.bookSourceName,
        firstOrdinarySource.bookSourceName,
        secondOrdinarySource.bookSourceName,
      ]);

      firstOrdinaryCompleter.complete(resultFor(firstOrdinarySource));
      secondOrdinaryCompleter.complete(resultFor(secondOrdinarySource));
      await Future<void>.delayed(Duration.zero);

      expect(startedSources, isNot(contains(secondJsSource.bookSourceName)));

      firstJsCompleter.complete(resultFor(firstJsSource));
      await secondJsStarted.future.timeout(const Duration(seconds: 1));
      secondJsCompleter.complete(resultFor(secondJsSource));

      await searchFuture;

      expect(provider.completedSources, searchableSources.length);
      expect(provider.searchResults, hasLength(searchableSources.length));
    },
  );
  group('full-URL source identity', () {
    test('same-host sources receive independent outcomes', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final sourceA = BookSource(
        bookSourceUrl: 'https://same.example/source-a',
        bookSourceName: 'SameHost A',
        searchUrl: 'https://same.example/source-a/search?q={{key}}',
      );
      final sourceB = BookSource(
        bookSourceUrl: 'https://same.example/source-b',
        bookSourceName: 'SameHost B',
        searchUrl: 'https://same.example/source-b/search?q={{key}}',
      );

      final mockService = MockBookSourceService();
      final mockRepo = MockBookSourceRepository();

      when(
        mockRepo.getAllBookSources(),
      ).thenAnswer((_) async => [sourceA, sourceB]);

      when(
        mockService.searchBook(
          any,
          any,
          author: anyNamed('author'),
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
          maxResults: anyNamed('maxResults'),
          page: anyNamed('page'),
          searchId: anyNamed('searchId'),
        ),
      ).thenAnswer((invocation) async {
        final source = invocation.positionalArguments[0] as BookSource;
        if (source.bookSourceUrl == 'https://same.example/source-a') {
          throw BookSourceNetworkException(
            message: 'source A failed',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            statusCode: 500,
          );
        }
        return <SearchBook>[
          SearchBook(
            bookUrl: '${source.bookSourceUrl}/book/1',
            name: 'Test Book B',
            author: 'Author',
            origin: source.bookSourceUrl,
            originName: source.bookSourceName,
          ),
        ];
      });

      final provider = BookSearchProvider(
        bookSourceService: mockService,
        bookSourceRepository: mockRepo,
        bookRepository: _FakeBookRepository(),
        searchRepository: _FakeSearchRepository(),
        getSourceSettings: () => const SourceSettings(
          searchBatchSize: 1,
          maxSearchConcurrent: 2,
          searchResultBatchSize: 5,
        ),
      );

      await provider.searchBooksWithOptions(
        'test',
        options: const BookSearchOptions.all(),
      );

      expect(provider.countTotalSources, 2);
      expect(provider.countFailed, 1);
      expect(provider.countSucceeded, 1);
      expect(provider.countEmpty, 0);
    });
  });

  test('多书源搜索的单源登录失败不触发登录引导并继续返回其他结果', () async {
    searchableSources = searchableSources.take(2).toList();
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
    ).thenAnswer((invocation) async {
      final source = invocation.positionalArguments.first as BookSource;
      if (source == searchableSources.first) {
        throw NeedsLoginException(
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          domain: Uri.parse(source.bookSourceUrl).host,
          cookieKey: 'session',
          message: 'missing session cookie',
        );
      }
      return [
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book/1',
          name: '测试书籍',
          author: '测试作者',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
    });

    await provider.searchBooksWithOptions(
      '测试书籍',
      options: const BookSearchOptions.all(),
    );

    expect(provider.searchResults, hasLength(1));
    expect(
      provider.searchResults.single.origin,
      searchableSources.last.bookSourceUrl,
    );
    expect(provider.isSearching, isFalse);
    expect(provider.needsLoginException, isNull);
  });

  test('单书源登录失败正常结束搜索且不触发登录引导', () async {
    final source = searchableSources.first;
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
    ).thenThrow(
      NeedsLoginException(
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        domain: Uri.parse(source.bookSourceUrl).host,
        cookieKey: 'session',
        message: 'missing session cookie',
      ),
    );

    await provider.searchBooksWithOptions(
      '测试书籍',
      options: BookSearchOptions.singleSource(source.bookSourceUrl),
    );

    expect(provider.isSearching, isFalse);
    expect(provider.searchResults, isEmpty);
    expect(provider.error, isNull);
    expect(provider.needsLoginException, isNull);
    expect(provider.completedSources, 1);
  });

  test('停止后重新搜索不得合并已取消会话的迟到结果', () async {
    searchableSources = searchableSources.take(1).toList();
    final source = searchableSources.single;
    final oldSearchCompleter = Completer<List<SearchBook>>();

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
    ).thenAnswer((invocation) async {
      final keyword = invocation.positionalArguments[1] as String;
      if (keyword == '旧书') {
        return oldSearchCompleter.future;
      }
      return <SearchBook>[
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/new',
          name: '新书',
          author: '新作者',
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
    });

    final oldSearch = provider.searchBooksWithOptions(
      '旧书',
      options: const BookSearchOptions.all(),
    );
    await untilCalled(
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

    provider.stopSearch();

    final newSearch = provider.searchBooksWithOptions(
      '新书',
      options: const BookSearchOptions.all(),
    );

    oldSearchCompleter.complete(<SearchBook>[
      SearchBook(
        bookUrl: '${source.bookSourceUrl}/old',
        name: '旧书',
        author: '旧作者',
        origin: source.bookSourceUrl,
        originName: source.bookSourceName,
      ),
    ]);
    await oldSearch;
    await newSearch;

    expect(provider.searchResults.map((book) => book.name), ['新书']);
  });
}

class _FakeBookRepository extends Fake implements BookRepository {
  List<Book> books = [];

  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async => books;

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
