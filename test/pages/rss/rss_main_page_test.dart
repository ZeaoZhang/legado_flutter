import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/pages/rss/rss_main_page.dart';
import 'package:legado_ios/pages/rss/widgets/rss_home_smart_entries.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/services/rss/rss_sort_url_resolver.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  final dbService = DatabaseService.instance;
  final sortResolver = RssSortUrlResolver.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) => createRssTestTables(db),
    );
    await dbService.setTestDatabase(db);
    for (final source in mixedRssSources()) {
      await seedRssSource(db, source);
    }
    for (final article in mixedRssArticles()) {
      await seedRssArticle(db, article);
    }
    await seedRssStar(
      db,
      rssTestStar(
        origin: 'https://alpha.example/feed.xml',
        link: 'https://shared.example/post',
        title: 'Alpha 共享链接',
      ),
    );
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
  });

  Widget harness({RssRefreshManager? refreshManager}) {
    return ChangeNotifierProvider(
      create: (_) => RSSManagementProvider(
        databaseService: dbService,
        rssRepository: RssRepository(databaseService: dbService),
        refreshManager: refreshManager,
      ),
      child: const MaterialApp(home: RssMainPage()),
    );
  }

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
  }

  test(
    'failed network refresh keeps cached articles and retries only that source',
    () async {
      final alpha = mixedRssSources()[0];
      final beta = mixedRssSources()[1];
      final repository = RssRepository(databaseService: dbService);
      final requests = <String>[];
      var alphaUnavailable = true;
      final provider = RSSManagementProvider(
        databaseService: dbService,
        rssRepository: repository,
        refreshManager: RssRefreshManager(
          service: RssRefreshService(
            repository: repository,
            fetcher: (url, {headers}) async {
              requests.add(url);
              return NetworkStrResponse.fromHtml(
                url: url,
                statusCode: url == alpha.sourceUrl && alphaUnavailable
                    ? 503
                    : 200,
                body:
                    '<rss version="2.0"><channel><title>Feed</title></channel></rss>',
              );
            },
          ),
        ),
      );
      addTearDown(provider.dispose);
      await provider.initialize();
      await provider.refreshAllEnabledSources();

      expect(provider.sourceRefreshFailed(alpha.sourceUrl), isTrue);
      expect(provider.sourceRefreshFailed(beta.sourceUrl), isFalse);
      expect(provider.refreshAllMessage, '刷新完成：成功 1，失败 1');
      expect(
        (await repository.getLatestArticlesWithRead(
          beta.sourceUrl,
        )).map((a) => a.title),
        contains('Beta 共享链接'),
      );

      requests.clear();
      alphaUnavailable = false;
      await provider.retrySourceRefresh(alpha);

      expect(requests, [alpha.sourceUrl]);
      expect(provider.sourceRefreshFailed(alpha.sourceUrl), isFalse);
      expect(provider.refreshAllMessage, '暂无更新');
      expect(
        (await repository.getLatestArticlesWithRead(
          alpha.sourceUrl,
        )).map((a) => a.title),
        contains('Alpha 共享链接'),
      );
    },
  );

  test(
    'a source with a failed category still saves the successful category',
    () async {
      final source = mixedRssSources().first.copyWith(
        singleUrl: false,
        sortUrl: '频道甲::https://alpha.example/a\n频道乙::https://alpha.example/b',
      );
      final repository = RssRepository(databaseService: dbService);
      await repository.updateSource(source);
      final service = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async => NetworkStrResponse.fromHtml(
          url: url,
          statusCode: url.endsWith('/a') ? 503 : 200,
          body:
              '<rss version="2.0"><channel><title>Feed</title><item>'
              '<title>频道乙文章</title><link>https://alpha.example/second</link>'
              '</item></channel></rss>',
        ),
      );

      final result = await service.refreshSource(source.sourceUrl);
      expect(result.inserted, 1);
      expect(result.hasPartialFailure, isTrue);
      final repeat = await service.refreshSource(source.sourceUrl);
      expect(repeat.inserted, 0);
      expect(repeat.updated, 0);
      expect(
        (await repository.getLatestArticlesWithRead(
          source.sourceUrl,
        )).map((a) => a.title),
        containsAll(['频道乙文章', 'Alpha 共享链接']),
      );
    },
  );

  test('refresh counts the final article once across channels', () async {
    final source = mixedRssSources().first.copyWith(
      singleUrl: false,
      sortUrl: '频道甲::https://alpha.example/a\n频道乙::https://alpha.example/b',
    );
    final repository = RssRepository(databaseService: dbService);
    await repository.updateSource(source);
    var finalTitle = '乙频道标题';
    final service = RssRefreshService(
      repository: repository,
      fetcher: (url, {headers}) async {
        final first = url.endsWith('/a');
        final title = first ? '甲频道标题' : finalTitle;
        return NetworkStrResponse.fromHtml(
          url: url,
          body:
              '<rss><channel><item><title>$title</title>'
              '<link>https://alpha.example/cross-channel</link>'
              '${first ? '<description>甲频道提供的摘要</description>' : ''}'
              '</item></channel></rss>',
        );
      },
    );

    final first = await service.refreshSource(source.sourceUrl);
    expect((first.fetched, first.inserted, first.updated), (1, 1, 0));
    final unchanged = await service.refreshSource(source.sourceUrl);
    expect((unchanged.inserted, unchanged.updated), (0, 0));

    finalTitle = '乙频道更新标题';
    final changed = await service.refreshSource(source.sourceUrl);
    expect((changed.inserted, changed.updated), (0, 1));
    final saved = (await repository.getLatestArticlesWithRead(
      source.sourceUrl,
    )).singleWhere((article) => article.link.endsWith('/cross-channel'));
    expect(saved.title, finalTitle);
    expect(saved.sort, '频道乙');
    expect(saved.description, '甲频道提供的摘要');
  });

  testWidgets('RSS home retries only the source with a malformed channel', (
    tester,
  ) async {
    final alpha = mixedRssSources().first.copyWith(
      singleUrl: false,
      sortUrl: '频道甲::https://alpha.example/a\n频道乙::https://alpha.example/b',
    );
    final repository = RssRepository(databaseService: dbService);
    await tester.runAsync(() => repository.updateSource(alpha));
    final requests = <String>[];
    var malformed = true;
    final manager = RssRefreshManager(
      service: RssRefreshService(
        repository: repository,
        sortUrlResolver: sortResolver,
        fetcher: (url, {headers}) async {
          requests.add(url);
          final path = Uri.parse(url).path;
          final item = path == '/a' || path == '/b'
              ? '<item><title>文章 $path</title>'
                    '<link>https://alpha.example/post$path</link></item>'
              : '';
          return NetworkStrResponse.fromHtml(
            url: url,
            body: path == '/b' && malformed
                ? '<rss><channel>'
                : '<rss><channel>$item</channel></rss>',
          );
        },
      ),
    );
    await tester.pumpWidget(harness(refreshManager: manager));
    await pumpUntilFound(tester, find.text('Alpha 源'));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新全部'));

    final retry = find.byTooltip('Alpha 源刷新失败，重试');
    await pumpUntilFound(tester, retry);
    expect(find.textContaining('部分失败 1'), findsOneWidget);
    expect(find.byTooltip('Beta 源刷新失败，重试'), findsNothing);
    final before = await tester.runAsync(
      () => repository.getLatestArticlesWithRead(alpha.sourceUrl),
    );
    expect(before!.map((article) => article.title), contains('文章 /a'));

    requests.clear();
    malformed = false;
    await tester.tap(retry);
    await pumpUntilFound(tester, find.text('已刷新 1 个订阅源'));
    expect(retry, findsNothing);
    expect(requests, ['https://alpha.example/a', 'https://alpha.example/b']);
    final after = await tester.runAsync(
      () => repository.getLatestArticlesWithRead(alpha.sourceUrl),
    );
    expect(
      after!.map((article) => article.title),
      containsAll(['文章 /a', '文章 /b']),
    );
  });

  testWidgets('RSS home retries only the source with a failed next page', (
    tester,
  ) async {
    final alpha = mixedRssSources().first.copyWith(
      singleUrl: false,
      sortUrl: '频道::https://alpha.example/list?page={{page}}',
    );
    final repository = RssRepository(databaseService: dbService);
    await tester.runAsync(() => repository.updateSource(alpha));
    final requests = <String>[];
    var pageTwoUnavailable = true;
    final manager = RssRefreshManager(
      service: RssRefreshService(
        repository: repository,
        sortUrlResolver: sortResolver,
        fetcher: (url, {headers}) async {
          requests.add(url);
          final page = int.tryParse(
            Uri.parse(url).queryParameters['page'] ?? '',
          );
          final item = page == 1 || page == 2
              ? '<item><title>分页文章 $page</title>'
                    '<link>https://alpha.example/item/$page</link></item>'
              : '';
          return NetworkStrResponse.fromHtml(
            url: url,
            statusCode: page == 2 && pageTwoUnavailable ? 503 : 200,
            body:
                '<rss version="2.0"><channel><title>Feed</title>'
                '$item</channel></rss>',
          );
        },
      ),
    );
    await tester.pumpWidget(harness(refreshManager: manager));
    await pumpUntilFound(tester, find.text('Alpha 源'));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新全部'));

    final retry = find.byTooltip('Alpha 源刷新失败，重试');
    await pumpUntilFound(tester, retry);
    expect(retry, findsOneWidget);
    expect(find.textContaining('部分失败 1'), findsOneWidget);
    expect(find.text('暂无更新'), findsNothing);
    expect(find.byTooltip('Beta 源刷新失败，重试'), findsNothing);
    final first = await tester.runAsync(
      () => repository.getLatestArticlesWithRead(alpha.sourceUrl),
    );
    expect(first!.map((article) => article.title), contains('分页文章 1'));

    requests.clear();
    await tester.tap(retry);
    await tester.pump();
    await pumpUntilFound(tester, find.textContaining('部分失败 1'));
    expect(find.textContaining('部分失败 1'), findsOneWidget);
    expect(find.text('暂无更新'), findsNothing);
    expect(requests, [
      'https://alpha.example/list?page=1',
      'https://alpha.example/list?page=2',
    ]);

    requests.clear();
    pageTwoUnavailable = false;
    await tester.tap(retry);
    await pumpUntilFound(tester, find.text('已刷新 1 个订阅源'));
    expect(retry, findsNothing);
    expect(requests, [
      for (var page = 1; page <= 4; page++)
        'https://alpha.example/list?page=$page',
    ]);
    final completed = await tester.runAsync(
      () => repository.getLatestArticlesWithRead(alpha.sourceUrl),
    );
    expect(
      completed!
          .where((article) => article.title.startsWith('分页文章'))
          .map((article) => article.title),
      unorderedEquals(['分页文章 1', '分页文章 2']),
    );
  });

  testWidgets('批选时逐行切换，不跳到文章，取消恢复入口', (tester) async {
    await tester.pumpWidget(harness());
    await pumpUntilFound(tester, find.text('Alpha 源'));
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey('rss-smart-count-all')),
    );
    await tester.tap(find.byTooltip('Alpha 源的更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 1 项'), findsOneWidget);
    await tester.tap(find.text('Beta 源'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 2 项'), findsOneWidget);
    await tester.tap(find.text('Alpha 源'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 1 项'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('全部文章'), findsOneWidget);
    expect(find.text('删除'), findsNothing);
  });

  testWidgets('最近打开的订阅源在原分组首行，重开首页也不重复展示', (tester) async {
    await tester.runAsync(
      () => seedRssSource(
        db,
        rssTestSource(
          url: 'https://third.example/feed',
          name: '同组订阅',
          group: '设计',
          customOrder: 3,
        ),
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const RssMainPage()),
        GoRoute(
          path: AppRouter.rssSplitView,
          builder: (_, _) => const Scaffold(body: Text('订阅内容')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => RSSManagementProvider(
          databaseService: dbService,
          rssRepository: RssRepository(databaseService: dbService),
        ),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey('rss-smart-count-all')),
    );
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('科技'), lessThan(top('设计')));
    expect(top('Beta 源'), lessThan(top('同组订阅')));
    await tester.tap(find.text('同组订阅'));
    await tester.pumpAndSettle();
    expect(find.text('订阅内容'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    void checkOrder() {
      expect(find.text('同组订阅'), findsOneWidget);
      expect(top('设计'), lessThan(top('同组订阅')));
      expect(top('同组订阅'), lessThan(top('Beta 源')));
      expect(top('Beta 源'), lessThan(top('科技')));
    }

    checkOrder();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(harness());
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey('rss-smart-count-all')),
    );
    checkOrder();
  });

  testWidgets('RSS home shows smart entries and grouped enabled sources', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 源'));

    expect(find.text('全部文章'), findsOneWidget);
    expect(find.text('未读'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('科技'), findsOneWidget);
    expect(find.text('设计'), findsOneWidget);
    expect(find.text('Alpha 源'), findsOneWidget);
    expect(find.text('Beta 源'), findsOneWidget);
    expect(find.text('禁用源'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets(
    'RSS home exposes add management and refresh through ellipsis menu',
    (tester) async {
      await tester.pumpWidget(harness());
      await tester.pump();
      await pumpUntilFound(tester, find.text('Alpha 源'));

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();

      expect(find.text('添加订阅'), findsOneWidget);
      expect(find.text('订阅管理'), findsOneWidget);
      expect(find.text('刷新全部'), findsOneWidget);
    },
  );

  testWidgets('RSS home empty state keeps Add in the toolbar menu only', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await db.delete('rss_articles');
      await db.delete('rss_stars');
      await db.delete('rss_sources');
    });
    await tester.pumpWidget(harness());
    await tester.pump();
    await pumpUntilFound(tester, find.text('暂无订阅'));

    expect(find.text('暂无订阅'), findsOneWidget);
    expect(find.text('添加订阅'), findsNothing);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('添加订阅').hitTestable(), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets(
    'smart entries remain visible when no source is enabled but stars exist',
    (tester) async {
      await tester.runAsync(() async {
        await db.update('rss_sources', {'enabled': 0});
      });
      await tester.pumpWidget(harness());
      await tester.pump();
      await pumpUntilFound(tester, find.text('全部文章'));

      expect(find.text('全部文章'), findsOneWidget);
      expect(find.text('未读'), findsOneWidget);
      expect(find.text('收藏'), findsOneWidget);
      // Empty state appears in the source section area, not full-page
      expect(find.text('暂无启用的订阅'), findsOneWidget);
      expect(find.text('Alpha 源'), findsNothing);
    },
  );

  testWidgets('RSS home menu and smart entries expose semantic labels', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(harness());
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 源'));

    expect(find.bySemanticsLabel(RegExp('全部文章')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('未读')), findsOneWidget);
    expect(find.bySemanticsLabel('更多'), findsOneWidget);
    expect(find.byTooltip('Alpha 源的更多操作'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('smart entries hide count badges when counts are unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RssHomeSmartEntries(
          allCount: null,
          unreadCount: null,
          starredCount: null,
          onAllTap: () {},
          onUnreadTap: () {},
          onStarredTap: () {},
        ),
      ),
    );

    expect(find.byKey(const ValueKey('rss-smart-count-all')), findsNothing);
    expect(find.byKey(const ValueKey('rss-smart-count-unread')), findsNothing);
    expect(find.byKey(const ValueKey('rss-smart-count-starred')), findsNothing);
  });
}
