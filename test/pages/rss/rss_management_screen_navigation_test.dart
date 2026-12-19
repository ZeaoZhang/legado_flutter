import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/pages/rss/rss_management_screen.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';
import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await createRssTestTables(db);
      },
    );
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  testWidgets('订阅菜单进入批量模式，取消删除不会移除订阅', (tester) async {
    final source = rssTestSource(name: '城市阅读手记');
    await tester.runAsync(() => seedRssSource(testDb, source));
    final provider = RSSManagementProvider(databaseService: dbService);
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: RSSManagementScreen()),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text(source.sourceName).evaluate().isNotEmpty) break;
    }
    await tester.tap(find.byTooltip('订阅菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('批量选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(source.sourceName));
    await tester.pumpAndSettle();
    expect(provider.selectedCount, 1);
    await tester.tap(find.byTooltip('选择选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消选择'));
    await tester.pumpAndSettle();
    expect(provider.selectedCount, 0);
    await tester.tap(find.text(source.sourceName));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.text('批量删除确认'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('批量删除确认'), findsNothing);
    expect(find.text(source.sourceName), findsOneWidget);
    final saved = await tester.runAsync(() => testDb.query('rss_sources'));
    expect(saved, hasLength(1));
  });

  testWidgets('RSS 管理页作为初始路由打开时返回按钮回到首页', (tester) async {
    late GoRouter router;
    router = GoRouter(
      initialLocation: AppRouter.rssSourceManagement,
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (context, state) => const Scaffold(body: Text('首页')),
        ),
        GoRoute(
          path: AppRouter.rssSourceManagement,
          builder: (context, state) => ChangeNotifierProvider(
            create: (_) => RSSManagementProvider(databaseService: dbService),
            child: const RSSManagementScreen(),
          ),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, '/rss-sources');
    expect(find.text('RSS订阅管理'), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.back).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, '/');
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('RSS 管理页 fallback 回首页时恢复 RSS 一级标签', (tester) async {
    final appProvider = AppProvider();
    addTearDown(appProvider.dispose);

    late GoRouter router;
    router = GoRouter(
      initialLocation: AppRouter.rssSourceManagement,
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (context, state) => ChangeNotifierProvider.value(
            value: appProvider,
            child: const _HomeTabProbe(),
          ),
        ),
        GoRoute(
          path: AppRouter.rssSourceManagement,
          builder: (context, state) => MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: appProvider),
              ChangeNotifierProvider(
                create: (_) =>
                    RSSManagementProvider(databaseService: dbService),
              ),
            ],
            child: const RSSManagementScreen(),
          ),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(CupertinoIcons.back).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, AppRouter.home);
    expect(find.text('tab:2'), findsOneWidget);
  });

  testWidgets('RSS 管理页位于可 pop 壳层时返回按钮仍能离开当前页', (tester) async {
    final router = GoRouter(
      initialLocation: '/shell/rss',
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (context, state) => const Scaffold(body: Text('首页')),
        ),
        GoRoute(
          path: '/shell',
          builder: (context, state) => const Scaffold(body: Text('壳层')),
          routes: [
            GoRoute(
              path: 'rss',
              builder: (context, state) => ChangeNotifierProvider(
                create: (_) =>
                    RSSManagementProvider(databaseService: dbService),
                child: const RSSManagementScreen(),
              ),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, '/shell/rss');
    expect(find.text('RSS订阅管理'), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.back).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(router.routeInformationProvider.value.uri.path, '/shell');
    expect(find.text('壳层'), findsOneWidget);
  });
}

class _HomeTabProbe extends StatelessWidget {
  const _HomeTabProbe();

  @override
  Widget build(BuildContext context) {
    final tabIndex = context.watch<AppProvider>().currentMainTabIndex;
    return Scaffold(body: Text('tab:$tabIndex'));
  }
}
