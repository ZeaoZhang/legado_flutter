import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = DatabaseService.instance;
  final book = Book(bookUrl: 'local://toc', name: '目录样书');
  late Database db;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await service.recreateSchemaForTest(db);
    await service.setTestDatabase(db);
    await BookRepository().insertOrUpdateBook(book);
    await ChapterRepository().insertOrUpdateChapters([
      for (var i = 0; i < 3; i++)
        BookChapter(
          bookUrl: book.bookUrl,
          url: 'local://$i',
          title: '河岸$i',
          index: i,
        ),
    ]);
  });
  tearDown(() async {
    await db.close();
    service.clearTestDatabase();
  });
  testWidgets('长目录按原始索引定位当前章节，支持倒序和空标题搜索', (tester) async {
    await ChapterRepository().insertOrUpdateChapters([
      for (var i = 3; i < 600; i++)
        BookChapter(
          bookUrl: book.bookUrl,
          url: 'local://$i',
          title: i == 420 ? '第 章' : '长目录第${i + 1}章 雨夜',
          index: i,
          isVip: i.isEven,
          isVolume: i % 13 == 0,
        ),
    ]);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('起点')),
        ...getBookRoutes(),
      ],
    );
    addTearDown(router.dispose);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(prefs)),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final result = tester
        .element(find.text('起点'))
        .pushToToc(book: book, currentChapterIndex: 420);
    await tester.pumpAndSettle();
    for (final reverse in [false, true]) {
      if (reverse) {
        await tester.tap(find.text('正序'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('定位到当前章节'));
      await tester.pumpAndSettle();
      expect(find.text('当前阅读').hitTestable(), findsOneWidget);
      expect(find.text('第 章'), findsNothing);
    }
    await tester.tap(find.byTooltip('搜索章节'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第 421 章');
    await tester.pumpAndSettle();
    expect(find.text('第421章', findRichText: true), findsOneWidget);
    await tester.tap(find.text('第421章', findRichText: true));
    await tester.pumpAndSettle();
    expect(await result, 420);
    RuleJsExecutor.instance.dispose();
  });

  testWidgets('搜索章号扣除卷头但点击仍返回原始索引', (tester) async {
    await ChapterRepository().replaceToc(book, [
      BookChapter(
        bookUrl: book.bookUrl,
        url: '第一卷0',
        title: '第一卷',
        isVolume: true,
        index: 0,
      ),
      BookChapter(
        bookUrl: book.bookUrl,
        url: 'local://1',
        title: '启程',
        index: 1,
      ),
    ]);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('起点')),
        ...getBookRoutes(),
      ],
    );
    addTearDown(router.dispose);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(prefs)),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final result = tester.element(find.text('起点')).pushToToc(book: book);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索章节'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1');
    await tester.pumpAndSettle();
    expect(find.text('第1章'), findsOneWidget);
    await tester.tap(find.text('启程', findRichText: true));
    await tester.pumpAndSettle();
    expect(await result, 1);
    RuleJsExecutor.instance.dispose();
  });

  testWidgets('保存位置与标题不符且跨卷重名时不标记当前阅读，仍可手动选择', (tester) async {
    final saved = book.copyWith(durChapterIndex: 0, durChapterTitle: '第1章');
    await BookRepository().insertOrUpdateBook(saved);
    await ChapterRepository().insertOrUpdateChapters([
      for (final (index, title) in [
        '第0章 序章',
        '第一卷',
        '第1章',
        '第二卷',
        '第1章',
      ].indexed)
        BookChapter(
          bookUrl: book.bookUrl,
          url: 'local://$index',
          index: index,
          title: title,
          isVolume: title.endsWith('卷'),
        ),
    ]);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('起点')),
        ...getBookRoutes(),
      ],
    );
    addTearDown(router.dispose);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(prefs)),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final result = tester.element(find.text('起点')).pushToToc(book: saved);
    await tester.pumpAndSettle();
    expect(find.text('当前阅读'), findsNothing);
    final duplicates = find.text('第1章', findRichText: true);
    expect(duplicates, findsNWidgets(2));
    await tester.tap(duplicates.last);
    await tester.pumpAndSettle();
    expect(await result, 4);
    RuleJsExecutor.instance.dispose();
  });

  testWidgets('独立目录进入章节搜索，清空后选择返回原章节索引', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('起点')),
        ...getBookRoutes(),
      ],
    );
    addTearDown(router.dispose);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(prefs)),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final result = tester.element(find.text('起点')).pushToToc(book: book);
    await tester.pumpAndSettle();
    expect(find.text('目录 (3章)'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索章节'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '无匹配');
    await tester.pumpAndSettle();
    expect(find.text('未找到匹配的章节'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('河岸0'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索章节'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '岸1');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('清空章节搜索'));
    await tester.pumpAndSettle();
    expect(find.text('输入关键词搜索章节'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '岸2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('河岸2', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('起点'), findsOneWidget);
    expect(await result, 2);
    RuleJsExecutor.instance.dispose();
  });
}
