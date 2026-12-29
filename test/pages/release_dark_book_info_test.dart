import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/book/bookmark/bookmark_edit_page.dart';
import 'package:legado_ios/pages/book/changecover/change_cover_page.dart';
import 'package:legado_ios/pages/book/info/book_info_edit_page.dart';
import 'package:legado_ios/providers/change_cover_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late TestEnvironment testEnvironment;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testEnvironment = await TestEnvironment.setup();
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    await testEnvironment.tearDown();
  });

  group('发布深色模式与书籍信息补测', () {
    testWidgets('深色主题下书籍编辑和书签编辑关键内容可见', (tester) async {
      final darkTheme = ThemeBuilderService.buildThemeData(
        ThemePresets.defaultDark,
      );

      await tester.pumpWidget(
        Provider<BookRepository>.value(
          value: BookRepository(databaseService: dbService),
          child: MaterialApp(
            theme: darkTheme,
            home: BookInfoEditPage(book: _txtBook()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        Theme.of(tester.element(find.text('编辑书籍'))).brightness,
        Brightness.dark,
      );
      expect(find.text('编辑书籍'), findsOneWidget);
      expect(find.text('书名'), findsOneWidget);
      expect(find.text('作者'), findsOneWidget);
      expect(find.text('目录规则 (正则表达式)'), findsOneWidget);
      await _dragUntilVisible(tester, find.text('使用自定义简介'));
      expect(find.text('使用自定义简介'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: darkTheme,
          home: BookmarkEditPage(bookmark: _bookmark()),
        ),
      );
      await tester.pump();

      expect(find.text('编辑书签'), findsOneWidget);
      expect(find.text('章节信息'), findsOneWidget);
      expect(find.text('内容摘要'), findsOneWidget);
      expect(find.textContaining('发布前深色模式摘要'), findsOneWidget);

      final summaryText = tester.widget<Text>(find.textContaining('发布前深色模式摘要'));
      expect(summaryText.style?.color, darkTheme.colorScheme.onSurfaceVariant);
      expect(summaryText.style?.color, isNot(Colors.grey[800]));
    });

    testWidgets('书籍编辑页校验必填项并返回更新后的书籍', (tester) async {
      final repository = BookRepository(databaseService: dbService);
      Book? savedBook;

      await tester.pumpWidget(
        Provider<BookRepository>.value(
          value: repository,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      savedBook = await Navigator.of(context).push<Book>(
                        MaterialPageRoute(
                          builder: (_) => BookInfoEditPage(book: _txtBook()),
                        ),
                      );
                    },
                    child: const Text('打开编辑'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开编辑'));
      await tester.pumpAndSettle();

      expect(find.text('编辑书籍'), findsOneWidget);
      expect(find.text('目录规则 (正则表达式)'), findsOneWidget);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), '');
      await tester.enterText(fields.at(1), '');
      await tester.tap(find.text('保存'));
      await tester.pump();

      expect(find.text('请输入书名'), findsOneWidget);
      expect(find.text('请输入作者'), findsOneWidget);

      await tester.enterText(fields.at(0), '发布编辑后的书名');
      await tester.enterText(fields.at(1), '发布编辑后的作者');
      await tester.enterText(fields.at(2), '发布分类');
      await tester.enterText(fields.at(3), '发布标签');
      await tester.enterText(fields.at(4), r'^第[0-9]+章');

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(savedBook, isNotNull);
      expect(savedBook!.name, '发布编辑后的书名');
      expect(savedBook!.author, '发布编辑后的作者');
      expect(savedBook!.kind, '发布分类');
      expect(savedBook!.customTag, '发布标签');
      expect(savedBook!.tocRule, r'^第[0-9]+章');
    });

    testWidgets('书签编辑页保存后返回更新后的备注', (tester) async {
      Bookmark? savedBookmark;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    savedBookmark = await Navigator.of(context).push<Bookmark>(
                      MaterialPageRoute(
                        builder: (_) => BookmarkEditPage(bookmark: _bookmark()),
                      ),
                    );
                  },
                  child: const Text('打开书签编辑'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开书签编辑'));
      await tester.pumpAndSettle();

      expect(find.text('编辑书签'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '发布前更新后的备注');
      await tester.pump();
      await tester.tap(find.byTooltip('取消编辑'));
      await tester.pumpAndSettle();
      expect(find.text('未保存的书签备注将丢失。'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(find.text('发布前更新后的备注'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(savedBookmark, isNotNull);
      expect(savedBookmark!.content, '发布前更新后的备注');
    });

    testWidgets('更换封面页自定义 URL 控件和保存状态有效', (tester) async {
      final book = _txtBook();

      await tester.pumpWidget(MaterialApp(home: ChangeCoverPage(book: book)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('更换封面'), findsOneWidget);
      expect(find.text('当前封面'), findsOneWidget);
      expect(find.text('无自定义封面'), findsNothing);
      expect(find.text('恢复默认封面'), findsNothing);
      expect(find.text('自定义封面URL'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '保存'))
            .onPressed,
        isNull,
      );

      await tester.enterText(
        find.byType(TextField),
        'https://example.com/release-cover.jpg',
      );
      await tester.pump();

      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '保存'))
            .onPressed,
        isNotNull,
      );
    });

    test('更换封面 Provider 可保存自定义 URL 到书籍记录', () async {
      final repository = BookRepository(databaseService: dbService);
      final book = _txtBook();
      await repository.insertOrUpdateBook(book);

      final provider = ChangeCoverProvider(book);
      addTearDown(provider.dispose);
      provider.setCustomUrl('https://example.com/release-cover.jpg');
      expect(provider.canSave, isTrue);
      expect(await provider.saveCover(), isTrue);

      final updated = await repository.getBookByUrl(book.bookUrl);
      expect(updated?.customCoverUrl, 'https://example.com/release-cover.jpg');
    });
  });
}

Book _txtBook() => Book(
  bookUrl: 'local://release-edit-book',
  name: '发布编辑测试书',
  author: '发布作者',
  kind: '原分类',
  customTag: '原标签',
  intro: '原始简介',
  origin: 'local',
  originName: 'release.txt',
  type: 0,
  tocRule: r'^第\\d+章',
);

Bookmark _bookmark() => const Bookmark(
  time: 2026052101,
  bookUrl: 'local://release-edit-book',
  bookName: '发布编辑测试书',
  bookAuthor: '发布作者',
  chapterIndex: 1,
  chapterPos: 32,
  chapterName: '第二章',
  bookText: '发布前深色模式摘要内容，用于确认内容摘要区域不会使用硬编码浅色样式。',
  content: '原始备注',
);

Future<void> _dragUntilVisible(
  WidgetTester tester,
  Finder finder, {
  int maxDrags = 8,
}) async {
  for (var i = 0; i < maxDrags; i += 1) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -220));
    await tester.pump();
  }
}
