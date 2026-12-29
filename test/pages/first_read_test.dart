import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/pages/bookshelf/bookshelf_main_page.dart';
import 'package:legado_ios/pages/main/main_screen.dart';
import 'package:legado_ios/pages/welcome/local_reading_sample.dart';
import 'package:legado_ios/pages/welcome/welcome_page.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../test_utils/test_environment.dart';

void main() {
  testWidgets('空书架取消导入不打开阅读器，选书后刷新并打开该书', (tester) async {
    final shelf = _Shelf();
    final imported = _book('导入的书');
    await _pumpShelf(tester, shelf, imported: imported);
    expect(find.text('暂无书籍'), findsOneWidget);
    expect(find.text('试读《把月亮寄到下游》'), findsOneWidget);
    expect(find.text('从文件导入'), findsNothing);
    expect(find.text('搜书'), findsNothing);

    Future<void> openImport() async {
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导入书籍'));
      await tester.pumpAndSettle();
    }

    await openImport();
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消选择'));
    await tester.pumpAndSettle();
    expect(find.byType(BookshelfMainPage), findsOneWidget);

    await openImport();
    await tester.pumpAndSettle();
    await tester.tap(find.text('选中书籍'));
    await tester.pumpAndSettle();
    expect(find.text('正在阅读：导入的书（已在书架）'), findsOneWidget);
  });

  testWidgets('空书架的搜书入口直接打开搜索', (tester) async {
    await _pumpShelf(tester, _Shelf());
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜书入口'), findsOneWidget);
  });

  testWidgets('书架标签页按系统返回先退出多选', (tester) async {
    final shelf = _Shelf(books: [_book('跨章阅读')]);
    await _pumpShelf(tester, shelf, tabs: true);
    await tester.longPress(find.text('跨章阅读'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择'));
    await tester.pumpAndSettle();
    expect(shelf.selectedCount, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shelf.isSelecting, isFalse);
    expect(shelf.selectedCount, 0);
    expect(find.text('再按一次退出应用'), findsNothing);
  });

  testWidgets('root reader pop updates the nested Cupertino shelf tab', (
    tester,
  ) async {
    final book = _book('跨章阅读');
    final shelf = _Shelf(books: [book]);
    await _pumpShelf(tester, shelf, tabs: true);
    expect(find.text('最近阅读'), findsNothing);
    await tester.tap(find.text(book.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交阅读进度'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('读至第1章'), findsOneWidget);
    expect(shelf.books.single.durChapterTitle, '读到这里');
  });

  testWidgets('首读已有书源直接进入导入，返回时显示书架', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await _pumpShelf(tester, _Shelf(), welcome: true);

    final action = find.text('已有书源');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('书源导入入口'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(BookshelfMainPage), findsOneWidget);
    expect(find.byType(WelcomePage), findsNothing);
  });

  testWidgets('首读导入返回书籍后进入阅读器，返回时显示书架', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await _pumpShelf(tester, _Shelf(), imported: _book('导入的书'), welcome: true);

    await tester.tap(find.text('从文件导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选中书籍'));
    await tester.pumpAndSettle();
    expect(find.text('正在阅读：导入的书（已在书架）'), findsOneWidget);
    await tester.tap(find.text('提交阅读进度'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(BookshelfMainPage), findsOneWidget);
    expect(find.byType(WelcomePage), findsNothing);
    expect(find.text('导入的书'), findsOneWidget);
  });

  testWidgets(
    'failed sample import stays on welcome; retry persists sample and completion',
    (tester) async {
      final database = DatabaseService.instance;
      final previousPathProvider = PathProviderPlatform.instance;
      final (environment, db) = (await tester.runAsync(() async {
        final environment = await TestEnvironment.setup();
        final db = await databaseFactory.openDatabase(
          '${environment.supportDir.path}/first_read.sqlite',
        );
        await database.recreateSchemaForTest(db);
        await database.setTestDatabase(db);
        return (environment, db);
      }))!;
      addTearDown(() async {
        database.clearTestDatabase();
        await db.close();
        PathProviderPlatform.instance = previousPathProvider;
        await environment.tearDown();
      });
      final books = BookRepository(databaseService: database);
      final chapters = ChapterRepository(databaseService: database);
      final parser = _FailFirstSampleParse();
      final shelf = _Shelf(
        loadStored: () => books.getBooksWithFilter(origin: 'local'),
      );
      await _pumpShelf(
        tester,
        shelf,
        welcome: true,
        sampleBooks: books,
        sampleChapters: chapters,
        sampleParser: parser,
      );

      final action = find.text('试读《把月亮寄到下游》');
      final prefs = await SharedPreferences.getInstance();
      Future<void> startSample() async {
        await tester.ensureVisible(action);
        await tester.runAsync(() => tester.tap(action));
      }

      await startSample();
      await _pumpUntilVisible(tester, find.text('暂时无法继续，请重试'));
      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.byType(BookshelfMainPage), findsNothing);
      await prefs.reload();
      expect(prefs.getBool('onboarding_completed'), isNull);
      expect(
        await tester.runAsync(() => books.getBooksWithFilter(origin: 'local')),
        isEmpty,
      );

      await startSample();
      const title = LocalReadingSample.title;
      await _pumpUntilVisible(tester, find.text('正在阅读：$title（已在书架）'));
      await prefs.reload();
      expect(prefs.getBool('onboarding_completed'), isTrue);
      await tester.runAsync(() async {
        final persisted = await books.getBooksWithFilter(origin: 'local');
        final sample = persisted.single;
        expect(sample.name, title);
        expect(await chapters.getChapterCount(sample.bookUrl), greaterThan(0));
        final file = await FileService().resolveBookFile(sample.bookUrl);
        expect(await file.readAsString(), contains('第一章 河边的信'));
      });

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsNothing);
      expect(find.byType(BookshelfMainPage), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      GoRouter.of(
        tester.element(find.byType(BookshelfMainPage)),
      ).go(AppRouter.welcome);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsNothing);
      expect(find.text(title), findsOneWidget);
    },
  );

  testWidgets('returning from the local sample shows its committed progress', (
    tester,
  ) async {
    const title = LocalReadingSample.title;
    final sample = Book(
      bookUrl: 'books/$title.txt',
      name: title,
      author: '阅读示例',
      originName: '$title.txt',
    );
    final setup = await tester.runAsync(() async {
      final environment = await TestEnvironment.setup();
      final file = await FileService().resolveBookFile(sample.bookUrl);
      await file.parent.create(recursive: true);
      await file.writeAsString('示例正文');
      return (environment, _SampleChapters());
    });
    final (environment, chapters) = setup!;
    addTearDown(environment.tearDown);
    final shelf = _Shelf(books: [sample]);
    await _pumpShelf(
      tester,
      shelf,
      sampleBooks: _SampleBooks(sample),
      sampleChapters: chapters,
      welcome: true,
    );
    final sampleAction = find.text('试读《把月亮寄到下游》');
    await tester.ensureVisible(sampleAction);
    expect(sampleAction.hitTestable(), findsOneWidget);

    await tester.runAsync(() async {
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: sampleAction,
              matching: find.bySubtype<FilledButton>(),
            ),
          )
          .onPressed!();
      await chapters.checked.future.timeout(const Duration(seconds: 3));
      // Let the sample action finish its remaining real-zone continuations
      // before advancing fake frame time for the navigation transition.
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('正在阅读：$title（已在书架）'), findsOneWidget);
    await tester.tap(find.text('提交阅读进度'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('空组可回全部，分组菜单不改变书架顺序', (tester) async {
    final first = _book('较早阅读', readTime: 1);
    final recent = _book('刚刚阅读', readTime: 2);
    final shelf = _Shelf(books: [first, recent], group: 8);
    await _pumpShelf(tester, shelf);

    expect(find.text('从文件导入'), findsNothing);
    await tester.tap(find.byTooltip('书架分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '全部'));
    await tester.pumpAndSettle();
    expect(find.text('最近阅读'), findsNothing);
    expect(find.text('刚刚阅读'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('较早阅读')).dx,
      lessThan(tester.getTopLeft(find.text('刚刚阅读')).dx),
    );
    await tester.tap(find.byTooltip('书架分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '空组'));
    await tester.pumpAndSettle();
    expect(find.text('此分组没有书籍'), findsOneWidget);
    expect(find.text('查看全部'), findsNothing);
    expect(find.text('刚刚阅读'), findsNothing);
  });
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  // File and SQLite work runs outside fake time; advance frames between I/O turns.
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(finder, findsOneWidget);
  await tester.pumpAndSettle();
}

class _FailFirstSampleParse extends TxtParser {
  bool _shouldFail = true;

  @override
  Future<Book> parseBook(File file) async {
    if (_shouldFail) {
      _shouldFail = false;
      throw const FormatException('Injected sample parse failure');
    }
    return super.parseBook(file);
  }
}

Book _book(String name, {int readTime = 0}) => Book(
  bookUrl: 'https://example.com/$name',
  name: name,
  durChapterTime: readTime,
);

Future<void> _pumpShelf(
  WidgetTester tester,
  _Shelf shelf, {
  Book? imported,
  BookRepository? sampleBooks,
  ChapterRepository? sampleChapters,
  TxtParser? sampleParser,
  bool welcome = false,
  bool tabs = false,
}) async {
  final groups = _Groups();
  final router = GoRouter(
    initialLocation: welcome ? AppRouter.welcome : AppRouter.home,
    redirect: welcome
        ? (_, state) async {
            final prefs = await SharedPreferences.getInstance();
            final completed = prefs.getBool('onboarding_completed') ?? false;
            if (!completed && state.uri.path != AppRouter.welcome) {
              return AppRouter.welcome;
            }
            if (completed && state.uri.path == AppRouter.welcome) {
              return AppRouter.home;
            }
            return null;
          }
        : null,
    routes: [
      GoRoute(
        path: AppRouter.home,
        builder: (_, _) =>
            tabs ? const MainScreen() : const BookshelfMainPage(),
      ),
      GoRoute(path: AppRouter.welcome, builder: (_, _) => const WelcomePage()),
      GoRoute(
        path: AppRouter.search,
        builder: (_, _) => const Scaffold(body: Text('搜书入口')),
      ),
      GoRoute(
        path: AppRouter.sourceImportExport,
        builder: (_, _) =>
            Scaffold(appBar: AppBar(), body: const Text('书源导入入口')),
      ),
      GoRoute(
        path: AppRouter.import,
        builder: (context, _) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () => context.pop(),
                child: const Text('取消选择'),
              ),
              TextButton(
                onPressed: () {
                  shelf.stored = [imported!];
                  context.pop(imported);
                },
                child: const Text('选中书籍'),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: AppRouter.mediaReader,
        builder: (context, state) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              context.pushReplacement(AppRouter.reading, extra: state.extra);
            }
          });
          return const Scaffold();
        },
      ),
      GoRoute(
        path: AppRouter.reading,
        builder: (_, state) {
          final book = state.extra as Book;
          final status = shelf.books.contains(book) ? '已在书架' : '未在书架';
          return Scaffold(
            appBar: AppBar(),
            body: Column(
              children: [
                Text('正在阅读：${book.name}（$status）'),
                TextButton(
                  onPressed: () {
                    shelf.stored = [
                      for (final stored in shelf.stored)
                        if (stored.bookUrl == book.bookUrl)
                          stored.copyWith(
                            durChapterTime: 3,
                            durChapterTitle: '读到这里',
                          )
                        else
                          stored,
                    ];
                  },
                  child: const Text('提交阅读进度'),
                ),
              ],
            ),
          );
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(shelf.dispose);
  addTearDown(groups.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        if (tabs) ChangeNotifierProvider(create: (_) => AppProvider()),
        ChangeNotifierProvider<BookshelfProvider>.value(value: shelf),
        ChangeNotifierProvider<BookGroupProvider>.value(value: groups),
        if (sampleBooks != null) ...[
          Provider<BookRepository>.value(value: sampleBooks),
          Provider<ChapterRepository>.value(value: sampleChapters!),
          Provider<TxtParser>.value(value: sampleParser ?? TxtParser()),
        ],
      ],
      child: MaterialApp.router(routerConfig: router, theme: ThemeData.dark()),
    ),
  );
  await tester.pumpAndSettle();
}

class _SampleBooks extends BookRepository {
  _SampleBooks(this.sample) : super(databaseService: DatabaseService.instance);

  final Book sample;

  @override
  Future<List<Book>> getBooksWithFilter({
    int? groupId,
    String? origin,
    int? type,
    String? keyword,
    String? orderBy,
  }) async => [sample];
}

class _SampleChapters extends ChapterRepository {
  _SampleChapters() : super(databaseService: DatabaseService.instance);

  final checked = Completer<void>();

  @override
  Future<int> getChapterCount(String bookUrl) async {
    checked.complete();
    return 1;
  }
}

class _Shelf extends BookshelfProvider {
  _Shelf({
    List<Book> books = const [],
    int group = BookGroup.idAll,
    this.loadStored,
  }) : stored = books,
       _group = group,
       _visible = group == BookGroup.idAll ? books : const [],
       super(databaseService: DatabaseService.instance);

  final Future<List<Book>> Function()? loadStored;
  List<Book> stored;
  List<Book> _visible;
  int _group;

  @override
  List<Book> get books => _visible;

  @override
  int get currentGroupId => _group;

  @override
  Future<void> loadBooks() async {
    // Seed the shelf from the successful import. Subsequent provider reloads
    // in the route harness use its in-memory snapshot, as in the other tests.
    if (loadStored != null && stored.isEmpty) stored = await loadStored!();
    _visible = _group == BookGroup.idAll ? stored : const [];
    notifyListeners();
  }

  @override
  Future<void> switchGroup(int groupId) async {
    _group = groupId;
    await loadBooks();
  }
}

class _Groups extends BookGroupProvider {
  _Groups() : super(databaseService: DatabaseService.instance);

  @override
  List<BookGroup> get groups => const [BookGroup(groupId: 8, groupName: '空组')];

  @override
  Future<void> loadGroups() async {}
}
