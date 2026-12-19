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
