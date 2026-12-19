import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/pages/book/search/widgets/search_book_item.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_session.dart';
import 'package:legado_ios/pages/book/search/book_search_page.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('打开未完成的搜索时直接显示进度栏，不弹窗或自动发请求', (tester) async {
    final session = SearchSession.create(
      keyword: '上次搜索',
      totalSourceCount: 2,
    ).copyWith(status: SearchSessionStatus.paused);
    final provider = await _pumpSearchPage(tester, [
      _Source(0),
    ], session: session);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('继续').hitTestable(), findsOneWidget);
    expect(provider.submitted, isNull);
    expect(provider.isPaused, isTrue);
  });

  testWidgets('点击清空直接移除搜索历史', (tester) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.showHistory('旧关键词');
    await tester.pumpAndSettle();
    expect(find.text('旧关键词'), findsOneWidget);
    await _tapVisible(tester, '清空');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('旧关键词'), findsNothing);
  });

  testWidgets('selects groups before building a thousand single-source rows', (
    tester,
  ) async {
    final sources = List.generate(1000, _Source.new);
    final provider = await _pumpSearchPage(tester, sources);
    await _openPicker(tester);

    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '请先选择分组'))
          .onPressed,
      isNull,
    );
    final lastSource = sources.last;
    expect(lastSource.nameReads, 0);
    await _tapVisible(tester, '文字');
    await _tapVisible(tester, 'Alpha');
    await _tapVisible(tester, 'Beta');
    await _tapVisible(tester, '搜索所选分组 · 2 个书源');

    expect(provider.submitted?.scope, SearchScope.customList);
    expect(provider.submitted?.groupNames, unorderedEquals(['alpha', 'beta']));
    expect(provider.submitted?.sourceType, BookSourceType.text);
    expect(
      provider.submitted?.sourceUrls,
      unorderedEquals([sources[0].bookSourceUrl, sources[1].bookSourceUrl]),
    );
    expect(lastSource.nameReads, 0);

    await _openPicker(tester);
    for (final group in ['Alpha', 'Beta']) {
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, group),
            )
            .value,
        isTrue,
      );
    }
    provider.submitted = null;
    expect(find.textContaining('保留当前自定义范围'), findsNothing);
    await _tapVisible(tester, '听书');
    await _tapVisible(tester, '搜索所选分组 · 1 个书源');
    expect(provider.submitted?.sourceType, BookSourceType.audio);
    expect(provider.submitted?.groupNames, unorderedEquals(['alpha', 'beta']));
    expect(provider.submitted?.sourceUrls, [sources[2].bookSourceUrl]);
  });

  testWidgets(
    'a disabled source is still selectable for single-source search',
    (tester) async {
      final sources = List.generate(4, _Source.new);
      final provider = await _pumpSearchPage(tester, sources);
      await _openPicker(tester);
      await _tapVisible(tester, '文字');

      final pickerScroll = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      );
      final disabled = find.text('Source 3');
      await tester.scrollUntilVisible(disabled, 150, scrollable: pickerScroll);
      expect(find.textContaining('已停用（仅单源调试）'), findsOneWidget);
      expect(find.text('Source 2'), findsNothing); // Audio is filtered out.
      await _tapVisible(tester, 'Source 3');
      expect(provider.submitted?.scope, SearchScope.singleSource);
      expect(provider.submitted?.sourceUrl, sources[3].bookSourceUrl);
      expect(provider.submitted?.sourceType, BookSourceType.text);
    },
  );

  testWidgets('首次搜索和书源地址更新后的再次搜索都直接提交', (tester) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    final source = BookSource(
      bookSourceName: '甲',
      bookSourceUrl: 'https://id.example',
      searchUrl: 'https://api.example/find?q={{key}}',
    );
    final submit = find.byKey(const ValueKey('book-search-submit'));
    provider.confirmSource = source;
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(provider.approvals, 1);
    provider.confirmSource = source.copyWith(
      searchUrl: 'https://other.example/find',
    );
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(provider.approvals, 2);
  });

  testWidgets('source diagnostics updates through search completion', (
    tester,
  ) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.startPendingSearch();
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('book-search-progress-details')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('搜索中')),
      findsOneWidget,
    );

    provider.finishSearch(BookSourceSearchOutcomeType.empty);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('book-search-progress-details')),
      findsNothing,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('无结果')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('搜索中')),
      findsNothing,
    );
  });

  testWidgets(
    'compare and trial keep edition, row, and paused search after pop',
    (tester) async {
      final provider = _SearchProvider([_Source(0)]);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const BookSearchPage()),
          GoRoute(
            path: AppRouter.bookInfoFromSearch,
            builder: (_, state) {
              final book = state.extra! as SearchBook;
              return Scaffold(
                body: Text(
                  '${book.origin} ${book.bookUrl} ${book.tocUrl} ${book.variable} ${state.uri.queryParameters['read']}',
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<BookSearchProvider>(create: (_) => provider),
            ChangeNotifierProvider<SettingsProvider>(
              create: (_) =>
                  SettingsProvider(settingsService: _SettingsService()),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        provider.startPendingSearch(
          result: SearchBook(
            bookUrl: 'a/$i',
            origin: 'a',
            name: '条目$i',
            tocUrl: 'toc-a',
            variable: 'a-only',
            sourceCandidates: [
              BookSourceCandidate(
                sourceUrl: 'a',
                sourceName: '甲',
                bookUrl: 'a/$i',
                tocUrl: 'toc-a',
                variable: 'a-only',
              ),
              BookSourceCandidate(
                sourceUrl: 'b',
                sourceName: '乙',
                bookUrl: 'b/$i',
                latestChapterTitle: '第十章',
              ),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('条目9'),
        210,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.text('条目9')).dy;
      await tester.tap(
        find
            .descendant(
              of: find.ancestor(
                of: find.text('条目9'),
                matching: find.byType(SearchBookItem),
              ),
              matching: find.text('比较'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('最新：第十章'), findsOneWidget);
      await tester.tap(
        find
            .descendant(of: find.byType(BottomSheet), matching: find.text('试读'))
            .last,
      );
      await tester.pumpAndSettle();
      expect(find.text('b b/9 null null 1'), findsOneWidget);
      expect(provider.isPaused, isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('条目9')).dy, closeTo(top, 1));
      expect(find.text('继续'), findsOneWidget);
      expect(provider.isStopped, isFalse);
    },
  );

  testWidgets('result continue opens the exact shelved edition in its medium', (
    tester,
  ) async {
    final edition = Book(
      bookUrl: 'https://source0.example/player',
      name: '同名书',
      author: '同一作者',
      type: BookType.legacyAudio,
      durChapterIndex: 7,
      durChapterPos: 31000,
    );
    final other = edition.copyWith(
      bookUrl: 'https://source0.example/other',
      durChapterIndex: 10,
      durChapterTime: 100,
    );
    final books = _BookRepository([other, edition]);
    final provider = _SearchProvider([_Source(0)], books: books);
    await provider.refreshBookshelfStatus();
    provider.startPendingSearch(
      result: SearchBook(
        bookUrl: edition.bookUrl,
        name: edition.name,
        author: edition.author,
        type: BookType.audio,
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const BookSearchPage()),
        ...getBookRoutes().whereType<GoRoute>().where(
          (route) => route.path == AppRouter.bookInfo,
        ),
        GoRoute(
          path: AppRouter.mediaReader,
          builder: (_, state) {
            final book = state.extra! as Book;
            return Scaffold(
              body: Text(
                '${book.bookUrl} · ${book.type} · ${book.durChapterPos}',
              ),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BookSearchProvider>(create: (_) => provider),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) =>
                SettingsProvider(settingsService: _SettingsService()),
          ),
          Provider<BookRepository>.value(value: books),
          Provider<BookSourceRepository>.value(value: _SourceRepository()),
          Provider<BookSourceService>.value(value: _SourceService()),
          Provider<ChapterRepository>.value(value: _ChapterRepository()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('续读'));
    await tester.pumpAndSettle();

    expect(
      find.text('${edition.bookUrl} · ${edition.type} · 31000'),
      findsOneWidget,
    );
  });

  testWidgets('cancelled search without matches offers a fresh search', (
    tester,
  ) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.startPendingSearch();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('book-search-stop')));
    await tester.pumpAndSettle();
    expect(find.text('搜索已取消'), findsOneWidget);
    await _tapVisible(tester, '重新搜索');
    expect(provider.didRetry, isTrue);
  });

  testWidgets('stopping a search preserves the matches already shown', (
    tester,
  ) async {
    final provider = await _pumpSearchPage(tester, [_Source(0)]);
    provider.startPendingSearch(withMatch: true);
    await tester.pump();
    provider.hasRetainedCursor = true;
    expect(find.textContaining('部分结果'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-search-stop')));
    await tester.pumpAndSettle();
    expect(find.text('搜索已取消，已保留部分结果'), findsOneWidget);
    expect(find.text('已有结果'), findsOneWidget);
    expect(find.text('继续搜索'), findsNothing);
    expect(find.text('下一页'), findsNothing);
    expect(find.text('搜索下一页'), findsNothing);
    expect(
      find.byKey(const ValueKey('book-search-retry-failed')),
      findsNothing,
    );
    await _tapVisible(tester, '重新搜索');
    expect(provider.didRetry, isTrue);
  });
}

Future<_SearchProvider> _pumpSearchPage(
  WidgetTester tester,
  List<BookSourcePart> sources, {
  SearchSession? session,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 850));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final provider = _SearchProvider(sources)..restored = session;
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BookSearchProvider>(create: (_) => provider),
        ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider(settingsService: _SettingsService()),
        ),
      ],
      child: const MaterialApp(home: BookSearchPage()),
    ),
  );
  await tester.enterText(
    find.byKey(const ValueKey('book-search-input')),
    'sample search',
  );
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  return provider;
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('book-search-scope-selector')));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, String label) async {
  final target = find.text(label).hitTestable();
  expect(target, findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class _Source extends BookSourcePart {
  _Source(int index)
    : super(
        bookSourceUrl: 'https://source$index.example',
        bookSourceName: 'Source $index',
        bookSourceGroup: switch (index) {
          0 => 'Alpha, Beta',
          1 => ' beta ',
          2 || 3 => 'Alpha',
          _ => null,
        },
        bookSourceType: index == 2 ? 1 : 0,
        enabled: index != 3,
      );

  int nameReads = 0;

  @override
  String get bookSourceName {
    nameReads++;
    return super.bookSourceName;
  }
}

class _SearchProvider extends BookSearchProvider {
  _SearchProvider(this.sources, {_BookRepository? books})
    : super(
        bookSourceService: _SourceService(),
        bookSourceRepository: _SourceRepository(),
        bookRepository: books ?? _BookRepository(),
        searchRepository: _SearchRepository(),
      );

  final List<BookSourcePart> sources;
  BookSearchOptions? submitted;
  BookSource? confirmSource;
  int approvals = 0;
  bool _searching = false;
  bool _paused = false;
  @override
  bool get isPaused => _paused;
  @override
  Future<void> pauseSearch() async {
    _paused = true;
    _searching = false;
    notifyListeners();
  }

  bool didRetry = false;
  final List<SearchBook> _matches = [];
  bool hasRetainedCursor = false;
  bool _stopped = false;
  BookSourceSearchOutcomeType? _outcome;

  @override
  Map<String, bool> get sourceStatus => {
    sources.first.bookSourceUrl: _outcome != null,
  };

  @override
  Map<String, BookSourceSearchOutcomeType> get sourceOutcomes => {
    sources.first.bookSourceUrl: ?_outcome,
  };

  void finishSearch(BookSourceSearchOutcomeType outcome) {
    _outcome = outcome;
    _searching = false;
    notifyListeners();
  }

  @override
  bool get isStopped => _stopped;

  @override
  bool get hasMorePages => hasRetainedCursor;

  @override
  int get retryableSourceCount => hasRetainedCursor ? 1 : 0;

  @override
  bool get hasResults => _matches.isNotEmpty;

  @override
  List<SearchBook> get searchResults => _matches;

  void startPendingSearch({bool withMatch = false, SearchBook? result}) {
    if (result != null) {
      _matches.add(result);
    } else if (withMatch) {
      _matches.add(
        SearchBook(bookUrl: 'https://example.invalid/book', name: '已有结果'),
      );
    }
    _searching = true;
    notifyListeners();
  }

  @override
  bool get isSearching => _searching;

  @override
  void stopSearch() {
    _searching = false;
    _stopped = true;
    notifyListeners();
  }

  @override
  Future<void> retrySearch() async {
    didRetry = true;
  }

  @override
  Future<void> initialize() async {}

  SearchSession? restored;
  @override
  SearchSession? get currentSession => restored;
  @override
  Future<SearchSession?> loadResumableSession() async {
    _paused = restored?.canResume ?? false;
    return restored;
  }

  final _history = <String>[];
  @override
  List<String> get searchHistory => _history;
  void showHistory(String keyword) {
    _history.add(keyword);
    notifyListeners();
  }

  @override
  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
  }

  @override
  Future<void> onSearchQueryChanged(String query) async {}

  @override
  Future<List<BookSourcePart>> getAvailableSearchSources() async => sources;

  @override
  Future<void> searchBooksWithOptions(
    String keyword, {
    required BookSearchOptions options,
    bool clearPrevious = true,
    Future<bool> Function(SearchCandidates)? confirm,
    SearchCandidates? imported,
  }) async {
    if (confirmSource case final source?) {
      if (confirm != null &&
          !await confirm(SearchCandidates.select([source], options))) {
        return;
      }
      approvals++;
    }
    submitted = options;
  }
}

class _SourceService extends Fake implements BookSourceService {}

class _SourceRepository extends Fake implements BookSourceRepository {}

class _BookRepository extends Fake implements BookRepository {
  _BookRepository([this.books = const []]);

  final List<Book> books;

  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async => books;

  @override
  Future<Book?> getBookByUrl(String bookUrl) async {
    for (final book in books) {
      if (book.bookUrl == bookUrl) return book;
    }
    return null;
  }
}

class _ChapterRepository extends Fake implements ChapterRepository {}

class _SearchRepository extends Fake implements SearchRepository {}

class _SettingsService extends Fake implements SettingsService {}
