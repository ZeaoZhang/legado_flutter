import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';

import '../../../test_utils/source_change_mocks.dart';

void main() {
  final savedBook = Book(
    bookUrl: 'local://detail-fixture.txt',
    origin: 'local',
    originName: 'detail-fixture.txt',
    name: '字很大时也能读清这本长标题的书',
    author: '阅读示例',
    intro: '一段只出现在测试里的小说简介，内容不来自用户书架。',
    totalChapterNum: 24,
    durChapterTitle: '第十一章',
    durChapterIndex: 10,
    durChapterPos: 143,
  );

  testWidgets('双倍字详情滚动时仍可安全续读，原章与位置传给阅读器', (tester) async {
    const size = Size(320, 568);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Book? opened;

    await tester.pumpWidget(
      _details(
        savedBook,
        saved: true,
        darkLargeText: true,
        onOpen: (book) => opened = book,
      ),
    );
    await tester.pumpAndSettle();

    final action = find.byKey(const ValueKey('book-info-primary-action'));
    expect(find.widgetWithText(FilledButton, '继续阅读'), findsOneWidget);
    expect(find.text('换源'), findsNothing, reason: '本地书不支持换源');
    expect(action.hitTestable(), findsOneWidget);
    final before = tester.getRect(action);
    expect(before.height, greaterThanOrEqualTo(44));
    expect(before.bottom, lessThanOrEqualTo(size.height - 34));

    await tester.scrollUntilVisible(
      find.text('简介'),
      120,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(action), before);
    expect(find.text('简介').hitTestable(), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(opened?.bookUrl, savedBook.bookUrl);
    expect(opened?.durChapterIndex, 10);
    expect(opened?.durChapterPos, 143);
    expect(tester.takeException(), isNull);
  });

  final onlineBook = savedBook.copyWith(
    name: '长夜微光',
    author: '周砚',
    bookUrl: 'https://books.example/novel/3',
    tocUrl: 'https://books.example/novel/3/toc',
    origin: 'https://books.example',
    originName: '示例书源',
  );

  for (final compact in [false, true]) {
    testWidgets('收藏状态与换源分开，安全区内可直接换源（双倍字：$compact）', (tester) async {
      final size = compact ? const Size(320, 568) : const Size(390, 844);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Book? sourceBook;
      await tester.pumpWidget(
        _details(
          onlineBook,
          saved: true,
          darkLargeText: compact,
          onChangeSource: (book) => sourceBook = book,
        ),
      );
      await tester.pumpAndSettle();

      final shelfStatus = find.text('已在书架');
      final source = find.byKey(const ValueKey('book-info-change-source'));
      final position = find.byKey(const ValueKey('book-info-reading-position'));

      expect(shelfStatus.hitTestable(), findsOneWidget);
      expect(find.text('移除书架'), findsNothing);
      expect(find.text('加入书架'), findsNothing);
      expect(source.hitTestable(), findsOneWidget);
      expect(tester.getSize(source).height, greaterThanOrEqualTo(44));
      expect(tester.getTopLeft(source).dy, greaterThanOrEqualTo(47));
      expect(
        tester.getBottomRight(source).dy,
        lessThanOrEqualTo(size.height - 34),
      );
      final positionText = tester.widget<Text>(position);
      expect(positionText.data, compact ? '读至第11章' : '读至 · 第十一章');
      if (compact) expect(positionText.semanticsLabel, '读至 · 第十一章');

      await tester.tap(shelfStatus);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(source);
      await tester.pumpAndSettle();
      expect(sourceBook?.bookUrl, onlineBook.bookUrl);
      expect(sourceBook?.origin, onlineBook.origin);
      expect(find.text('换源测试入口'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('从菜单移除仍需确认，取消后书架不变', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final books = MockBookRepository();
    final shelf = _FixtureShelf();
    addTearDown(shelf.dispose);
    when(books.deleteBook(onlineBook.bookUrl)).thenAnswer((_) async => 1);
    await tester.pumpWidget(
      _details(onlineBook, saved: true, books: books, shelf: shelf),
    );
    await tester.pumpAndSettle();

    Future<void> showRemove() async {
      await tester.tap(find.byTooltip('书籍操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除书架'));
      await tester.pumpAndSettle();
      expect(find.byType(BookDeleteConfirmDialog), findsOneWidget);
    }

    await showRemove();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    verifyNever(books.deleteBook(any));
    expect(shelf.reloads, 0);
    expect(find.text('已在书架'), findsOneWidget);

    await showRemove();
    await tester.tap(find.widgetWithText(FilledButton, '移除'));
    await tester.pumpAndSettle();
    verify(books.deleteBook(onlineBook.bookUrl)).called(1);
    expect(shelf.reloads, 1);
    expect(find.text('已移出书架'), findsOneWidget);
    expect(find.text('已在书架'), findsNothing);
    expect(find.text('加入书架'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('book-info-reading-position')),
      findsNothing,
    );
  });

  testWidgets('未收藏时直接加入仍进入原目录验证流程，可安全取消', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Completer<List<BookChapter>>();
    final service = MockBookSourceService();
    final shelf = _FixtureShelf();
    addTearDown(shelf.dispose);
    when(
      service.getChapterList(any, any, cancelToken: anyNamed('cancelToken')),
    ).thenAnswer((_) => directory.future);
    await tester.pumpWidget(
      _details(
        onlineBook,
        saved: false,
        darkLargeText: true,
        shelf: shelf,
        sourceService: service,
        source: BookSource(
          bookSourceUrl: onlineBook.origin,
          bookSourceName: '示例书源',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final add = find.byKey(const ValueKey('book-info-add-to-shelf'));
    expect(add.hitTestable(), findsOneWidget);
    expect(tester.getSize(add).height, greaterThanOrEqualTo(44));
    expect(
      find.byKey(const ValueKey('book-info-change-source')).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('已在书架'), findsNothing);
    expect(
      find.byKey(const ValueKey('book-info-reading-position')),
      findsNothing,
    );

    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在验证目录'), findsOneWidget);
    verify(
      service.getChapterList(any, any, cancelToken: anyNamed('cancelToken')),
    ).called(1);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    directory.complete(const []);
    await tester.pumpAndSettle();

    expect(shelf.reloads, 0);
    expect(add.hitTestable(), findsOneWidget);
    expect(find.text('已在书架'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (origin, type, saved, expected) in [
    ('local', BookType.text, true, '开始阅读'),
    ('local', BookType.text, false, '开始阅读'),
    ('https://books.example', BookType.text, false, '试读'),
    ('https://books.example', BookType.audio, false, '试听'),
    ('https://books.example', BookType.file, false, '下载文件'),
  ]) {
    testWidgets('详情仅突出当前的 $expected 操作（在书架：$saved）', (tester) async {
      final book = savedBook.copyWith(
        origin: origin,
        type: type,
        durChapterIndex: 0,
        durChapterPos: 0,
      );
      await tester.pumpWidget(_details(book, saved: saved));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilledButton, expected), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        find.byKey(const ValueKey('book-info-add-to-shelf')),
        !saved && type != BookType.file ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('book-info-change-source')),
        origin == 'local' ? findsNothing : findsOneWidget,
      );
      await tester.tap(find.byTooltip('书籍操作'));
      await tester.pumpAndSettle();
      expect(find.text('换封面'), findsOneWidget);
      expect(find.text('编辑书籍'), findsOneWidget);
      expect(find.text('移除书架'), saved ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

Widget _details(
  Book book, {
  required bool saved,
  bool darkLargeText = false,
  ValueChanged<Book>? onOpen,
  ValueChanged<Book>? onChangeSource,
  MockBookRepository? books,
  _FixtureShelf? shelf,
  MockBookSourceService? sourceService,
  BookSource? source,
}) {
  final repository = books ?? MockBookRepository();
  final sources = MockBookSourceRepository();
  final chapters = MockChapterRepository();
  when(
    chapters.getChaptersByBookUrl(any, orderBy: anyNamed('orderBy')),
  ).thenAnswer((_) async => const []);
  when(
    repository.getBookByUrl(any),
  ).thenAnswer((_) async => saved ? book : null);
  when(sources.getBookSourceByUrl(any)).thenAnswer((_) async => source);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => BookInfoPage.fromBook(book)),
      GoRoute(
        path: '/book/:bookUrl/change-source',
        builder: (_, state) {
          final extra = state.extra! as Map<String, Object?>;
          onChangeSource?.call(extra['book']! as Book);
          return const Scaffold(body: Text('换源测试入口'));
        },
      ),
      GoRoute(
        path: AppRouter.mediaReader,
        builder: (_, state) {
          final opened = state.extra! as Book;
          onOpen?.call(opened);
          return const Scaffold(body: Text('阅读器测试入口'));
        },
      ),
    ],
  );
  addTearDown(router.dispose);

  return MultiProvider(
    providers: [
      Provider<BookRepository>.value(value: repository),
      Provider<BookSourceRepository>.value(value: sources),
      Provider<ChapterRepository>.value(value: chapters),
      Provider<BookSourceService>.value(
        value: sourceService ?? MockBookSourceService(),
      ),
      if (shelf != null)
        ChangeNotifierProvider<BookshelfProvider>.value(value: shelf),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      theme: darkLargeText ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(darkLargeText ? 2 : 1),
          padding: const EdgeInsets.only(top: 47, bottom: 34),
          viewPadding: const EdgeInsets.only(top: 47, bottom: 34),
        ),
        child: child!,
      ),
    ),
  );
}

class _FixtureShelf extends BookshelfProvider {
  _FixtureShelf() : super(databaseService: DatabaseService.instance);

  int reloads = 0;

  @override
  Future<void> loadBooks() async => reloads++;
}
