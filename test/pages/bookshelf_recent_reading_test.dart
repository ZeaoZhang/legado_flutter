import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/pages/bookshelf/bookshelf_main_page.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/book_reading_label.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/widgets/common/book_cover_card.dart';
import 'package:provider/provider.dart';

void main() {
  final lastRead = DateTime(2026, 5, 7, 18, 30).millisecondsSinceEpoch;

  test('书架简短进度优先使用书源给出的章号，忽略分卷占位', () {
    final book = Book(
      bookUrl: 'https://example.org/novel',
      durChapterIndex: 3,
      durChapterTitle: '第三章 雨夜',
    );
    expect(book.readingPositionLabel(compact: true), '读至第3章');
  });

  testWidgets('书架直接打开书籍并恢复保存的位置', (tester) async {
    final recent = Book(
      bookUrl: 'https://example.invalid/recent',
      name: '最新阅读',
      durChapterTitle: '云层之上',
      durChapterTime: lastRead,
      durChapterIndex: 3,
      durChapterPos: 316,
      totalChapterNum: 20,
    );
    final (shelf, router) = await _showShelf(tester, [
      Book(
        bookUrl: 'https://example.invalid/older',
        name: '较早阅读',
        durChapterTime: lastRead + 1,
      ),
      recent,
    ]);

    expect(find.text('最近阅读'), findsNothing);
    expect(find.text(recent.name), findsOneWidget);
    expect(
      tester
          .widgetList<BookCoverCard>(find.byType(BookCoverCard))
          .map((card) => card.title),
      [recent.name, '较早阅读'],
    );
    expect(find.text('读至第4章'), findsOneWidget);
    expect(find.text('读至第1章'), findsNothing, reason: '加入书架也会设置时间戳');
    await tester.tap(find.text(recent.name));
    await tester.pumpAndSettle();
    expect(find.text('${recent.bookUrl} / 3 / 316'), findsOneWidget);
    expect(shelf.readerReloads, 0);

    router.pop();
    await tester.pumpAndSettle();
    expect(shelf.readerReloads, 1);
    expect(find.text('读至第5章'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表视图'));
    await tester.pumpAndSettle();
    expect(find.text('读至 · 下一章'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(recent.name)).dy,
      lessThan(tester.getTopLeft(find.text('较早阅读')).dy),
    );
    await tester.tap(find.text(recent.name));
    await tester.pumpAndSettle();
    expect(find.text('${recent.bookUrl} / 4 / 12'), findsOneWidget);
  });

  testWidgets('列表将阅读位置和书源更新分开，未开读的书不显示进度', (tester) async {
    await _showShelf(tester, [
      Book(
        bookUrl: 'local-1',
        name: '旧书店',
        durChapterTitle: '引子',
        durChapterPos: 120,
        latestChapterTitle: '归来',
        totalChapterNum: 4,
        lastCheckCount: 2,
      ),
      Book(bookUrl: 'local-2', name: '新书', durChapterTime: lastRead),
    ]);
    expect(find.text('读至第1章'), findsOneWidget);
    expect(find.text('有更新'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表视图'));
    await tester.pumpAndSettle();
    expect(find.text('读至 · 引子'), findsOneWidget);
    expect(find.text('未读 3 章'), findsOneWidget);
    expect(find.text('最新 · 归来'), findsOneWidget);
    expect(find.textContaining('读至'), findsOneWidget);
  });

  testWidgets('桌面宽屏不把书籍都挤进一行，书架保持居中', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _showShelf(tester, [
      for (int i = 0; i < 12; i++) Book(bookUrl: 'local-$i', name: '第$i本'),
    ]);
    final cards = find.byType(BookCoverCard);
    expect(tester.getSize(cards.first).width, greaterThanOrEqualTo(128));
    expect(
      tester.getTopLeft(cards.last).dy,
      greaterThan(tester.getTopLeft(cards.first).dy),
    );
    expect(tester.getCenter(find.byType(CustomScrollView)).dx, closeTo(640, 1));
  });

  testWidgets('窄屏双倍字号下进度与更新提示都可读', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _showShelf(tester, [
      Book(
        bookUrl: 'local-1',
        name: '长夜微光',
        author: '周砚',
        durChapterIndex: 11,
        totalChapterNum: 38,
      ),
      Book(bookUrl: 'local-2', name: '群山以北', author: '林远舟', lastCheckCount: 2),
    ]);
    for (final label in ['读至第12章', '林远舟', '有更新']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
    }
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表视图'));
    await tester.pumpAndSettle();
    final unread = tester.renderObject<RenderParagraph>(find.text('未读 26 章'));
    expect(unread.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('网格书籍为独立的可点击、可长按读屏按钮', (tester) async {
    await _showShelf(tester, [
      Book(bookUrl: 'local.txt', name: '月亮船', author: '林间'),
      Book(bookUrl: 'another.txt', name: '渡口'),
    ]);
    final card = find.byType(BookCoverCard).first;
    final node = tester.getSemantics(card);
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    expect(node.label, contains('月亮船'));
    expect(node.label, contains('林间'));
    expect(node.label, isNot(contains('渡口')));
    expect(node.rect.size, tester.getSize(card));
  });

  testWidgets('长按本地书隐藏在线操作，在线文本书可进入对应的缓存详情', (tester) async {
    final online = Book(
      bookUrl: 'https://example.invalid/a',
      origin: 'https://example.invalid',
      name: '在线书',
    );
    await _showShelf(tester, [
      Book(bookUrl: 'books/local.txt', name: '本地书'),
      online,
    ]);

    await tester.longPress(find.text('本地书'));
    await tester.pumpAndSettle();
    expect(find.text('换源'), findsNothing);
    expect(find.text('缓存'), findsNothing);
    expect(find.text('分组'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('在线书'));
    await tester.pumpAndSettle();
    expect(find.text('换源'), findsOneWidget);
    await tester.tap(find.text('缓存'));
    await tester.pumpAndSettle();
    expect(find.text('缓存详情 ${online.bookUrl}'), findsOneWidget);
  });

  testWidgets('关闭分组菜单后不会重新加载阅读进度', (tester) async {
    final (shelf, _) = await _showShelf(tester, [
      Book(bookUrl: 'test-book', name: '书架书籍'),
    ]);
    await tester.tap(find.byTooltip('书架分组'));
    await tester.pumpAndSettle();
    expect(find.text('小说'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '小说'));
    await tester.pumpAndSettle();
    expect(shelf.currentGroupId, 1);
    expect(shelf.readerReloads, 0);
  });
}

Future<(_Shelf, GoRouter)> _showShelf(
  WidgetTester tester,
  List<Book> books,
) async {
  final shelf = _Shelf(books);
  final groups = _Groups();
  final router = GoRouter(
    initialLocation: AppRouter.home,
    routes: [
      GoRoute(
        path: AppRouter.home,
        builder: (_, _) => const BookshelfMainPage(),
      ),
      GoRoute(
        path: AppRouter.cacheDetail,
        builder: (_, state) =>
            Scaffold(body: Text('缓存详情 ${(state.extra as Book).bookUrl}')),
      ),
      GoRoute(
        path: AppRouter.mediaReader,
        builder: (context, state) => Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) {
                context.pushReplacement(AppRouter.reading, extra: state.extra);
              }
            });
            return const Scaffold();
          },
        ),
      ),
      GoRoute(
        path: AppRouter.reading,
        builder: (_, state) {
          final book = state.extra as Book;
          return Scaffold(
            body: Text(
              '${book.bookUrl} / ${book.durChapterIndex} / ${book.durChapterPos}',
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
        ChangeNotifierProvider<BookshelfProvider>.value(value: shelf),
        ChangeNotifierProvider<BookGroupProvider>.value(value: groups),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (shelf, router);
}

class _Shelf extends BookshelfProvider {
  _Shelf(this.books) : super(databaseService: DatabaseService.instance);

  @override
  List<Book> books;

  var readerReloads = 0;

  @override
  int currentGroupId = BookGroup.idAll;

  @override
  Future<void> switchGroup(int groupId) async {
    currentGroupId = groupId;
    notifyListeners();
  }

  @override
  Future<void> reloadAfterReading() async {
    readerReloads++;
    books = [
      for (final book in books)
        if (book.durChapterPos > 0)
          book.copyWith(
            durChapterIndex: 4,
            durChapterPos: 12,
            durChapterTitle: '下一章',
          )
        else
          book,
    ];
    notifyListeners();
  }
}

class _Groups extends BookGroupProvider {
  _Groups() : super(databaseService: DatabaseService.instance);

  @override
  Future<void> loadGroups() async {}

  @override
  List<BookGroup> get groups => const [BookGroup(groupId: 1, groupName: '小说')];
}
