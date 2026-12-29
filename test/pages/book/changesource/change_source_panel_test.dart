import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/pages/book/changesource/widgets/change_source_panel.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/utils/app_router.dart';

import '../../../test_utils/widget_test_helpers.dart';
import '../../../test_utils/source_change_mocks.dart';

void main() {
  late MockBookRepository mockBookRepository;
  late MockBookSourceRepository mockBookSourceRepository;
  late MockChapterRepository mockChapterRepository;
  late MockChapterCacheRepository mockChapterCacheRepository;
  late MockBookSourceService mockBookSourceService;
  late ChangeSourceProvider provider;

  final currentSource = BookSource(
    bookSourceUrl: 'https://source.a.example',
    bookSourceName: '原书源',
  );
  final targetSource = BookSource(
    bookSourceUrl: 'https://source.b.example',
    bookSourceName: '目标书源',
  );

  final currentBook = Book(
    bookUrl: 'https://source.a.example/book/123',
    origin: currentSource.bookSourceUrl,
    originName: currentSource.bookSourceName,
    name: '测试书籍',
    author: '测试作者',
    totalChapterNum: 20,
    durChapterIndex: 0,
    durChapterTitle: '第1章 开始',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockBookRepository = MockBookRepository();
    when(
      mockBookRepository.commitSourceChange(
        any,
        any,
        any,
        any,
        any,
        canCommit: anyNamed('canCommit'),
      ),
    ).thenAnswer((_) async => true);
    mockBookSourceRepository = MockBookSourceRepository();
    mockChapterRepository = MockChapterRepository();
    mockChapterCacheRepository = MockChapterCacheRepository();
    when(
      mockChapterRepository.getChaptersByBookUrl(any),
    ).thenAnswer((_) async => <BookChapter>[]);
    when(
      mockChapterCacheRepository.readOnlineChapter(any, any),
    ).thenAnswer((_) async => null);
    mockBookSourceService = MockBookSourceService();

    provider = ChangeSourceProvider(
      bookRepository: mockBookRepository,
      bookSourceRepository: mockBookSourceRepository,
      chapterRepository: mockChapterRepository,
      chapterCacheRepository: mockChapterCacheRepository,
      bookSourceService: mockBookSourceService,
      getSourceSettings: () => const SourceSettings(changeSourceTimeout: 15),
    );

    when(mockBookRepository.getBookByUrl(any)).thenAnswer((_) async => null);

    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => [currentSource, targetSource]);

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
      if (source.bookSourceUrl == currentSource.bookSourceUrl) {
        return [
          SearchBook(
            bookUrl: currentBook.bookUrl,
            name: currentBook.name,
            author: currentBook.author,
            origin: currentSource.bookSourceUrl,
            originName: currentSource.bookSourceName,
            latestChapterTitle: '原书源最新章',
          ),
        ];
      }

      return [
        SearchBook(
          bookUrl: 'https://source.b.example/book/123',
          name: currentBook.name,
          author: currentBook.author,
          origin: targetSource.bookSourceUrl,
          originName: targetSource.bookSourceName,
          latestChapterTitle: '目标源最新章',
        ),
      ];
    });

    when(mockBookSourceRepository.getBookSourceByUrl(any)).thenAnswer((
      invocation,
    ) async {
      final url = invocation.positionalArguments.first as String;
      if (url == currentSource.bookSourceUrl) return currentSource;
      if (url == targetSource.bookSourceUrl) return targetSource;
      return null;
    });

    when(
      mockBookSourceService.getBookInfo(
        any,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((invocation) async {
      final source = invocation.positionalArguments.first as BookSource;
      final bookUrl = invocation.positionalArguments[1] as String;
      return Book(
        bookUrl: bookUrl,
        tocUrl: '$bookUrl/toc',
        origin: source.bookSourceUrl,
        originName: source.bookSourceName,
        name: currentBook.name,
        author: currentBook.author,
      );
    });

    when(
      mockBookSourceService.getChapterList(
        any,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((invocation) async {
      final book = invocation.positionalArguments[1] as Book;
      return [
        BookChapter(
          bookUrl: book.bookUrl,
          url: '${book.bookUrl}/chapter-1',
          title: '第1章 开始',
          index: 0,
        ),
      ];
    });

    when(
      mockBookSourceService.probeChapterContent(
        any,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer((_) async => (content: '目标章节正文', saveVariables: null));

    when(
      mockChapterCacheRepository.deleteAllBookCacheFiles(currentBook.bookUrl),
    ).thenAnswer((_) async => 0);
    when(
      mockChapterRepository.deleteChaptersByBookUrl(any),
    ).thenAnswer((_) async => 1);
    when(
      mockChapterRepository.insertOrUpdateChapters(any),
    ).thenAnswer((_) async {});
  });

  void resetFoundationDebugVars() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;
    debugDefaultTargetPlatformOverride = null;
    debugDoublePrecision = null;
    debugBrightnessOverride = null;
  }

  testWidgets('当前书源独立展示，不作为可切换候选重复出现', (tester) async {
    try {
      resetFoundationDebugVars();
      await pumpMaterialShell(
        tester,
        child: ChangeNotifierProvider<ChangeSourceProvider>.value(
          value: provider,
          child: ChangeSourcePanel(
            book: currentBook,
            hideCurrentSourceResult: true,
          ),
        ),
        withScaffold: false,
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(provider.searchResults, hasLength(2));
      final current = find.byKey(
        const ValueKey('change-source-current-summary'),
      );
      expect(
        find.descendant(of: current, matching: find.text('原书源')),
        findsOneWidget,
      );
      expect(find.text('原书源'), findsOneWidget);
      expect(find.text('目标书源'), findsOneWidget);
      expect(find.text('测试书籍 · 测试作者'), findsNothing);
      expect(find.text('核对章节'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('change-source-action-原书源')),
        findsNothing,
      );
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      expect(debugPrint, same(binding.debugPrintOverride));
      expect(debugDefaultTargetPlatformOverride, isNull);
      expect(debugDoublePrecision, isNull);
      expect(debugBrightnessOverride, isNull);
    } finally {
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('320 点双倍字下可在同一列表筛选、核对并取消', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              padding: const EdgeInsets.only(top: 47, bottom: 34),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ChangeSourcePanel(
                  book: currentBook,
                  compact: true,
                  hideCurrentSourceResult: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final query = find.byKey(const ValueKey('change-source-filter-query'));
    final candidate = find.byKey(const ValueKey('change-source-action-目标书源'));
    await tester.enterText(query, '不存在的书源');
    await tester.pumpAndSettle();
    expect(candidate, findsNothing);
    expect(find.text('没有匹配的结果'), findsOneWidget);

    await tester.enterText(query, '目标');
    await tester.pumpAndSettle();
    await tester.ensureVisible(candidate);
    await tester.tap(candidate.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('确认换源'), findsOneWidget);
    expect(find.text('改选章节'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(provider.currentBook?.origin, currentBook.origin);
    verifyNever(
      mockBookRepository.commitSourceChange(
        any,
        any,
        any,
        any,
        any,
        canCommit: anyNamed('canCommit'),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('换源工具栏可排序筛选刷新，核对时手动改选章节才改变待确认位置', (t) async {
    when(
      mockBookSourceService.getChapterList(
        any,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((call) async {
      final book = call.positionalArguments[1] as Book;
      return [
        for (int i = 0; i < 2; i++)
          BookChapter(
            bookUrl: book.bookUrl,
            url: '${book.bookUrl}/$i',
            title: i == 0 ? '第1章 开始' : '第2章 人工选择',
            index: i,
          ),
      ];
    });
    await pumpMaterialShell(
      t,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          compact: true,
          hideCurrentSourceResult: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final type in SourceSortType.values) {
      await t.tap(find.byTooltip('排序方式'));
      await t.pumpAndSettle();
      await t.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<SourceSortType>,
          type.displayName,
        ),
      );
      await t.pumpAndSettle();
      expect(provider.sortType, type);
    }
    for (final value in [!provider.onlyShowValid, provider.onlyShowValid]) {
      await t.tap(find.byTooltip('筛选条件'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '只看已校验结果'));
      await t.pumpAndSettle();
      expect(provider.onlyShowValid, value);
    }
    final query = find.byKey(const ValueKey('change-source-filter-query'));
    final candidate = find.byKey(const ValueKey('change-source-action-目标书源'));
    await t.enterText(query, '不存在的词');
    await t.pumpAndSettle();
    expect(candidate, findsNothing);
    await t.tap(find.byIcon(CupertinoIcons.xmark_circle_fill));
    await t.pumpAndSettle();
    expect(candidate, findsOneWidget);
    await t.tap(find.byTooltip('刷新结果'));
    await t.pumpAndSettle();
    expect(candidate, findsOneWidget);
    await t.tap(candidate.hitTestable());
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('改选章节'));
    await t.tap(find.text('改选章节'));
    await t.pumpAndSettle();
    await t.tap(find.text('2 · 第2章 人工选择'));
    await t.pumpAndSettle();
    expect(find.text('目录第 2 项 · 第2章 人工选择'), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(provider.currentBook?.origin, currentBook.origin);
  });

  testWidgets('达到批次上限即可继续搜索，不等慢源、不重复请求或突破并发上限', (t) async {
    provider = ChangeSourceProvider(
      bookRepository: mockBookRepository,
      bookSourceRepository: mockBookSourceRepository,
      chapterRepository: mockChapterRepository,
      chapterCacheRepository: mockChapterCacheRepository,
      bookSourceService: mockBookSourceService,
      getSourceSettings: () => const SourceSettings(
        maxSearchConcurrent: 2,
        searchResultBatchSize: 1,
      ),
    );
    final sources = [
      currentSource,
      targetSource,
      for (var i = 1; i <= 2; i++)
        BookSource(bookSourceUrl: 'https://$i.example', bookSourceName: '候选$i'),
    ];
    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => sources);
    final slow = Completer<List<SearchBook>>();
    final calls = <BookSource>[];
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
      calls.add(source);
      if (source == currentSource) return slow.future;
      return [
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/book',
          name: currentBook.name,
          author: currentBook.author,
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
        ),
      ];
    });
    await pumpMaterialShell(
      t,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(book: currentBook, compact: true),
      ),
    );
    await t.pump();
    final more = find.byKey(const ValueKey('change-source-load-more'));
    for (final count in [2, 3]) {
      expect(calls, sources.take(count));
      expect(t.widget<TextButton>(more).enabled, isTrue);
      await t.tap(more);
      await t.pump();
    }
    expect(calls, sources);
    slow.complete([
      SearchBook(
        bookUrl: currentBook.bookUrl,
        name: currentBook.name,
        author: currentBook.author,
        origin: currentSource.bookSourceUrl,
        originName: currentSource.bookSourceName,
      ),
    ]);
    await t.pumpAndSettle();
    expect(find.text('已搜索 4/4'), findsOneWidget);
    expect(more, findsNothing);
    expect(
      provider.searchResults.map((r) => r.origin),
      unorderedEquals(sources.map((s) => s.bookSourceUrl)),
    );
  });

  testWidgets('停止搜索后不会接纳旧结果，空态重新搜索能恢复候选', (t) async {
    final pending = Completer<List<SearchBook>>();
    int calls = 0;
    var allowResults = false;
    final result = SearchBook(
      bookUrl: 'https://source.b.example/book/restarted',
      name: currentBook.name,
      author: currentBook.author,
      origin: targetSource.bookSourceUrl,
      originName: targetSource.bookSourceName,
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
      calls++;
      if (!allowResults) return pending.future;
      final source = invocation.positionalArguments.first as BookSource;
      return source.bookSourceUrl == targetSource.bookSourceUrl ? [result] : [];
    });
    await pumpMaterialShell(
      t,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          compact: true,
          hideCurrentSourceResult: true,
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(provider.isSearching, isTrue);
    expect(calls, greaterThan(0));
    await t.tap(find.byTooltip('停止搜索'));
    await t.pump();
    expect(provider.isSearching, isFalse);
    pending.complete([result]);
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('change-source-action-目标书源')),
      findsNothing,
    );
    allowResults = true;
    final previousCalls = calls;
    await t.tap(find.text('重新搜索'));
    await t.pumpAndSettle();
    expect(calls, greaterThan(previousCalls));
    expect(
      find.byKey(const ValueKey('change-source-action-目标书源')),
      findsOneWidget,
    );
  });

  for (final phase in ['搜索', '目录']) {
    testWidgets('单源$phase超时不影响其他候选的目录数量', (t) async {
      if (phase == '搜索') {
        when(
          mockBookSourceService.searchBook(
            currentSource,
            any,
            author: anyNamed('author'),
            timeout: anyNamed('timeout'),
            cancelToken: anyNamed('cancelToken'),
            maxResults: anyNamed('maxResults'),
            page: anyNamed('page'),
            searchId: anyNamed('searchId'),
          ),
        ).thenAnswer((call) async {
          (call.namedArguments[#cancelToken] as CancelToken).cancel('timeout');
          return [];
        });
      } else {
        when(
          mockBookSourceService.getChapterList(
            currentSource,
            any,
            timeout: anyNamed('timeout'),
            cancelToken: anyNamed('cancelToken'),
          ),
        ).thenAnswer((call) async {
          (call.namedArguments[#cancelToken] as CancelToken).cancel('timeout');
          return [];
        });
      }
      await pumpMaterialShell(
        t,
        child: ChangeNotifierProvider.value(
          value: provider,
          child: ChangeSourcePanel(
            book: currentBook,
            hideCurrentSourceResult: true,
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('1 章'), findsOneWidget);
      expect(find.byTooltip('刷新结果'), findsOneWidget);
    });
  }

  testWidgets('重开换源面板补全中断的目录，旧请求不能覆盖新数量', (t) async {
    final old = Completer<List<BookChapter>>();
    var calls = 0;
    when(
      mockBookSourceService.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((call) async {
      if (++calls == 1) return old.future;
      final book = call.positionalArguments[1] as Book;
      return [
        BookChapter(bookUrl: book.bookUrl, url: '1', title: '第一章', index: 0),
      ];
    });
    Future<void> open() async {
      await pumpMaterialShell(
        t,
        child: ChangeNotifierProvider.value(
          value: provider,
          child: ChangeSourcePanel(
            book: currentBook,
            hideCurrentSourceResult: true,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await open();
    expect(find.text('正在读取目录'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await open();
    old.complete([]);
    await t.pumpAndSettle();
    expect(find.text('1 章'), findsOneWidget);
    final result = provider.searchResults.singleWhere(
      (r) => r.origin == targetSource.bookSourceUrl,
    );
    expect(await provider.getChapterList(result), hasLength(1));
    expect(calls, 2);
  });

  testWidgets('无详情规则直接读目录，失败后只重试该候选，不触发切换', (tester) async {
    var attempts = 0;
    when(
      mockBookSourceService.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((call) async {
      if (++attempts == 1) return [];
      final book = call.positionalArguments[1] as Book;
      return [
        BookChapter(bookUrl: book.bookUrl, url: '1', title: '第一章', index: 0),
      ];
    });
    await pumpMaterialShell(
      tester,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          hideCurrentSourceResult: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试读取目录'));
    await tester.pumpAndSettle();
    expect(find.text('1 章'), findsOneWidget);
    expect(find.text('确认换源'), findsNothing);
    expect(attempts, 2);
    verifyNever(
      mockBookSourceService.getBookInfo(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    );
  });

  testWidgets('目录未加载完成时仍展示切换按钮', (tester) async {
    final chapterListCompleter = Completer<List<BookChapter>>();
    try {
      resetFoundationDebugVars();
      when(
        mockBookSourceService.getChapterList(
          any,
          any,
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer((_) => chapterListCompleter.future);

      await pumpMaterialShell(
        tester,
        child: ChangeNotifierProvider<ChangeSourceProvider>.value(
          value: provider,
          child: ChangeSourcePanel(book: currentBook),
        ),
        withScaffold: false,
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('目标书源'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('change-source-action-目标书源')),
        findsOneWidget,
      );
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      expect(debugPrint, same(binding.debugPrintOverride));
      expect(debugDefaultTargetPlatformOverride, isNull);
      expect(debugDoublePrecision, isNull);
      expect(debugBrightnessOverride, isNull);
    } finally {
      if (!chapterListCompleter.isCompleted) {
        chapterListCompleter.complete(<BookChapter>[]);
      }
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('换源先确认，交给阅读器前不报告定位成功', (tester) async {
    Book? changedBook;
    final readerOpen = Completer<void>();
    try {
      resetFoundationDebugVars();
      await pumpMaterialShell(
        tester,
        child: ChangeNotifierProvider<ChangeSourceProvider>.value(
          value: provider,
          child: ChangeSourcePanel(
            book: currentBook,
            onSourceChanged: (book) async {
              changedBook = book;
              await readerOpen.future;
            },
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      await tester.tap(find.text('目标书源'));
      await tester.pumpAndSettle();
      expect(find.text('确认换源'), findsOneWidget);
      expect(changedBook, isNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      verifyNever(
        mockBookRepository.commitSourceChange(
          any,
          any,
          any,
          any,
          any,
          canCommit: anyNamed('canCommit'),
        ),
      );
      await tester.tap(find.text('目标书源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认切换'));
      await tester.pumpAndSettle();
      expect(find.text('确认章节正文'), findsNothing);
      expect(find.textContaining('已定位'), findsNothing);
      expect(find.textContaining('换源成功'), findsNothing);
      readerOpen.completeError(StateError('章节加载失败'));
      await tester.pumpAndSettle();
      expect(find.textContaining('章节加载失败'), findsOneWidget);
      expect(find.textContaining('换源成功'), findsNothing);

      expect(changedBook, isNotNull);
      expect(changedBook!.origin, targetSource.bookSourceUrl);
      expect(find.text('书源详情'), findsNothing);
    } finally {
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('等待读取进度时筛选结果清空，仍能确认已选择的书源', (tester) async {
    final snapshot = Completer<Book>();
    Book? selected;
    await pumpMaterialShell(
      tester,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          beforeSourceChange: () => snapshot.future,
          onSourceChanged: (book) async => selected = book,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标书源'));
    await tester.pump();
    await tester.enterText(find.byType(EditableText), '无匹配');
    await tester.pumpAndSettle();
    expect(find.text('目标书源'), findsNothing);

    snapshot.complete(currentBook);
    await tester.pumpAndSettle();
    expect(find.text('确认切换'), findsOneWidget);
    await tester.tap(find.text('确认切换'));
    await tester.pumpAndSettle();
    expect(selected?.origin, targetSource.bookSourceUrl);
  });

  testWidgets('同 URL 换源采用书架刷新后的阅读进度，并按新目录映射章节', (tester) async {
    final snapshot = Completer<Book>();
    var shelfBook = currentBook;
    Book? changedBook;
    var finished = false;
    final body = Completer<String?>();
    when(
      mockBookSourceService.probeChapterContent(
        targetSource,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer(
      (_) async => (content: await body.future, saveVariables: null),
    );
    when(
      mockBookRepository.getBookByUrl(currentBook.bookUrl),
    ).thenAnswer((_) async => shelfBook);
    when(mockBookRepository.insertOrUpdateBook(any)).thenAnswer((_) async {});
    when(
      mockBookSourceService.searchBook(
        targetSource,
        any,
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
          bookUrl: currentBook.bookUrl,
          name: currentBook.name,
          author: currentBook.author,
          origin: targetSource.bookSourceUrl,
          originName: targetSource.bookSourceName,
        ),
      ],
    );
    when(
      mockBookSourceService.getChapterList(
        any,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer(
      (_) async => [
        for (final (index, title) in ['序言', '第1章 开始', '第2章 相遇'].indexed)
          BookChapter(
            bookUrl: currentBook.bookUrl,
            url: '${currentBook.bookUrl}/$index',
            title: title,
            index: index,
          ),
      ],
    );

    try {
      resetFoundationDebugVars();
      await pumpMaterialShell(
        tester,
        withScaffold: false,
        child: ChangeNotifierProvider<ChangeSourceProvider>.value(
          value: provider,
          child: ChangeSourcePanel(
            book: currentBook,
            beforeSourceChange: () => snapshot.future,
            onSourceChanged: (book) async => changedBook = book,
            onSourceChangeAborted: () => finished = true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      await tester.tap(find.text('目标书源'));
      await tester.pumpAndSettle();
      expect(find.text('确认换源'), findsNothing);
      expect(changedBook, isNull);
      shelfBook = currentBook.copyWith(
        durChapterIndex: 1,
        durChapterPos: 83,
        durChapterTitle: '第2章 相遇',
      );
      snapshot.complete(currentBook);
      await tester.pumpAndSettle();
      expect(find.text('目录第 3 项 · 第2章 相遇'), findsOneWidget);
      await tester.tap(find.text('确认切换'));
      await tester.pump();
      verifyNever(
        mockBookRepository.commitSourceChange(
          any,
          any,
          any,
          any,
          any,
          canCommit: anyNamed('canCommit'),
        ),
      );
      verifyNever(mockChapterRepository.deleteChaptersByBookUrl(any));
      verifyNever(mockChapterCacheRepository.deleteAllBookCacheFiles(any));
      expect(changedBook, isNull);
      body.complete('目标源第2章正文');
      await tester.pumpAndSettle();
      expect(find.text('确认章节正文'), findsNothing);
      verify(
        mockBookRepository.commitSourceChange(
          any,
          any,
          any,
          any,
          any,
          canCommit: anyNamed('canCommit'),
        ),
      ).called(1);
      verify(
        mockChapterCacheRepository.writeOnlineChapter(any, any, '目标源第2章正文'),
      ).called(1);
      expect(changedBook?.bookUrl, currentBook.bookUrl);
      expect(changedBook?.durChapterIndex, 2);
      expect(changedBook?.durChapterPos, 0);
      expect(finished, isFalse);
      final validated =
          verify(
                mockBookSourceService.probeChapterContent(
                  targetSource,
                  any,
                  captureAny,
                  nextChapterUrl: anyNamed('nextChapterUrl'),
                  timeout: anyNamed('timeout'),
                ),
              ).captured.single
              as BookChapter;
      expect(validated.url, '${currentBook.bookUrl}/2');
      expect(validated.title, '第2章 相遇');
    } finally {
      if (!snapshot.isCompleted) snapshot.complete(currentBook);
      if (!body.isCompleted) body.complete(null);
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('详情页换源沿用全局倒序，同名章节映射到倒序后的序号', (tester) async {
    SharedPreferences.setMockInitialValues({
      'read_config': jsonEncode(
        ReadConfig.defaultConfig.copyWith(reverseToc: true).toJson(),
      ),
    });
    when(
      mockBookSourceService.getChapterList(
        any,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer(
      (_) async => [
        for (final (i, title) in ['第1章 开始', '第2章 继续'].indexed)
          BookChapter(
            bookUrl: 'https://source.b.example/book/123',
            url: '/$i',
            index: i,
            title: title,
          ),
      ],
    );
    Book? changed;
    await pumpMaterialShell(
      tester,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          onPrepareReader: (book, chapters, body) async {
            expect(chapters.map((chapter) => chapter.title), [
              '第2章 继续',
              '第1章 开始',
            ]);
            expect(chapters[book.durChapterIndex].index, 1);
            expect(book.durChapterPos, 0);
            expect(body, '目标章节正文');
          },
          onSourceChanged: (book) async {
            changed = book;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标书源'));
    await tester.pumpAndSettle();
    expect(find.text('目录第 2 项 · 第1章 开始'), findsOneWidget);
    await tester.tap(find.text('确认切换'));
    await tester.pumpAndSettle();
    expect(changed?.durChapterIndex, 1);
    expect(changed?.durChapterTitle, '第1章 开始');
    expect(changed?.durChapterPos, 0);
  });

  testWidgets('提交后缓存失败且关闭面板时仍交付新书源', (tester) async {
    final writeStarted = Completer<void>();
    final finishWrite = Completer<void>();
    Book? opened;
    var aborted = false;
    when(
      mockChapterCacheRepository.writeOnlineChapter(any, any, any),
    ).thenAnswer((_) {
      writeStarted.complete();
      return finishWrite.future;
    });
    await pumpMaterialShell(
      tester,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          beforeSourceChange: () async => currentBook,
          onSourceChanged: (book) async => opened = book,
          onSourceChangeAborted: () => aborted = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标书源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认切换'));
    await tester.pump();
    expect(writeStarted.isCompleted, isTrue);
    expect(opened, isNull);

    await tester.pumpWidget(const MaterialApp(home: Text('阅读器')));
    finishWrite.completeError(StateError('cache write failed after commit'));
    await tester.pumpAndSettle();

    expect(opened?.origin, targetSource.bookSourceUrl);
    expect(aborted, isFalse);
    expect(find.text('阅读器'), findsOneWidget);
  });

  testWidgets('弱匹配要求确认目录位置，取消可保留原来的阅读位置', (tester) async {
    await pumpMaterialShell(
      tester,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          beforeSourceChange: () async => currentBook.copyWith(
            durChapterTitle: '未命名章节',
            durChapterIndex: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标书源'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请核对目录位置'), findsOneWidget);
    expect(find.text('确认此位置并切换'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(provider.currentBook?.origin, currentBook.origin);
    verifyNever(
      mockBookRepository.commitSourceChange(
        any,
        any,
        any,
        any,
        any,
        canCommit: anyNamed('canCommit'),
      ),
    );
  });

  testWidgets('阅读器准备失败时保留原书并恢复阅读进度跟踪', (tester) async {
    var aborted = false;
    await pumpMaterialShell(
      tester,
      withScaffold: false,
      child: ChangeNotifierProvider.value(
        value: provider,
        child: ChangeSourcePanel(
          book: currentBook,
          beforeSourceChange: () async => currentBook,
          onPrepareReader: (book, chapters, body) async {
            expect(book.durChapterPos, 0);
            expect(chapters[book.durChapterIndex].index, book.durChapterIndex);
            expect(body.trim(), isNotEmpty);
            throw StateError('分页失败');
          },
          onSourceChanged: (_) async => fail('打开了准备失败的书源'),
          onSourceChangeAborted: () => aborted = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标书源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认切换'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('分页失败'),
      ),
      findsOneWidget,
    );
    expect(aborted, isTrue);
    expect(provider.currentBook?.origin, currentBook.origin);
    verifyNever(
      mockBookRepository.commitSourceChange(
        any,
        any,
        any,
        any,
        any,
        canCommit: anyNamed('canCommit'),
      ),
    );
    verifyNever(mockChapterCacheRepository.writeOnlineChapter(any, any, any));
  });

  testWidgets('确认换源后直接打开登录页，取消保留原书', (tester) async {
    var aborted = false;
    var opened = false;
    when(
      mockBookSourceService.probeChapterContent(
        targetSource,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer((_) async => (content: '　　请登录后阅读', saveVariables: null));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ChangeSourcePanel(
            book: currentBook,
            beforeSourceChange: () async => currentBook,
            onSourceChanged: (_) async => opened = true,
            onSourceChangeAborted: () => aborted = true,
          ),
        ),
        GoRoute(
          path: AppRouter.sourceLogin,
          builder: (_, _) =>
              Scaffold(appBar: AppBar(title: const Text('书源登录页'))),
        ),
      ],
    );
    addTearDown(router.dispose);
    try {
      resetFoundationDebugVars();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<BookSourceRepository>.value(
              value: mockBookSourceRepository,
            ),
            ChangeNotifierProvider<ChangeSourceProvider>.value(value: provider),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      await tester.tap(find.text('目标书源'));
      await tester.pumpAndSettle();
      expect(find.text('书源登录页'), findsNothing);
      await tester.tap(find.text('确认切换'));
      await tester.pumpAndSettle();
      expect(find.text('书源登录页'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(provider.needsLoginException, isNull);
      expect(provider.currentBook?.origin, currentBook.origin);
      expect(opened, isFalse);
      expect(aborted, isTrue);
      verifyNever(mockChapterCacheRepository.writeOnlineChapter(any, any, any));
    } finally {
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('目标正文失败时不打开新书并恢复阅读进度跟踪', (tester) async {
    var opened = false;
    var aborted = false;
    when(
      mockBookSourceService.probeChapterContent(
        targetSource,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer((_) async => throw StateError('目标正文请求失败'));

    try {
      resetFoundationDebugVars();
      await pumpMaterialShell(
        tester,
        withScaffold: false,
        child: ChangeNotifierProvider<ChangeSourceProvider>.value(
          value: provider,
          child: ChangeSourcePanel(
            book: currentBook,
            beforeSourceChange: () async => currentBook,
            onSourceChanged: (_) async => opened = true,
            onSourceChangeAborted: () => aborted = true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      await tester.tap(find.text('目标书源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认切换'));
      await tester.pumpAndSettle();

      expect(find.text('换源失败'), findsOneWidget);
      expect(find.textContaining('目标正文请求失败'), findsWidgets);
      expect(opened, isFalse);
      expect(aborted, isTrue);
      expect(provider.currentBook?.origin, currentBook.origin);
      verifyNever(mockChapterCacheRepository.deleteAllBookCacheFiles(any));
    } finally {
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('异步换源失败只关闭进度对话框不退出换源页', (tester) async {
    final chapterListCompleter = Completer<List<BookChapter>>();
    final navigatorKey = GlobalKey<NavigatorState>();
    try {
      resetFoundationDebugVars();
      when(
        mockBookSourceService.getChapterList(
          any,
          any,
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer((_) => chapterListCompleter.future);

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Text('root-sentinel')),
        ),
      );
      unawaited(
        navigatorKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => ChangeNotifierProvider<ChangeSourceProvider>.value(
              value: provider,
              child: Scaffold(body: ChangeSourcePanel(book: currentBook)),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('目标书源'));
      await tester.pump();
      expect(find.text('正在查找对应章节…'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('正在查找对应章节…'), findsNothing);
      expect(find.text('目标书源'), findsOneWidget);

      chapterListCompleter.complete(<BookChapter>[]);
      await tester.pumpAndSettle();

      expect(find.text('root-sentinel'), findsNothing);
      expect(find.text('目标书源'), findsOneWidget);
      expect(find.text('无法获取新书源的章节列表'), findsNothing);
    } finally {
      if (!chapterListCompleter.isCompleted) {
        chapterListCompleter.complete(<BookChapter>[]);
      }
      resetFoundationDebugVars();
      await tester.pumpAndSettle();
    }
  });
}
