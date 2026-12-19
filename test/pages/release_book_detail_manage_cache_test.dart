import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/pages/book/cache/widgets/chapter_cache_item.dart';
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/pages/book/info/widgets/book_action_buttons.dart';
import 'package:legado_ios/pages/book/info/widgets/book_info_header.dart';
import 'package:legado_ios/pages/book/manage/widgets/book_manage_action_bar.dart';
import 'package:legado_ios/pages/book/manage/widgets/book_manage_item.dart';
import 'package:legado_ios/providers/book_info_provider.dart';
import 'package:legado_ios/providers/book_manage_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment environment;
  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    environment = await TestEnvironment.setup(
      sharedPrefs: const <String, Object>{'onboarding_completed': true},
    );
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    await environment.tearDown();
  });

  group('发布书籍详情、管理和缓存补测', () {
    testWidgets('书籍详情关键组件可打开并显示删除确认弹窗', (tester) async {
      final book = _book('local://release-detail');

      await tester.pumpWidget(_bookDetailComponentsApp(book));
      await _pumpShort(tester);

      expect(find.text('发布详情测试书'), findsAtLeastNWidgets(1));
      expect(find.text('发布作者'), findsOneWidget);
      expect(find.text('开始阅读'), findsOneWidget);
      expect(find.text('移除书架'), findsOneWidget);
      expect(find.text('换源'), findsOneWidget);
      expect(find.text('换封面'), findsOneWidget);

      await tester.tap(find.text('删除'));
      await _pumpShort(tester);

      expect(find.text('确认删除'), findsOneWidget);
      expect(find.text('确定要删除这本书吗？'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, '取消'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, '删除'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await _pumpShort(tester);
      expect(find.text('确认删除'), findsNothing);
    });

    test('书籍详情 Provider 删除动作移除书籍记录', () async {
      final book = _book('local://release-detail-delete');
      final repository = BookRepository(databaseService: dbService);
      await repository.insertOrUpdateBook(book);
      final provider = _bookInfoProvider(dbService);
      addTearDown(provider.dispose);

      await provider.loadBookInfo(book.bookUrl);
      expect(provider.book?.name, '发布详情测试书');
      expect(provider.isInBookshelf, isTrue);

      expect(await provider.deleteBook(deleteCache: true), isTrue);
      expect(provider.isInBookshelf, isFalse);
      expect(await repository.getBookByUrl(book.bookUrl), isNull);
    });

    test('书架管理 Provider 多选进入、退出和批量删除有效', () async {
      final repository = BookRepository(databaseService: dbService);
      await repository.insertOrUpdateBooks([
        _book('local://release-manage-a', name: '管理测试 A'),
        _book('local://release-manage-b', name: '管理测试 B'),
      ]);

      final provider = BookManageProvider(databaseService: dbService);
      addTearDown(provider.dispose);

      await provider.initialize();
      expect(provider.books.map((book) => book.name), contains('管理测试 A'));
      expect(provider.books.map((book) => book.name), contains('管理测试 B'));

      provider.toggleBookSelection('local://release-manage-a');
      expect(provider.selectedCount, 1);
      expect(provider.isBookSelected('local://release-manage-a'), isTrue);

      provider.selectAll();
      expect(provider.selectedCount, 2);
      expect(provider.isAllSelected, isTrue);

      provider.invertSelection();
      expect(provider.selectedCount, 0);

      provider.selectAll();
      final deleted = await provider.batchDeleteBooks();
      expect(deleted, isTrue);
      expect(provider.selectedCount, 0);
      expect(await repository.getBookByUrl('local://release-manage-a'), isNull);
      expect(await repository.getBookByUrl('local://release-manage-b'), isNull);
    });

    test('BookshelfProvider 多选模式进入退出状态有效', () async {
      final provider = BookshelfProvider(databaseService: dbService);
      addTearDown(provider.dispose);

      expect(provider.isSelecting, isFalse);
      provider.enterSelectionMode();
      expect(provider.isSelecting, isTrue);

      provider.selectBook('local://release-select-a');
      provider.selectBook('local://release-select-b');
      expect(provider.selectedCount, 2);
      expect(provider.isBookSelected('local://release-select-a'), isTrue);

      provider.deselectBook('local://release-select-a');
      expect(provider.selectedBooks, {'local://release-select-b'});

      provider.exitSelectionMode();
      expect(provider.isSelecting, isFalse);
      expect(provider.selectedCount, 0);

      provider.toggleSelectionMode();
      expect(provider.isSelecting, isTrue);
      provider.toggleSelectionMode();
      expect(provider.isSelecting, isFalse);
    });

    testWidgets('书架管理条目勾选和底部多选操作栏有效', (tester) async {
      var itemTapCount = 0;
      var moveCount = 0;
      var deleteCount = 0;
      var cacheCount = 0;
      var clearCacheCount = 0;
      var moreCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                BookManageItem(
                  book: _book('local://release-manage-ui', name: '多选 UI 测试书'),
                  isSelected: false,
                  onTap: () => itemTapCount += 1,
                ),
                BookManageActionBar(
                  selectedCount: 1,
                  onMoveToGroup: () => moveCount += 1,
                  onDelete: () => deleteCount += 1,
                  onCache: () => cacheCount += 1,
                  onClearCache: () => clearCacheCount += 1,
                  onMore: () => moreCount += 1,
                ),
              ],
            ),
          ),
        ),
      );
      await _pumpShort(tester);

      expect(find.text('多选 UI 测试书'), findsOneWidget);
      expect(find.text('已选择 1 本书籍'), findsOneWidget);

      await tester.tap(find.byType(Checkbox));
      await _pumpShort(tester);
      await tester.tap(find.text('移动'));
      await _pumpShort(tester);
      await tester.tap(find.text('删除'));
      await _pumpShort(tester);
      await tester.tap(find.text('缓存'));
      await _pumpShort(tester);
      await tester.tap(find.text('清除缓存'));
      await _pumpShort(tester);
      await tester.tap(find.text('更多'));
      await _pumpShort(tester);

      expect(itemTapCount, 1);
      expect(moveCount, 1);
      expect(deleteCount, 1);
      expect(cacheCount, 1);
      expect(clearCacheCount, 1);
      expect(moreCount, 1);
    });

    test('缓存详情仓储可读取章节缓存状态', () async {
      final book = _book('local://release-cache', name: '缓存详情测试书');
      await BookRepository(databaseService: dbService).insertOrUpdateBook(book);

      final chapterRepository = ChapterRepository(databaseService: dbService);
      await chapterRepository.insertOrUpdateChapters([
        BookChapter(
          bookUrl: book.bookUrl,
          url: 'local://release-cache/1',
          title: '第一章',
          index: 0,
        ),
        BookChapter(
          bookUrl: book.bookUrl,
          url: 'local://release-cache/2',
          title: '第二章',
          index: 1,
        ),
      ]);

      final cacheRepository = ChapterCacheRepository(
        databaseService: dbService,
      );
      final cacheFile = File(
        await cacheRepository.getChapterCacheFilePath(book.bookUrl, 1),
      );
      await cacheFile.create(recursive: true);
      await cacheFile.writeAsString('第二章缓存内容');
      await chapterRepository.updateChapterCacheStatus(book.bookUrl, 1, true);

      final cacheInfo = await cacheRepository.getBookCacheInfoList(
        book.bookUrl,
      );
      expect(cacheInfo, hasLength(1));
      expect(cacheInfo.single.chapterIndex, 1);
      expect(cacheInfo.single.chapterTitle, '第二章');
      expect(cacheInfo.single.isCached, isTrue);
      expect(cacheInfo.single.size, greaterThan(0));

      final cachedIndexes = await cacheRepository.getCachedChapterIndexes(
        book.bookUrl,
      );
      expect(cachedIndexes, [1]);
    });

    testWidgets('缓存详情章节项显示缓存状态并触发菜单操作', (tester) async {
      var cacheCount = 0;
      var clearCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                ChapterCacheItem(
                  chapter: BookChapter(
                    bookUrl: 'local://release-cache-widget',
                    url: 'local://release-cache-widget/1',
                    title: '未缓存章节',
                    index: 0,
                  ),
                  onCache: () => cacheCount += 1,
                ),
                ChapterCacheItem(
                  chapter: BookChapter(
                    bookUrl: 'local://release-cache-widget',
                    url: 'local://release-cache-widget/2',
                    title: '已缓存章节',
                    index: 1,
                  ),
                  cacheInfo: CacheInfo(
                    bookUrl: 'local://release-cache-widget',
                    chapterIndex: 1,
                    chapterTitle: '已缓存章节',
                    size: 2048,
                    path: '/tmp/release-cache-widget-2.txt',
                    createTime: DateTime(2026, 5, 21),
                    isCached: true,
                  ),
                  onClear: () => clearCount += 1,
                ),
              ],
            ),
          ),
        ),
      );
      await _pumpShort(tester);

      expect(find.text('未缓存章节'), findsOneWidget);
      expect(find.text('已缓存章节'), findsOneWidget);
      expect(find.text('2.00 KB'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await _pumpShort(tester);
      await tester.tap(find.text('缓存'));
      await _pumpShort(tester);
      expect(cacheCount, 1);

      await tester.tap(find.byIcon(Icons.more_vert).last);
      await _pumpShort(tester);
      await tester.tap(find.text('清理'));
      await _pumpShort(tester);
      expect(clearCount, 1);
    });
  });
}

Widget _bookDetailComponentsApp(Book book) {
  return MultiProvider(
    providers: [ChangeNotifierProvider(create: (_) => ThemeProvider())],
    child: MaterialApp(
      theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultLight),
      home: Scaffold(
        body: ListView(
          children: [
            BookInfoHeader(book: book),
            BookActionButtons(
              isInBookshelf: true,
              onRead: () {},
              onToggleBookshelf: () {},
              onChangeSource: () {},
              onChangeCover: () {},
            ),
            Center(
              child: Builder(
                builder: (context) => FilledButton(
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      builder: (_) => const BookDeleteConfirmDialog(),
                    );
                  },
                  child: const Text('删除'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

BookInfoProvider _bookInfoProvider(DatabaseService dbService) {
  final bookSourceRepository = BookSourceRepository(databaseService: dbService);
  return BookInfoProvider(
    bookRepository: BookRepository(databaseService: dbService),
    bookSourceRepository: bookSourceRepository,
    bookSourceService: BookSourceService(bookSourceRepository),
    chapterRepository: ChapterRepository(databaseService: dbService),
  );
}

Book _book(String url, {String name = '发布详情测试书'}) => Book(
  bookUrl: url,
  name: name,
  author: '发布作者',
  origin: 'local',
  originName: 'release.txt',
  totalChapterNum: 2,
  latestChapterTitle: '第二章',
  latestChapterTime: DateTime(2026, 5, 21).millisecondsSinceEpoch,
  durChapterIndex: 0,
  durChapterPos: 0,
);

Future<void> _pumpShort(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump(const Duration(milliseconds: 120));
}
