import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:mockito/mockito.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_book_result.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import '../test_utils/source_change_mocks.dart';

void main() {
  late MockBookRepository mockBookRepository;
  late MockBookSourceRepository mockBookSourceRepository;
  late MockChapterRepository mockChapterRepository;
  late MockChapterCacheRepository mockChapterCacheRepository;
  late SourceSettings sourceSettings;
  late MockBookSourceService mockBookSourceService;
  late ChangeSourceProvider provider;

  final targetSource = BookSource(
    bookSourceUrl: 'https://source.b.example',
    bookSourceName: '目标书源',
    ruleBookInfo: BookInfoRule(tocUrl: 'a@href'),
  );

  const targetBookUrl = 'https://source.b.example/book/123';

  final oldBook = Book(
    bookUrl: 'https://source.a.example/book/123',
    origin: 'https://source.a.example',
    originName: '原书源',
    name: '测试书籍',
    author: '测试作者',
    totalChapterNum: 20,
    durChapterIndex: 0,
    durChapterTitle: '第1章 开始',
    durChapterPos: 66,
  );

  final resolvedBook = Book(
    bookUrl: targetBookUrl,
    tocUrl: 'https://source.b.example/book/123/toc',
    origin: targetSource.bookSourceUrl,
    originName: targetSource.bookSourceName,
    name: oldBook.name,
    author: oldBook.author,
    latestChapterTitle: '第2章 继续',
    latestChapterTime: 100,
  );

  final targetSearchResult = SearchBookResult.fromSearchBook(
    SearchBook(
      bookUrl: targetBookUrl,
      name: oldBook.name,
      author: oldBook.author,
      origin: targetSource.bookSourceUrl,
      originName: targetSource.bookSourceName,
      tocUrl: '',
      latestChapterTitle: '第2章 继续',
    ),
    similarity: 1,
  );

  final targetChapters = <BookChapter>[
    BookChapter(
      bookUrl: targetBookUrl,
      url: 'https://source.b.example/book/123/ch1',
      title: '第1章 开始',
      index: 0,
    ),
    BookChapter(
      bookUrl: targetBookUrl,
      url: 'https://source.b.example/book/123/ch2',
      title: '第2章 继续',
      index: 1,
    ),
  ];

  final sameSourceResult = SearchBookResult.fromSearchBook(
    SearchBook(
      bookUrl: oldBook.bookUrl,
      name: oldBook.name,
      author: oldBook.author,
      origin: oldBook.origin,
      originName: oldBook.originName,
      latestChapterTitle: '原书源最新章',
    ),
    similarity: 0.95,
    chapterCount: 20,
    tocLoaded: true,
  );

  final validAlternativeResult = SearchBookResult.fromSearchBook(
    SearchBook(
      bookUrl: targetBookUrl,
      name: oldBook.name,
      author: oldBook.author,
      origin: targetSource.bookSourceUrl,
      originName: targetSource.bookSourceName,
      latestChapterTitle: '第2章 继续',
    ),
    similarity: 0.92,
    chapterCount: 28,
    sourceScore: 10,
    tocLoaded: true,
  );

  final invalidAlternativeResult = SearchBookResult.fromSearchBook(
    SearchBook(
      bookUrl: 'https://source.c.example/book/123',
      name: oldBook.name,
      author: oldBook.author,
      origin: 'https://source.c.example',
      originName: '未校验书源',
      latestChapterTitle: '未知',
    ),
    similarity: 0.88,
    chapterCount: 0,
    sourceScore: 5,
    tocLoaded: false,
  );

  setUp(() async {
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
    mockBookSourceService = MockBookSourceService();

    provider = ChangeSourceProvider(
      bookRepository: mockBookRepository,
      bookSourceRepository: mockBookSourceRepository,
      chapterRepository: mockChapterRepository,
      chapterCacheRepository: mockChapterCacheRepository,
      bookSourceService: mockBookSourceService,
      getSourceSettings: () => sourceSettings,
    );
    sourceSettings = const SourceSettings(changeSourceTimeout: 15);

    when(
      mockBookRepository.getBookByUrl(oldBook.bookUrl),
    ).thenAnswer((_) async => null);
    when(
      mockBookRepository.getBookByUrl(targetBookUrl),
    ).thenAnswer((_) async => null);

    when(
      mockBookSourceRepository.getBookSourceByUrl(targetSource.bookSourceUrl),
    ).thenAnswer((_) async => targetSource);

    when(
      mockBookSourceService.getBookInfo(
        targetSource,
        targetBookUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((_) async => resolvedBook);

    when(
      mockBookSourceService.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((_) async => targetChapters);

    when(
      mockChapterCacheRepository.readOnlineChapter(any, any),
    ).thenAnswer((_) async => null);
    when(
      mockChapterCacheRepository.deleteAllBookCacheFiles(oldBook.bookUrl),
    ).thenAnswer((_) async => 0);

    when(
      mockChapterRepository.deleteChaptersByBookUrl(targetBookUrl),
    ).thenAnswer((_) async => 1);
    when(
      mockChapterRepository.deleteChaptersByBookUrl(oldBook.bookUrl),
    ).thenAnswer((_) async => 1);
    when(
      mockChapterRepository.insertOrUpdateChapters(any),
    ).thenAnswer((_) async {});

    when(
      mockBookSourceService.probeChapterContent(
        targetSource,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    ).thenAnswer((_) async => (content: '目标章节正文', saveVariables: null));

    await provider.initWithBook(oldBook);
  });

  test('搜索返回详情地址时按详情规则解析真实目录并传递书籍变量', () async {
    final source = targetSource.copyWith(
      ruleBookInfo: BookInfoRule(tocUrl: 'a@href'),
    );
    when(
      mockBookSourceRepository.getBookSourceByUrl(targetSource.bookSourceUrl),
    ).thenAnswer((_) async => source);
    when(
      mockBookSourceService.getBookInfo(
        source,
        targetBookUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((_) async => resolvedBook.copyWith(variable: '{"id":123}'));
    when(
      mockBookSourceService.getChapterList(
        source,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((call) async {
      final book = call.positionalArguments[1] as Book;
      return book.tocUrl == resolvedBook.tocUrl && book.variable == '{"id":123}'
          ? targetChapters
          : [];
    });
    final candidate = targetSearchResult.copyWith(
      searchBook: targetSearchResult.searchBook.copyWith(tocUrl: targetBookUrl),
    );
    expect(await provider.getChapterList(candidate), targetChapters);
  });

  test('搜索带来的目录地址解析为空，按详情新地址补全', () async {
    final stale = targetSearchResult.copyWith(
      searchBook: targetSearchResult.searchBook.copyWith(
        tocUrl: '$targetBookUrl/stale',
      ),
    );
    when(
      mockBookSourceService.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((call) async {
      final book = call.positionalArguments[1] as Book;
      if (book.tocUrl == resolvedBook.tocUrl) return targetChapters;
      throw const BookSourceParseException(message: '目录为空', phase: 'toc');
    });
    expect(await provider.getChapterList(stale), targetChapters);
  });

  test('详情解析失败时仍能从书籍地址直接读到目录', () async {
    when(
      mockBookSourceService.getBookInfo(
        targetSource,
        targetBookUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenThrow(
      const BookSourceParseException(message: '缺少书名', phase: 'bookInfo'),
    );
    expect(await provider.getChapterList(targetSearchResult), targetChapters);
  });

  test('连续加载长目录后保留所有数量，早期完整目录按需重取', () async {
    sourceSettings = const SourceSettings(
      searchResultBatchSize: 3,
      maxSearchConcurrent: 1,
    );
    final sources = [
      for (var i = 0; i < 30; i++)
        BookSource(bookSourceUrl: 'https://$i.example', bookSourceName: '候选$i'),
    ];
    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => sources);
    when(mockBookSourceRepository.getBookSourceByUrl(any)).thenAnswer(
      (call) async => sources.singleWhere(
        (s) => s.bookSourceUrl == call.positionalArguments.first,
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
    ).thenAnswer((call) async {
      final source = call.positionalArguments.first as BookSource;
      return [
        targetSearchResult.searchBook.copyWith(
          origin: source.bookSourceUrl,
          originName: source.bookSourceName,
          bookUrl: '${source.bookSourceUrl}/book',
          tocUrl: '${source.bookSourceUrl}/toc',
        ),
      ];
    });
    final loads = <String>[];
    when(
      mockBookSourceService.getChapterList(
        any,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((call) async {
      final book = call.positionalArguments[1] as Book;
      loads.add(book.origin);
      return List.generate(
        1500,
        (i) => BookChapter(
          bookUrl: book.bookUrl,
          url: '${book.bookUrl}/$i',
          title: '第$i章',
          index: i,
        ),
      );
    });
    await provider.searchBook();
    for (var batch = 1; batch < 10; batch++) {
      await Future.wait([
        provider.loadMoreSources(),
        provider.loadMoreSources(),
      ]);
      expect(provider.searchProgress, (batch + 1) * 3);
    }
    await Future<void>.delayed(Duration.zero);
    expect(loads, sources.map((s) => s.bookSourceUrl));
    expect(
      provider.searchResults.map((r) => r.chapterCount),
      everyElement(1500),
    );
    final earliest = provider.searchResults.singleWhere(
      (r) => r.origin == sources.first.bookSourceUrl,
    );
    expect(await provider.getChapterList(earliest), hasLength(1500));
    expect(loads.where((origin) => origin == earliest.origin), hasLength(2));
  });

  test('已预加载目录后执行换源，不应重复请求目录', () async {
    final firstLoad = await provider.getChapterList(targetSearchResult);
    expect(firstLoad, isNotNull);
    expect(firstLoad, hasLength(2));

    final changedBook = await provider.changeSource(targetSearchResult);
    expect(changedBook, isNotNull);
    expect(
      changedBook!.bookUrl,
      TrialBookUrl.scoped(targetBookUrl, targetSource.bookSourceUrl),
    );
    expect(changedBook.totalChapterNum, 2);

    verify(
      mockBookSourceService.getBookInfo(
        targetSource,
        targetBookUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).called(1);

    verify(
      mockBookSourceService.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).called(1);
  });

  test('试读换源不覆盖目标书架进度或使用其地址写入缓存', () async {
    final shelved = resolvedBook.copyWith(
      durChapterIndex: 1,
      durChapterPos: 42,
    );
    when(
      mockBookRepository.getBookByUrl(targetBookUrl),
    ).thenAnswer((_) async => shelved);

    expect(await provider.changeSource(targetSearchResult), isNull);
    expect(provider.errorMessage, contains('目标书籍已在书架'));
    expect(provider.currentBook?.origin, oldBook.origin);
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

  test('逆序阅读验证实际定位的章节及其下一章', () async {
    final changed = await provider.changeSource(
      targetSearchResult,
      readerBook: oldBook.copyWith(durChapterTitle: '第2章 继续'),
      reverseToc: true,
    );

    expect(changed?.durChapterIndex, 0);
    expect(changed?.durChapterPos, 0);
    final target =
        verify(
              mockBookSourceService.probeChapterContent(
                targetSource,
                any,
                captureAny,
                nextChapterUrl: targetChapters.first.url,
                timeout: anyNamed('timeout'),
              ),
            ).captured.single
            as BookChapter;
    expect(target.url, targetChapters.last.url);
    expect(target.index, 0);
  });

  for (final body in [
    null,
    '　　502 Bad Gateway',
    '<h1>503 Service Unavailable</h1><hr>nginx',
    '　　请登录后阅读',
    '<form><input type="password"></form>',
    '本章暂无内容',
    '　 \n',
    ' {"comic_id":42,"comic_chapter":[]}',
    '[{"chapter_id":17}]',
    '<img src="[broken]">',
    "<img src='[broken]'>",
  ]) {
    test('目标正文不可读时保留原书架、目录和缓存 ($body)', () async {
      var variablesSaved = false;
      when(
        mockBookRepository.getBookByUrl(oldBook.bookUrl),
      ).thenAnswer((_) async => oldBook);
      when(
        mockBookRepository.getBookByUrl(targetBookUrl),
      ).thenAnswer((_) async => null);
      when(mockBookRepository.insertOrUpdateBook(any)).thenAnswer((_) async {});
      when(mockBookRepository.deleteBook(any)).thenAnswer((_) async => 1);
      when(
        mockBookSourceService.probeChapterContent(
          targetSource,
          any,
          any,
          nextChapterUrl: anyNamed('nextChapterUrl'),
          timeout: anyNamed('timeout'),
        ),
      ).thenAnswer(
        (_) async =>
            (content: body, saveVariables: () => variablesSaved = true),
      );
      await provider.initWithBook(oldBook);

      var prepared = false;
      expect(
        await provider.changeSource(
          targetSearchResult,
          onPrepareReader: (_, _, _) async {
            prepared = true;
          },
        ),
        isNull,
      );
      expect(provider.errorMessage, contains('正文'));
      expect(prepared, isFalse);
      final login =
          body == '　　请登录后阅读' || body == '<form><input type="password"></form>';
      expect(
        provider.needsLoginException?.bookSourceUrl,
        login ? targetSource.bookSourceUrl : null,
      );
      expect(variablesSaved, isFalse);
      expect(provider.currentBook?.origin, oldBook.origin);
      expect(provider.currentBook?.durChapterPos, 66);
      verifyNever(mockChapterCacheRepository.writeOnlineChapter(any, any, any));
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
      verifyNever(mockBookRepository.deleteBook(any));
      verifyNever(mockChapterRepository.deleteChaptersByBookUrl(any));
      verifyNever(mockChapterCacheRepository.deleteAllBookCacheFiles(any));
    });
  }

  for (final body in [
    '[序章] 正文',
    '<img src="https://example.test/1.jpg">',
    '屏幕显示“502 Bad Gateway”，他转身离开。',
    '“请登录后阅读。”她念出了提示。',
  ]) {
    test('合法括号正文或图片正文仍可按章换源 ($body)', () async {
      when(
        mockBookSourceService.probeChapterContent(
          targetSource,
          any,
          any,
          nextChapterUrl: anyNamed('nextChapterUrl'),
          timeout: anyNamed('timeout'),
        ),
      ).thenAnswer((_) async => (content: body, saveVariables: null));
      final changed = await provider.changeSource(targetSearchResult);
      expect(changed?.origin, targetSearchResult.origin);
      expect(changed?.durChapterPos, 0);
      verify(
        mockChapterCacheRepository.writeOnlineChapter(any, any, body),
      ).called(1);
    });
  }

  test('目录越界时建议第一章，取消后不取正文、不写入', () async {
    final result = await provider.changeSource(
      targetSearchResult,
      readerBook: oldBook.copyWith(durChapterIndex: 19, durChapterTitle: '尾声'),
      reviewAlignment: (alignment) async {
        expect(alignment.match, ChapterMatch.first);
        expect(alignment.suggestedIndex, 0);
        return null;
      },
    );
    expect(result, isNull);
    expect(provider.currentBook?.origin, oldBook.origin);
    expect(provider.currentBook?.durChapterPos, oldBook.durChapterPos);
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
    verifyNever(mockChapterCacheRepository.deleteAllBookCacheFiles(any));
    verifyNever(
      mockBookSourceService.probeChapterContent(
        any,
        any,
        any,
        nextChapterUrl: anyNamed('nextChapterUrl'),
        timeout: anyNamed('timeout'),
      ),
    );
  });

  test('选章期间断开后即使返回确认也不提交同 URL 换源', () async {
    final decision = Completer<int?>();
    final previewOpened = Completer<void>();
    var routeActive = true;
    final sameUrlTarget = SearchBookResult.fromSearchBook(
      SearchBook(
        bookUrl: oldBook.bookUrl,
        name: oldBook.name,
        author: oldBook.author,
        origin: targetSource.bookSourceUrl,
        tocUrl: 'target-toc',
      ),
      similarity: 1,
    );
    when(
      mockBookSourceService.getBookInfo(
        targetSource,
        oldBook.bookUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).thenAnswer((_) async => resolvedBook.copyWith(bookUrl: oldBook.bookUrl));
    final switching = provider.changeSource(
      sameUrlTarget,
      canCommit: () => routeActive,
      reviewAlignment: (_) {
        previewOpened.complete();
        return decision.future;
      },
    );
    await Future.any([previewOpened.future, switching]);
    expect(previewOpened.isCompleted, isTrue, reason: provider.errorMessage);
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
    routeActive = false;
    decision.complete(0);
    expect(await switching, isNull);
    expect(provider.currentBook?.origin, oldBook.origin);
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

  for (final commits in [false, true]) {
    test('正文变量仅在提交成功后保存 ($commits)', () async {
      final commitStarted = Completer<void>();
      final finishCommit = Completer<bool>();
      var saves = 0;
      when(
        mockBookSourceService.probeChapterContent(
          targetSource,
          any,
          any,
          nextChapterUrl: anyNamed('nextChapterUrl'),
          timeout: anyNamed('timeout'),
        ),
      ).thenAnswer(
        (_) async => (
          content: '目标章节正文',
          saveVariables: () {
            saves++;
          },
        ),
      );
      when(
        mockBookRepository.commitSourceChange(
          any,
          any,
          any,
          any,
          any,
          canCommit: anyNamed('canCommit'),
        ),
      ).thenAnswer((_) {
        commitStarted.complete();
        return finishCommit.future;
      });

      final switching = provider.changeSource(targetSearchResult);
      await commitStarted.future;
      expect(saves, 0);
      finishCommit.complete(commits);
      final changed = await switching;
      expect(changed?.origin, commits ? targetSearchResult.origin : null);
      expect(saves, commits ? 1 : 0);
    });
  }

  test('确认换源后缓存失败仍交付已提交的新书源', () async {
    when(
      mockChapterCacheRepository.writeOnlineChapter(any, any, any),
    ).thenThrow(StateError('disk unavailable'));
    final changed = await provider.changeSource(
      targetSearchResult,
      reviewAlignment: (alignment) async => alignment.suggestedIndex,
    );
    expect(changed?.origin, targetSearchResult.origin);
    expect(provider.currentBook?.origin, targetSearchResult.origin);
    verifyNever(mockChapterCacheRepository.deleteAllBookCacheFiles(any));
  });

  for (final (label, title, index, expected) in [
    ('章名优先于序号', '  第2章 继续  ', 0, 1),
    ('序号越界仍先匹配章名', '第2章 继续', 19, 1),
    ('未标章号时不使用相似度改选', '开始！', 1, 1),
    ('章节名变动仍按正文标注的章号定位', '第1章 开始！', 1, 0),
    ('章名为空使用原序号', '', 1, 1),
    ('原序号越界回到第一章而非末章', '无同名', 2, 0),
    ('负序号回到第一章', '无同名', -1, 0),
  ]) {
    test('换源：$label，正文不同从章首开始', () async {
      final changed = await provider.changeSource(
        targetSearchResult,
        reviewAlignment: (alignment) async => alignment.suggestedIndex,
        readerBook: oldBook.copyWith(
          durChapterTitle: title,
          durChapterIndex: index,
        ),
      );
      expect(changed?.durChapterIndex, expected);
      expect(changed?.durChapterTitle, targetChapters[expected].title);
      expect(changed?.durChapterPos, 0);
      verifyNever(mockChapterCacheRepository.readOnlineChapter(any, any));
    });
  }

  for (final (scenario, order, oldTitle, expected, reverse) in [
    ('纯倒序', [4, 3, 2, 1], '第二章 原版', 2, false),
    ('置顶最新章后正序', [5, 4, 1, 2, 3], '第3章 原版', 4, false),
    ('置顶最新章后倒序', [4, 5, 3, 2, 1], '第3章 原版', 2, false),
    ('置顶后手动反转', [5, 4, 1, 2, 3], '第2章 原版', 1, true),
    ('倒序无同名同号回第一章', [4, 3, 2, 1], '第99章 结局', 3, false),
  ]) {
    test('换源：$scenario，验证目标 URL 与实际目录位置', () async {
      when(
        mockBookSourceService.getChapterList(
          targetSource,
          any,
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer(
        (_) async => [
          for (final (i, n) in order.indexed)
            BookChapter(
              bookUrl: targetBookUrl,
              url: '$targetBookUrl/$n',
              title: '第$n章 新版',
              index: i,
            ),
        ],
      );
      final changed = await provider.changeSource(
        targetSearchResult,
        reverseToc: reverse,
        reviewAlignment: (alignment) async => alignment.suggestedIndex,
        readerBook: oldBook.copyWith(
          durChapterTitle: oldTitle,
          durChapterIndex: 1,
        ),
      );
      final displayed = reverse ? order.reversed.toList() : order;
      expect(changed?.durChapterIndex, expected);
      expect(changed?.durChapterTitle, '第${displayed[expected]}章 新版');
      expect(changed?.durChapterPos, 0);
      final target =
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
      expect(target.url, '$targetBookUrl/${displayed[expected]}');
    });
  }

  for (final reverse in [false, true]) {
    test('置顶与完整目录同名但链接不同，优先完整目录原链接（倒序 $reverse）', () async {
      final chapters = [
        targetChapters.last.copyWith(url: '/pinned/2'),
        ...targetChapters,
      ];
      when(
        mockBookSourceService.getChapterList(
          targetSource,
          any,
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer((_) async => chapters);
      final changed = await provider.changeSource(
        targetSearchResult,
        reverseToc: reverse,
        readerBook: oldBook.copyWith(
          durChapterTitle: targetChapters.last.title,
        ),
      );
      expect(changed?.totalChapterNum, 3);
      expect(changed?.durChapterIndex, reverse ? 0 : 2);
      final target =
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
      expect(target.url, targetChapters.last.url);
    });
  }

  for (final reverse in [false, true]) {
    test('独立卷头下同名章节按旧卷定位，无卷信息须确认（倒序 $reverse）', () async {
      final rows = [
        for (final (i, title) in ['第一卷', '第1章', '第二卷', '第1章'].indexed)
          BookChapter(
            bookUrl: targetBookUrl,
            url: '$targetBookUrl/$i',
            title: title,
            isVolume: i.isEven,
            index: i,
          ),
      ];
      when(
        mockBookSourceService.getChapterList(
          targetSource,
          any,
          timeout: anyNamed('timeout'),
          cancelToken: anyNamed('cancelToken'),
        ),
      ).thenAnswer((_) async => rows);
      final old = oldBook.copyWith(
        durChapterTitle: '第1章',
        durChapterIndex: reverse ? 2 : 1,
      );
      expect(
        await provider.changeSource(
          targetSearchResult,
          readerBook: old,
          reverseToc: reverse,
        ),
        isNull,
      );
      when(
        mockChapterRepository.getChaptersByBookUrl(
          TrialBookUrl.scoped(old.bookUrl, old.origin),
        ),
      ).thenAnswer((_) async => rows);
      final changed = await provider.changeSource(
        targetSearchResult,
        readerBook: old,
        reverseToc: reverse,
      );
      expect(changed?.durChapterIndex, reverse ? 2 : 1);
    });
  }

  test('手动选章覆盖自动推荐并从章首阅读', () async {
    final changed = await provider.changeSource(
      targetSearchResult,
      reviewAlignment: (alignment) async {
        expect(alignment.match, ChapterMatch.title);
        expect(alignment.suggestedIndex, 0);
        return 1;
      },
    );
    expect(changed?.durChapterIndex, 1);
    expect(changed?.durChapterPos, 0);
  });

  test('同一书源目录并发请求应复用进行中的任务', () async {
    final results = await Future.wait([
      provider.getChapterList(targetSearchResult),
      provider.getChapterList(targetSearchResult),
    ]);

    expect(results[0], isNotNull);
    expect(results[1], isNotNull);
    expect(results[0], same(results[1]));

    verify(
      mockBookSourceService.getBookInfo(
        targetSource,
        targetBookUrl,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).called(1);

    verify(
      mockBookSourceService.getChapterList(
        targetSource,
        any,
        timeout: anyNamed('timeout'),
        cancelToken: anyNamed('cancelToken'),
      ),
    ).called(1);
  });

  test('换源聚合搜索遇到登录失败仍继续其他书源', () async {
    final loginSource = BookSource(
      bookSourceUrl: 'https://login-required.example',
      bookSourceName: '需登录书源',
    );
    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => [loginSource, targetSource]);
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
      if (source.bookSourceUrl == loginSource.bookSourceUrl) {
        throw NeedsLoginException(
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          domain: Uri.parse(source.bookSourceUrl).host,
          cookieKey: 'session',
          message: 'missing session cookie',
        );
      }
      return [targetSearchResult.searchBook];
    });

    await provider.searchBook(forceRefresh: true);

    expect(provider.isSearching, isFalse);
    expect(provider.errorMessage, isNull);
    expect(provider.searchResults, hasLength(1));
    expect(provider.searchResults.single.origin, targetSource.bookSourceUrl);
  });

  test('停止后重新搜索不得合并已取消会话的迟到结果', () async {
    final slowSource = BookSource(
      bookSourceUrl: 'https://slow.example',
      bookSourceName: '慢速书源',
    );
    final freshSource = BookSource(
      bookSourceUrl: 'https://fresh.example',
      bookSourceName: '新会话书源',
    );

    final freshResult = SearchBook(
      bookUrl: 'https://fresh.example/book/123',
      name: oldBook.name,
      author: oldBook.author,
      origin: freshSource.bookSourceUrl,
      originName: freshSource.bookSourceName,
    );
    final slowSearch = Completer<List<SearchBook>>();
    var activeSources = <BookSource>[slowSource];

    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => activeSources);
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
      final source = invocation.positionalArguments.first as BookSource;
      if (source.bookSourceUrl == slowSource.bookSourceUrl) {
        return slowSearch.future;
      }
      return Future.value([freshResult]);
    });

    final cancelledSearch = provider.searchBook();
    await Future<void>.delayed(Duration.zero);
    provider.stopSearch();

    activeSources = [freshSource];
    await provider.searchBook(forceRefresh: true);
    expect(provider.searchResults, hasLength(1));
    expect(provider.searchResults.single.origin, freshSource.bookSourceUrl);

    slowSearch.complete([
      SearchBook(
        bookUrl: 'https://slow.example/book/123',
        name: oldBook.name,
        author: oldBook.author,
        origin: slowSource.bookSourceUrl,
        originName: slowSource.bookSourceName,
      ),
    ]);
    await cancelledSearch;

    expect(provider.isSearching, isFalse);
    expect(provider.searchResults, hasLength(1));
    expect(provider.searchResults.single.origin, freshSource.bookSourceUrl);
  });

  test('换源搜索使用至少五秒的单源超时', () async {
    sourceSettings = const SourceSettings(changeSourceTimeout: 3);
    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => [targetSource]);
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
    ).thenAnswer((_) async => <SearchBook>[]);

    await provider.searchBook();

    verify(
      mockBookSourceService.searchBook(
        targetSource,
        oldBook.name,
        author: oldBook.author,
        timeout: const Duration(seconds: 5),
        cancelToken: anyNamed('cancelToken'),
        maxResults: anyNamed('maxResults'),
        page: anyNamed('page'),
        searchId: anyNamed('searchId'),
      ),
    ).called(1);
  });

  test('隐藏相同书源后重新搜索，应过滤当前书源结果', () async {
    final allSources = <BookSource>[
      BookSource(
        bookSourceUrl: oldBook.origin,
        bookSourceName: oldBook.originName,
      ),
      targetSource,
    ];

    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => allSources);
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
      if (source.bookSourceUrl == oldBook.origin) {
        return [sameSourceResult.searchBook];
      }
      return [validAlternativeResult.searchBook];
    });

    await provider.searchBook();
    expect(provider.searchResults, hasLength(2));
    expect(
      provider.searchResults.map((result) => result.origin),
      containsAll(<String>[oldBook.origin, targetSource.bookSourceUrl]),
    );
    expect(provider.hideSameSource, isFalse);

    provider.setHideSameSource(true);
    await Future<void>.delayed(Duration.zero);

    expect(provider.hideSameSource, isTrue);
    expect(provider.searchResults, hasLength(2));

    provider.setHideSameSource(false);
    await Future<void>.delayed(Duration.zero);

    expect(provider.hideSameSource, isFalse);
    expect(provider.searchResults.length, greaterThanOrEqualTo(2));
    expect(
      provider.searchResults.map((result) => result.origin),
      containsAll(<String>[oldBook.origin, targetSource.bookSourceUrl]),
    );
  });

  test('只显示有效源开关应只影响展示过滤，不应触发重新搜索', () async {
    when(
      mockBookSourceService.getEnabledSources(),
    ).thenAnswer((_) async => [targetSource]);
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
      (_) async => [
        validAlternativeResult.searchBook,
        invalidAlternativeResult.searchBook,
      ],
    );

    await provider.searchBook();
    expect(provider.searchResults, hasLength(2));

    provider.setOnlyShowValid(true);

    expect(provider.onlyShowValid, isTrue);
    expect(provider.searchResults, hasLength(2));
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
    ).called(1);
  });
}
