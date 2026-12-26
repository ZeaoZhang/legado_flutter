import 'dart:async';

import 'package:dio/dio.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/explore/explore_result_page.dart';
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/explore_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('分页令牌失效只显示配置指引，不引导网页登录', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.com',
      bookSourceName: '令牌书源',
    );
    const rule = ExploreKind(title: 'Discovery', url: '/books');
    final results = _Results(source, rule)
      ..needsLoginException = NeedsLoginException.tokenExpired(
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        authErrorCode: 4005,
        authErrorMessage: '认证失败',
        message: '令牌已过期',
      );
    addTearDown(results.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<ExploreProvider>.value(
        value: results,
        child: MaterialApp(
          home: ExploreResultPage(source: source, rule: rule),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Book A'), findsOneWidget);
    expect(find.textContaining('请更新书源配置'), findsOneWidget);
    expect(find.text('登录书源以继续加载'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('discovery offers explicit browser verification and can cancel', (
    tester,
  ) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.com',
      bookSourceName: '验证书源',
    );
    const rule = ExploreKind(title: 'Discovery', url: '/books');
    final results = _Results(source, rule)
      ..books.clear()
      ..needsLoginException = NeedsLoginException(
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        domain: 'example.com',
        cookieKey: 'cf_clearance',
        loginUrl: 'https://example.com/books',
        message: '站点要求进行人机验证',
      );
    addTearDown(results.dispose);
    Map<String, dynamic>? loginArgs;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ExploreResultPage(source: source, rule: rule),
        ),
        GoRoute(
          path: AppRouter.sourceLogin,
          builder: (_, state) {
            loginArgs = state.extra! as Map<String, dynamic>;
            return Scaffold(appBar: AppBar(title: const Text('验证网页')));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<ExploreProvider>.value(
        value: results,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('验证网页'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('打开网页验证'));
    await tester.pumpAndSettle();
    expect(find.text('验证网页'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(loginArgs?['loginUrl'], 'https://example.com/books');
    expect(loginArgs?['forceWebView'], isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('打开网页验证'), findsOneWidget);
  });

  testWidgets(
    'an unreadable discovery book keeps the error on its details route',
    (tester) async {
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
      );
      const rule = ExploreKind(title: 'Discovery', url: '/books');
      final results = _Results(source, rule);
      addTearDown(results.dispose);
      final selected = results.books.first.copyWith(
        origin: source.bookSourceUrl,
      );
      final service = _FailingToc();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ExploreProvider>.value(value: results),
            Provider<BookRepository>.value(value: _MissingBook()),
            Provider<BookSourceRepository>.value(value: _SingleSource(source)),
            Provider<ChapterRepository>.value(value: _NoChapters()),
            Provider<BookSourceService>.value(value: service),
          ],
          child: MaterialApp(
            home: ExploreResultPage(source: source, rule: rule),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Book A'))).push(
        MaterialPageRoute<void>(
          builder: (_) => BookInfoPage.fromSearchResult(selected),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('试读'));
      await tester.pumpAndSettle();
      expect(find.textContaining('章节元素中没有有效的章节名称'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('章节元素中没有有效的章节名称'), findsNothing);
      expect(find.text('Book B').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('pending add only disables that book and WebFile has no add', (
    tester,
  ) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.com',
      bookSourceName: 'Source',
    );
    const rule = ExploreKind(title: 'Discovery', url: '/books');
    final results = _Results(source, rule);
    final repository = _PendingLookup();
    final database = DatabaseService.instance;
    final sources = _NoSources();
    final shelf = BookshelfProvider(databaseService: database);
    addTearDown(results.dispose);
    addTearDown(shelf.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ExploreProvider>.value(value: results),
          ChangeNotifierProvider.value(value: shelf),
          Provider<BookRepository>.value(value: repository),
          Provider<BookSourceRepository>.value(value: sources),
          Provider.value(value: ChapterRepository(databaseService: database)),
          Provider.value(value: BookSourceService(sources)),
        ],
        child: MaterialApp(
          home: ExploreResultPage(source: source, rule: rule),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> openMenu(String name) async {
      await tester.longPress(find.text(name));
      await tester.pumpAndSettle();
    }

    Future<void> closeMenu() async {
      Navigator.of(tester.element(find.text('书籍详情'))).pop();
      await tester.pumpAndSettle();
    }

    final add = find.widgetWithText(ListTile, '加入书架');
    await openMenu('Book A');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(repository.lookups, ['https://example.com/a']);

    await openMenu('Book A');
    expect(tester.widget<ListTile>(add).onTap, isNull);
    await closeMenu();

    await openMenu('Book B');
    expect(tester.widget<ListTile>(add).onTap, isNotNull);
    await closeMenu();

    await openMenu('WebFile');
    expect(add, findsNothing);
    expect(find.text('书籍详情'), findsOneWidget);
    expect(find.text('分享书籍'), findsOneWidget);
    await closeMenu();

    repository.first.complete(Book(bookUrl: 'https://example.com/a'));
    await tester.pumpAndSettle();
    expect(find.text('已在书架'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    RuleJsExecutor.instance.dispose();
  });
}

class _Results extends ChangeNotifier implements ExploreProvider {
  _Results(this.currentSource, this.currentRule);

  @override
  final BookSource currentSource;
  @override
  final ExploreKind currentRule;
  @override
  final books = [
    SearchBook(bookUrl: 'https://example.com/a', name: 'Book A'),
    SearchBook(bookUrl: 'https://example.com/b', name: 'Book B'),
    SearchBook(
      bookUrl: 'https://example.com/file',
      name: 'WebFile',
      origin: 'https://example.com',
      type: BookType.file,
    ),
  ];

  @override
  NeedsLoginException? needsLoginException;
  @override
  String? get errorMessage => needsLoginException?.message;
  @override
  UserFriendlyError? get userFriendlyError => null;
  @override
  bool get isLoading => false;
  @override
  bool get isLoadingMore => false;
  @override
  bool get hasMore => false;
  @override
  bool get canAutoLoadMore => false;

  @override
  Future<void> selectSource(BookSource source) async {}
  @override
  Future<void> selectRule(ExploreKind rule) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PendingLookup extends BookRepository {
  final first = Completer<Book?>();
  final lookups = <String>[];

  @override
  Future<Book?> getBookByUrl(String bookUrl) {
    lookups.add(bookUrl);
    return first.future;
  }
}

class _MissingBook extends Fake implements BookRepository {
  @override
  Future<Book?> getBookByUrl(String bookUrl) async => null;
}

class _SingleSource extends Fake implements BookSourceRepository {
  _SingleSource(this.source);
  final BookSource source;

  @override
  Future<BookSource?> getBookSourceByUrl(String url) async => source;
}

class _NoChapters extends Fake implements ChapterRepository {
  @override
  Future<List<BookChapter>> getChaptersByBookUrl(
    String url, {
    String? orderBy,
  }) async => [];
}

class _FailingToc extends Fake implements BookSourceService {
  @override
  Future<Book?> getBookInfo(
    BookSource source,
    String bookUrl, {
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async => Book(
    bookUrl: bookUrl,
    name: 'Book A',
    author: 'Author',
    origin: source.bookSourceUrl,
    tocUrl: '$bookUrl/toc',
  );

  @override
  Future<List<BookChapter>> getChapterList(
    BookSource source,
    Book book, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) async => throw const FormatException('章节元素中没有有效的章节名称');
}

class _NoSources extends BookSourceRepository {
  @override
  Future<BookSource?> getBookSourceByUrl(String url) async => null;
}
