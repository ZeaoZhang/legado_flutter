import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/book/cache/cache_list_page.dart';
import 'package:legado_ios/pages/book/cache/cache_detail_page.dart';
import 'package:legado_ios/pages/book/cache/cache_settings_page.dart';
import 'package:legado_ios/pages/book/cache/widgets/book_cache_item.dart';
import 'package:legado_ios/pages/book/cache/widgets/chapter_cache_item.dart';
import 'package:legado_ios/pages/book/cache/widgets/task_list_item.dart';
import 'package:legado_ios/pages/rss/rss_source_debug_page.dart';
import 'package:legado_ios/pages/source/ai/ai_source_analysis_page.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/cache/cache_management_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late TestEnvironment testEnvironment;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testEnvironment = await TestEnvironment.setup(
      sharedPrefs: <String, Object>{'onboarding_completed': true},
    );
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await DatabaseService.instance.recreateSchemaForTest(testDb);
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    await testEnvironment.tearDown();
  });

  testWidgets('缓存列表视图空态、菜单、设置入口和任务按钮有效', (tester) async {
    late TabController tabController;
    var refreshCount = 0;
    var openSettingsCount = 0;
    var selectBooksCount = 0;
    var openBookDetailCount = 0;
    var cacheBookCount = 0;
    var clearBookCount = 0;
    var exportBookCount = 0;
    var clearCompletedCount = 0;
    final menuActions = <String>[];
    final taskActions = <String>[];
    final book = Book(
      bookUrl: 'local://cache-list-book',
      name: '缓存列表书籍',
      author: '发布测试',
      coverUrl: '',
    );
    final cacheInfo = BookCacheInfo(
      bookUrl: book.bookUrl,
      bookName: book.name,
      author: book.author,
      cacheSize: 2048,
      cachedChapterCount: 1,
      totalChapterCount: 2,
      lastCacheTime: DateTime(2026, 5, 21),
    );

    Widget buildHarness({required bool populated}) {
      return MaterialApp(
        home: DefaultTabController(
          length: 2,
          child: Builder(
            builder: (context) {
              tabController = DefaultTabController.of(context);
              return CacheListView(
                tabController: tabController,
                isLoading: false,
                error: null,
                statistics: populated
                    ? CacheStatistics(
                        totalSize: 2048,
                        fileCount: 1,
                        bookCount: 1,
                        bookCaches: <String, BookCacheInfo>{
                          book.bookUrl: cacheInfo,
                        },
                        statisticsTime: DateTime(2026, 5, 21),
                      )
                    : null,
                books: populated ? <Book>[book] : const <Book>[],
                tasks: populated
                    ? <CacheTask>[
                        CacheTask(
                          taskId: 'task-running',
                          bookUrl: book.bookUrl,
                          bookName: '运行中的缓存任务',
                          chapterIndexes: const [0, 1],
                          completedIndexes: const [0],
                          status: CacheTaskStatus.running,
                          createTime: DateTime(2026, 5, 21),
                        ),
                        CacheTask(
                          taskId: 'task-done',
                          bookUrl: book.bookUrl,
                          bookName: '完成的缓存任务',
                          chapterIndexes: const [0],
                          completedIndexes: const [0],
                          status: CacheTaskStatus.completed,
                          createTime: DateTime(2026, 5, 21),
                        ),
                      ]
                    : const <CacheTask>[],
                isCacheOverLimit: populated,
                cacheSizeLimit: 1,
                getBookCacheInfo: (_) => cacheInfo,
                onRefresh: () async => refreshCount += 1,
                onOpenSettings: () => openSettingsCount += 1,
                onMenuAction: menuActions.add,
                onSelectBooksToCache: () => selectBooksCount += 1,
                onOpenBookCacheDetail: (_) => openBookDetailCount += 1,
                onCacheBook: (_) => cacheBookCount += 1,
                onClearBookCache: (_) => clearBookCount += 1,
                onExportBookCache: (_) => exportBookCount += 1,
                onClearCompletedTasks: () => clearCompletedCount += 1,
                onPauseTask: (taskId) => taskActions.add('pause:$taskId'),
                onResumeTask: (taskId) => taskActions.add('resume:$taskId'),
                onCancelTask: (taskId) => taskActions.add('cancel:$taskId'),
                onDeleteTask: (taskId) => taskActions.add('delete:$taskId'),
              );
            },
          ),
        ),
      );
    }

    await tester.pumpWidget(buildHarness(populated: false));
    await _pumpShort(tester);
    expect(find.text('缓存管理'), findsOneWidget);
    expect(find.text('书籍缓存'), findsOneWidget);
    expect(find.text('缓存任务'), findsOneWidget);
    expect(find.text('暂无缓存'), findsOneWidget);

    await tester.tap(find.byTooltip('刷新'));
    await _pumpShort(tester);
    await tester.tap(find.byTooltip('设置'));
    await _pumpShort(tester);
    expect(refreshCount, 1);
    expect(openSettingsCount, 1);

    await tester.tap(find.text('缓存任务'));
    await _pumpShort(tester);
    expect(find.text('暂无任务'), findsOneWidget);

    await tester.pumpWidget(buildHarness(populated: true));
    await _pumpShort(tester);
    await tester.tap(find.text('书籍缓存'));
    await _pumpShort(tester);
    expect(find.text('缓存统计'), findsOneWidget);
    expect(find.text('缓存空间已超过限制'), findsOneWidget);
    expect(find.text('已缓存书籍 (1)'), findsOneWidget);
    expect(find.text('缓存列表书籍'), findsOneWidget);

    await tester.ensureVisible(find.text('清理'));
    await tester.pump();
    await tester.tap(find.text('清理').first);
    await _pumpShort(tester);
    await tester.ensureVisible(find.text('添加缓存'));
    await tester.pump();
    await tester.tap(find.text('添加缓存'));
    await _pumpShort(tester);
    await tester.ensureVisible(find.text('缓存列表书籍'));
    await tester.pump();
    await tester.tap(find.text('缓存列表书籍'));
    await _pumpShort(tester);
    expect(menuActions, contains('clear_old'));
    expect(selectBooksCount, 1);
    expect(openBookDetailCount, 1);

    final bookMenu = find.descendant(
      of: find.byType(BookCacheItem),
      matching: find.byType(PopupMenuButton<String>),
    );

    await tester.tap(bookMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('缓存'));
    await tester.pumpAndSettle();
    await tester.tap(bookMenu);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('清理'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(bookMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();
    expect(cacheBookCount, 1);
    expect(clearBookCount, 1);
    expect(exportBookCount, 1);

    await tester.tap(find.byTooltip('更多缓存操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清理所有缓存'));
    await tester.pumpAndSettle();
    expect(menuActions, contains('clear_all'));

    await tester.tap(find.text('缓存任务'));
    await _pumpShort(tester);
    expect(find.text('运行中的缓存任务'), findsOneWidget);
    expect(find.text('完成的缓存任务'), findsOneWidget);
    await tester.ensureVisible(find.text('清理已完成的任务'));
    await tester.pump();
    await tester.tap(find.text('清理已完成的任务'));
    await _pumpShort(tester);
    await tester.ensureVisible(find.text('暂停'));
    await tester.pump();
    await tester.tap(find.text('暂停'));
    await _pumpShort(tester);
    await tester.ensureVisible(find.text('取消'));
    await tester.pump();
    await tester.tap(find.text('取消'));
    await _pumpShort(tester);
    await tester.ensureVisible(find.text('删除'));
    await tester.pump();
    await tester.tap(find.text('删除'));
    await _pumpShort(tester);

    expect(clearCompletedCount, 1);
    expect(taskActions, contains('pause:task-running'));
    expect(taskActions, contains('cancel:task-running'));
    expect(taskActions, contains('delete:task-done'));
  });

  testWidgets('缓存任务和章节缓存按钮回调可触发', (tester) async {
    var pauseCount = 0;
    var cancelCount = 0;
    var deleteCount = 0;
    var cacheCount = 0;
    var clearCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              TaskListItem(
                task: CacheTask(
                  taskId: 'task-running',
                  bookUrl: 'local://cache',
                  bookName: '缓存任务书籍',
                  chapterIndexes: const [0, 1],
                  status: CacheTaskStatus.running,
                  createTime: DateTime(2026),
                ),
                onPause: () => pauseCount += 1,
                onCancel: () => cancelCount += 1,
              ),
              TaskListItem(
                task: CacheTask(
                  taskId: 'task-done',
                  bookUrl: 'local://cache',
                  bookName: '完成任务书籍',
                  chapterIndexes: const [0],
                  completedIndexes: const [0],
                  status: CacheTaskStatus.completed,
                  createTime: DateTime(2026),
                ),
                onDelete: () => deleteCount += 1,
              ),
              ChapterCacheItem(
                chapter: BookChapter(
                  bookUrl: 'local://cache',
                  url: 'local://cache/1',
                  title: '第一章',
                  index: 0,
                ),
                onCache: () => cacheCount += 1,
              ),
              ChapterCacheItem(
                chapter: BookChapter(
                  bookUrl: 'local://cache',
                  url: 'local://cache/2',
                  title: '第二章',
                  index: 1,
                ),
                cacheInfo: CacheInfo(
                  bookUrl: 'local://cache',
                  chapterIndex: 1,
                  size: 12,
                  path: '/tmp/chapter_1.txt',
                  createTime: DateTime(2026),
                  isCached: true,
                ),
                onClear: () => clearCount += 1,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('暂停'));
    await tester.pump();
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.tap(find.text('删除'));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('缓存'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('清理'));
    await tester.pumpAndSettle();

    expect(pauseCount, 1);
    expect(cancelCount, 1);
    expect(deleteCount, 1);
    expect(cacheCount, 1);
    expect(clearCount, 1);
  });

  testWidgets('缓存详情视图章节状态、选择模式和菜单按钮有效', (tester) async {
    final book = Book(
      bookUrl: 'local://cache-detail-book',
      name: '缓存详情书籍',
      author: '发布测试',
    );
    final chapters = <BookChapter>[
      BookChapter(
        bookUrl: book.bookUrl,
        url: 'local://cache-detail-book/0',
        title: '第一章',
        index: 0,
      ),
      BookChapter(
        bookUrl: book.bookUrl,
        url: 'local://cache-detail-book/1',
        title: '第二章',
        index: 1,
      ),
    ];
    final cacheInfos = <CacheInfo>[
      CacheInfo(
        bookUrl: book.bookUrl,
        chapterIndex: 1,
        size: 2048,
        path: '/tmp/chapter-1.txt',
        createTime: DateTime(2026, 5, 21),
        isCached: true,
      ),
    ];
    var selectMode = false;
    final selectedIndexes = <int>{};
    final menuActions = <String>[];
    final chapterActions = <String>[];
    var cancelSelectionCount = 0;
    var cacheSelectedCount = 0;

    Widget buildHarness({required bool loading}) {
      return MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return CacheDetailView(
              book: book,
              chapters: chapters,
              cacheInfoList: cacheInfos,
              selectedIndexes: selectedIndexes,
              isLoading: loading,
              isSelectMode: selectMode,
              onSelectAll: () {
                setState(() {
                  if (selectedIndexes.length == chapters.length) {
                    selectedIndexes.clear();
                  } else {
                    selectedIndexes
                      ..clear()
                      ..addAll(chapters.map((chapter) => chapter.index));
                  }
                });
              },
              onConfirmSelection: () => menuActions.add('confirm'),
              onMenuAction: (action) {
                menuActions.add(action);
                if (action == 'cache_select') {
                  setState(() => selectMode = true);
                }
              },
              onChapterTap: (index) {
                setState(() {
                  if (selectedIndexes.contains(index)) {
                    selectedIndexes.remove(index);
                  } else {
                    selectedIndexes.add(index);
                  }
                });
              },
              onCacheChapter: (chapter) {
                chapterActions.add('cache:${chapter.index}');
              },
              onClearChapter: (chapter) {
                chapterActions.add('clear:${chapter.index}');
              },
              onCancelSelection: () {
                setState(() {
                  cancelSelectionCount += 1;
                  selectMode = false;
                  selectedIndexes.clear();
                });
              },
              onCacheSelected: () {
                setState(() {
                  cacheSelectedCount += 1;
                  selectMode = false;
                  selectedIndexes.clear();
                });
              },
            );
          },
        ),
      );
    }

    await tester.pumpWidget(buildHarness(loading: true));
    await _pumpShort(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpWidget(buildHarness(loading: false));
    await _pumpShort(tester);
    expect(find.text('缓存详情书籍'), findsOneWidget);
    expect(find.text('缓存进度'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    expect(find.text('总大小: 2.00 KB'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('第二章'), findsOneWidget);

    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('缓存全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('缓存未读'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('验证缓存'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出缓存'));
    await tester.pumpAndSettle();
    expect(
      menuActions,
      containsAll(['cache_all', 'cache_unread', 'verify', 'export']),
    );

    final chapterMenus = find.descendant(
      of: find.byType(ChapterCacheItem),
      matching: find.byType(PopupMenuButton<String>),
    );

    await tester.tap(chapterMenus.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('缓存'));
    await tester.pumpAndSettle();
    await tester.tap(chapterMenus.last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('清理'),
      ),
    );
    await tester.pumpAndSettle();
    expect(chapterActions, containsAll(['cache:0', 'clear:1']));

    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择缓存'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 0 章'), findsOneWidget);
    expect(
      tester.widget<ButtonStyleButton>(_buttonByText('缓存选中')).onPressed,
      isNull,
    );

    await tester.tap(find.text('第一章'));
    await _pumpShort(tester);
    expect(find.text('已选择 1 章'), findsOneWidget);
    expect(
      tester.widget<ButtonStyleButton>(_buttonByText('缓存选中')).onPressed,
      isNotNull,
    );
    await tester.tap(find.text('全选'));
    await _pumpShort(tester);
    expect(find.text('已选择 2 章'), findsOneWidget);
    await tester.tap(find.byTooltip('确定'));
    await _pumpShort(tester);
    expect(menuActions, contains('confirm'));

    await tester.tap(_buttonByText('缓存选中'));
    await _pumpShort(tester);
    expect(cacheSelectedCount, 1);

    await tester.tap(find.byTooltip('更多缓存详情操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择缓存'));
    await tester.pumpAndSettle();
    await tester.tap(_buttonByText('取消'));
    await _pumpShort(tester);
    expect(cancelSelectionCount, 1);
  });

  testWidgets('缓存设置清理按钮显示确认、取消和结果反馈', (tester) async {
    var clearAllCalls = 0;
    var clearOldCalls = 0;
    var autoClean = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSettingsView(
            maxConcurrent: 3,
            autoCleanEnabled: autoClean,
            autoClearDays: 30,
            cacheSizeLimit: 500,
            statistics: null,
            cacheUsagePercentage: 0,
            isCacheOverLimit: false,
            onMaxConcurrentChanged: (_) {},
            onAutoCleanEnabledChanged: (value) => autoClean = value,
            onAutoClearDaysChanged: (_) {},
            onCacheSizeLimitChanged: (_) {},
            onClearAllCache: () async {
              clearAllCalls += 1;
              return 2;
            },
            onClearOldCache: (days) async {
              expect(days, 30);
              clearOldCalls += 1;
              return 0;
            },
          ),
        ),
      ),
    );
    await _pumpShort(tester);

    await tester.ensureVisible(find.text('自动清理旧缓存'));
    await tester.tap(find.text('自动清理旧缓存'));
    await _pumpShort(tester);
    expect(autoClean, isTrue);
    expect(clearOldCalls, 0);
    await tester.ensureVisible(find.text('清理所有缓存'));
    await tester.tap(find.text('清理所有缓存'));
    await _pumpShort(tester);

    expect(find.text('确认清理'), findsOneWidget);
    expect(find.text('确定要清理所有缓存吗？此操作不可恢复。'), findsOneWidget);
    await tester.tap(_buttonByText('取消'));
    await _pumpShort(tester);
    expect(clearAllCalls, 0);

    await tester.ensureVisible(find.text('清理旧缓存'));
    await tester.tap(find.text('清理旧缓存'));
    await _pumpShort(tester);
    expect(clearOldCalls, 0);
    expect(find.text('将删除 30 天前的章节缓存，确定继续吗？'), findsOneWidget);
    await tester.tap(_buttonByText('确定'));
    await _pumpShort(tester);
    expect(find.text('没有需要清理的旧缓存'), findsOneWidget);
    expect(clearOldCalls, 1);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();

    await tester.ensureVisible(find.text('清理所有缓存'));
    await tester.tap(find.text('清理所有缓存'));
    await _pumpShort(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: _buttonByText('确定'),
      ),
    );
    await _pumpShort(tester);

    expect(find.text('确认清理'), findsNothing);
    expect(clearAllCalls, 1);
  });

  for (final fromSettings in [true, false]) {
    testWidgets('${fromSettings ? '缓存设置' : '缓存列表'}确认旧缓存清理后不使用刚保存的保留期', (
      tester,
    ) async {
      late CacheProvider provider;
      final oldStore = SharedPreferencesStorePlatform.instance;
      final store = _DelayedRetentionStore();
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      addTearDown(() {
        SharedPreferencesStorePlatform.instance = oldStore;
        SharedPreferences.resetStatic();
      });

      late File expired;
      late File retained;
      await tester.runAsync(() async {
        provider = CacheProvider(databaseService: dbService);
        addTearDown(provider.dispose);
        addTearDown(RuleJsExecutor.instance.dispose);
        final repository = ChapterCacheRepository(databaseService: dbService);
        final directory = await repository.getBookCacheDirectory(
          'https://book.test/confirmed-retention',
        );
        Future<File> seed(int index, int age) async {
          final file = await File(
            '${directory.path}/chapter_$index.txt',
          ).writeAsString('缓存正文');
          await file.setLastAccessed(
            DateTime.now().subtract(Duration(days: age)),
          );
          return file;
        }

        expired = await seed(0, 40);
        retained = await seed(1, 16);
        await provider.initialize();
      });

      final saving = provider.setAutoClearDays(14);
      await tester.pump();
      expect(store.attempted, isTrue);
      expect(provider.autoClearDays, 30);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: fromSettings
                ? const CacheSettingsPage()
                : const CacheListPage(autoInitialize: false),
          ),
        ),
      );
      if (fromSettings) {
        await tester.ensureVisible(find.text('清理旧缓存'));
      } else {
        // The menu's completion callback opens the dialog and starts I/O.
        await tester.runAsync(() => tester.tap(find.byTooltip('更多缓存操作')));
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() => tester.tap(find.text('清理旧缓存')));
      await tester.pumpAndSettle();
      final confirmation = find.text('将删除 30 天前的章节缓存，确定继续吗？');
      expect(confirmation, findsOneWidget);

      store.release.complete();
      await tester.pump();
      expect(await saving, isTrue);
      await tester.pump();
      expect(provider.autoClearDays, 14);
      expect(confirmation, findsOneWidget);

      await tester.runAsync(() async {
        final loaded = Completer<void>();
        var loading = false;
        void onChange() {
          if (provider.isLoading) loading = true;
          if (loading && !provider.isLoading && !loaded.isCompleted) {
            loaded.complete();
          }
        }

        provider.addListener(onChange);
        try {
          await tester.tap(_buttonByText('确定'));
          await loaded.future.timeout(const Duration(seconds: 5));
        } finally {
          provider.removeListener(onChange);
        }
      });
      await tester.pumpAndSettle();
      expect(expired.existsSync(), isFalse);
      expect(retained.existsSync(), isTrue);
      expect(find.text('已清理 1 个缓存文件'), findsOneWidget);
    });
  }

  test('手动清理拒绝不支持的保留期并保留旧文件', () async {
    final repository = ChapterCacheRepository(databaseService: dbService);
    final directory = await repository.getBookCacheDirectory(
      'https://book.test/invalid-retention',
    );
    final file = await File(
      '${directory.path}/chapter_0.txt',
    ).writeAsString('缓存正文');
    await file.setLastAccessed(
      DateTime.now().subtract(const Duration(days: 100)),
    );
    final provider = CacheProvider(databaseService: dbService);
    addTearDown(provider.dispose);

    expect(await provider.clearOldCache(0), 0);
    expect(provider.error, startsWith('清理旧缓存失败'));
    expect(await file.exists(), isTrue);
  });

  test('自动清理默认关闭，重启后只删除超过保留期的章节，关闭后不再删除', () async {
    final repository = ChapterCacheRepository(databaseService: dbService);
    final directory = await repository.getBookCacheDirectory(
      'https://book.test',
    );
    Future<File> seed(String name, int age) async {
      final file = await File('${directory.path}/$name').writeAsString('正文');
      await file.setLastAccessed(DateTime.now().subtract(Duration(days: age)));
      return file;
    }

    final expired = await seed('chapter_0.txt', 16);
    final fresh = await seed('chapter_1.txt', 12);
    final notes = await seed('notes.txt', 20);
    final outside = await File(
      '${testEnvironment.tempDir.path}/chapter_2.txt',
    ).writeAsString('不属于缓存');
    await outside.setLastAccessed(
      DateTime.now().subtract(const Duration(days: 20)),
    );
    await Link(
      '${directory.parent.path}/linked',
    ).create(testEnvironment.tempDir.path);
    Future<void> restart() async {
      SharedPreferences.resetStatic();
      await CacheManagementService.cleanOnStartup(
        await SharedPreferences.getInstance(),
        dbService,
      );
    }

    await restart();
    expect(await expired.exists(), isTrue);
    final provider = CacheProvider(databaseService: dbService);
    addTearDown(provider.dispose);
    await provider.setAutoClearDays(14);
    await provider.setAutoCleanEnabled(true);
    await restart();
    expect(await expired.exists(), isFalse);
    expect(await fresh.exists(), isTrue);
    expect(await notes.exists(), isTrue);
    expect(await outside.exists(), isTrue);
    await provider.setAutoCleanEnabled(false);
    await seed('chapter_0.txt', 40);
    await restart();
    expect(await expired.exists(), isTrue);
    SharedPreferences.setMockInitialValues({
      'cache.auto_clean_enabled': true,
      'cache.auto_clear_days': -1,
    });
    await restart();
    expect(await expired.exists(), isTrue);
    final restored = CacheProvider(databaseService: dbService);
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.autoCleanEnabled, isFalse);
    expect(await restored.setAutoClearDays(0), isFalse);
    await restored.setAutoClearDays(30);
    await restart();
    expect(await expired.exists(), isTrue);
    await restored.setAutoCleanEnabled(true);
    await restart();
    expect(await expired.exists(), isFalse);
  });

  test('缓存清理服务可删除测试缓存文件', () async {
    final cacheRepository = ChapterCacheRepository(databaseService: dbService);
    final cacheService = CacheManagementService(databaseService: dbService);
    final cacheFileOne = File(
      await cacheRepository.getChapterCacheFilePath(
        'local://release-storage-clean',
        0,
      ),
    );
    final cacheFileTwo = File(
      await cacheRepository.getChapterCacheFilePath(
        'local://release-storage-clean',
        1,
      ),
    );
    await cacheFileOne.create(recursive: true);
    await cacheFileOne.writeAsString('第一章测试缓存');
    await cacheFileTwo.create(recursive: true);
    await cacheFileTwo.writeAsString('第二章测试缓存');

    expect(await cacheFileOne.exists(), isTrue);
    expect(await cacheFileTwo.exists(), isTrue);

    final deletedCount = await cacheService.clearAllCache();

    expect(deletedCount, 2);
    expect(await cacheFileOne.exists(), isFalse);
    expect(await cacheFileTwo.exists(), isFalse);
  });

  testWidgets('RSS 调试页大字模式下可重试并展开失败详情', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final urls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: RssSourceDebugPage(
          source: const RssSource(
            sourceUrl: 'https://debug.example/rss.xml',
            sourceName: '发布 RSS 调试源',
          ),
          webSocketConnector: (url) async {
            urls.add(url);
            throw const SocketException('Connection refused');
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('调试: 发布 RSS 调试源'), findsOneWidget);
    expect(find.text('调试日志'), findsOneWidget);
    expect(find.textContaining('连接失败'), findsWidgets);
    expect(urls.single, 'ws://127.0.0.1:1123/rssSourceDebug');
    expect(tester.takeException(), isNull);
    expect(find.textContaining('SocketException'), findsNothing);
    await tester.ensureVisible(find.text('重新连接'));
    await tester.tap(find.text('重新连接'));
    await tester.pumpAndSettle();
    expect(urls, hasLength(2));
    await tester.ensureVisible(find.text('错误详情'));
    await tester.tap(find.text('错误详情'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connection refused'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI 书源分析页未配置时生成显示明确错误', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AiSourceAnalysisPage()));
    await tester.pumpAndSettle();

    expect(find.text('AI 书源生成'), findsOneWidget);
    final website = find.byKey(const Key('ai-source-website'));
    await tester.ensureVisible(website);
    await tester.enterText(website, 'https://example.com');
    await tester.ensureVisible(find.text('开始生成'));
    await tester.tap(find.text('开始生成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('请先配置 API'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
  });
}

class _DelayedRetentionStore extends InMemorySharedPreferencesStore {
  _DelayedRetentionStore() : super.empty();

  final release = Completer<void>();
  bool attempted = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.${CacheManagementService.autoClearDaysKey}') {
      attempted = true;
      await release.future;
    }
    return super.setValue(valueType, key, value);
  }
}

Future<void> _pumpShort(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump(const Duration(milliseconds: 120));
}

Finder _buttonByText(String label) {
  return find.ancestor(
    of: find.text(label),
    matching: find.bySubtype<ButtonStyleButton>(),
  );
}
