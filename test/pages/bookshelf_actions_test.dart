import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/bookshelf/bookshelf_main_page.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  final service = DatabaseService.instance;
  final books = BookRepository(databaseService: service);
  late BookshelfProvider shelf;
  late BookGroupProvider groups;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = await openDatabase(inMemoryDatabasePath);
    addTearDown(() async {
      service.clearTestDatabase();
      await db.close();
    });
    await service.recreateSchemaForTest(db);
    await service.setTestDatabase(db);
    shelf = BookshelfProvider(databaseService: service);
    groups = BookGroupProvider(databaseService: service);
    addTearDown(groups.dispose);
    addTearDown(shelf.dispose);
    for (final name in ['山海', '星河']) {
      await books.insertOrUpdateBook(
        Book(
          bookUrl: 'https://example.invalid/$name',
          name: name,
          origin: 'https://example.invalid',
          durChapterIndex: name == '山海' ? 1 : 8,
          totalChapterNum: 10,
        ),
      );
    }
    await groups.addGroup(groupName: '小说');
    await shelf.initialize();
  });

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 150 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(ready(), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: shelf),
          ChangeNotifierProvider.value(value: groups),
        ],
        child: const MaterialApp(home: BookshelfMainPage()),
      ),
    );
    await waitFor(tester, () => !groups.isLoading && !shelf.isLoading);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('长按分组可取消，只移动目标书并在重新加载后生效', (tester) async {
    await mount(tester);
    Future<void> open() async {
      await tester.longPress(find.text('山海'));
      await tester.pumpAndSettle();
      await tap(tester, '分组');
      expect(find.text('选择分组'), findsOneWidget);
      expect(find.text('小说'), findsOneWidget);
    }

    await open();
    await tap(tester, '取消');
    expect(shelf.isSelecting, isFalse);
    expect(shelf.books.every((book) => book.group == 0), isTrue);
    await open();
    await tap(tester, '小说');
    await waitFor(tester, () => find.text('已移至「小说」').evaluate().isNotEmpty);
    expect(shelf.isSelecting, isFalse);
    final fresh = await tester.runAsync(() => books.getAllBooks());
    expect(
      fresh!.singleWhere((book) => book.name == '山海').group,
      groups.groups.single.groupId,
    );
    expect(fresh.singleWhere((book) => book.name == '星河').group, 0);
  });

  testWidgets('批量分组写入失败时保留选择，重试后才退出编辑', (tester) async {
    final db = await service.database;
    await tester.runAsync(
      () => db.execute("""
      CREATE TEMP TRIGGER fail_group BEFORE UPDATE OF group_id ON books
      BEGIN SELECT RAISE(ABORT, 'read-only'); END
    """),
    );
    await mount(tester);
    await tester.longPress(find.text('山海'));
    await tester.pumpAndSettle();
    await tap(tester, '选择');
    await tap(tester, '全选');
    expect(shelf.selectedCount, 2);
    await tap(tester, '分组');
    await tap(tester, '小说');
    await waitFor(tester, () => find.text('移动失败，请重试').evaluate().isNotEmpty);
    expect(shelf.selectedCount, 2);
    expect(find.text('星河'), findsOneWidget);
    await tester.runAsync(() => db.execute('DROP TRIGGER fail_group'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tap(tester, '分组');
    await tap(tester, '小说');
    await waitFor(tester, () => !shelf.isSelecting);
    expect(shelf.books, hasLength(2));
    expect(
      shelf.books.every((book) => book.group == groups.groups.single.groupId),
      isTrue,
    );
    expect(shelf.selectedCount, 0);
  });

  test('批量删除部分失败时，保留失败书籍和选择，书架仍可用', () async {
    final db = await service.database;
    await db.execute("""
      CREATE TEMP TRIGGER fail_delete BEFORE DELETE ON books WHEN OLD.name = '星河'
      BEGIN SELECT RAISE(ABORT, 'read-only'); END
    """);
    shelf.enterSelectionMode();
    shelf.selectAllBooks();
    final result = await shelf.removeSelectedBooks();
    expect(result['successCount'], 1);
    expect(result['failureCount'], 1);
    expect(shelf.books.single.name, '星河');
    expect(shelf.selectedCount, 1);
    expect(shelf.isSelecting, isTrue);
    expect(shelf.error, isNull);
    expect(await shelf.removeBook(shelf.books.single.bookUrl), isFalse);
    expect(shelf.error, isNull);
    await db.execute('DROP TRIGGER fail_delete');
    await shelf.removeSelectedBooks();
    expect(shelf.isSelecting, isFalse);
    expect(shelf.books, isEmpty);
  });

  testWidgets('书架提供阅读进度排序，标记当前选项并在重启后保留', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tap(tester, '排序');
    expect(find.text('按阅读进度'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(CupertinoActionSheetAction, '按最近阅读'),
        matching: find.byIcon(CupertinoIcons.checkmark),
      ),
      findsOneWidget,
    );
    await tap(tester, '按阅读进度');
    expect(shelf.sortType, 'progress');
    expect(
      tester.getCenter(find.text('星河')).dx,
      lessThan(tester.getCenter(find.text('山海')).dx),
    );
    final restored = BookshelfProvider(databaseService: service);
    addTearDown(restored.dispose);
    await tester.runAsync(restored.initialize);
    expect(restored.sortType, 'progress');
    expect(restored.books.first.name, '星河');
  });

  testWidgets('隐藏分组仍可接收批量移动的书籍，移动后不改变显示状态', (tester) async {
    final id = groups.groups.single.groupId;
    await tester.runAsync(() => groups.toggleGroupShow(id, false));
    await mount(tester);
    await tester.longPress(find.text('山海'));
    await tester.pumpAndSettle();
    await tap(tester, '选择');
    await tap(tester, '全选');
    await tap(tester, '分组');
    await tap(tester, '小说');
    await waitFor(tester, () => !shelf.isSelecting);
    final fresh = await tester.runAsync(() => books.getAllBooks());
    expect(fresh!.map((book) => book.group), [id, id]);
    expect(groups.groups.single.show, isFalse);
  });

  testWidgets('启动时已隐藏的分组不再困住书架，其他分组仍可切换', (tester) async {
    final id = groups.groups.single.groupId;
    await tester.runAsync(() async {
      await shelf.switchGroup(id);
      await groups.toggleGroupShow(id, false);
      await groups.addGroup(groupName: '诗歌');
    });
    await mount(tester);
    await waitFor(tester, () => find.text('山海').evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('书架分组'));
    await tester.pumpAndSettle();
    expect(find.text('小说'), findsNothing);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '诗歌'));
    await tester.pump();
    await waitFor(tester, () => !shelf.isLoading && shelf.currentGroupId > 0);
    expect(find.text('书架 · 诗歌'), findsOneWidget);
    expect(find.text('此分组没有书籍'), findsOneWidget);
  });
}
