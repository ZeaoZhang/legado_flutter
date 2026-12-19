import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_split_view_page.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_tile.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/utils/routes/rss_routes.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

class _DelayedRepository extends RssRepository {
  _DelayedRepository({required super.databaseService});
  final release = Completer<void>();
  bool pending = true;

  @override
  Future<List<RssSource>> getAllSources({String? orderBy}) async {
    final sources = await super.getAllSources(orderBy: orderBy);
    if (pending) {
      pending = false;
      await release.future;
    }
    return sources;
  }
}

void main() {
  const oldUrl = 'https://example.invalid/a';
  const newUrl = 'https://example.invalid/b';
  const link = 'https://example.invalid/post';
  final source = rssTestSource(url: oldUrl, name: '原源');
  final service = DatabaseService.instance;
  late Database db;
  setUp(() async {
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await createRssTestTables(db);
    await service.setTestDatabase(db);
    await seedRssSource(db, source);
    await seedRssArticle(
      db,
      rssTestArticle(origin: oldUrl, link: link, title: '缓存文章'),
    );
    await seedRssStar(
      db,
      rssTestStar(origin: oldUrl, link: link, title: '缓存文章'),
    );
  });
  tearDown(() async {
    service.clearTestDatabase();
    await db.close();
  });

  for (final (before, after, cancel, rename, loading) in [
    (840, 839, false, false, false),
    (839, 840, false, false, false),
    (840, 839, true, false, false),
    (839, 840, false, true, false),
    (840, 840, false, true, true),
    (839, 839, false, false, true),
  ]) {
    testWidgets('$before→$after 编辑中变布局 取消=$cancel 同址=$rename 加载中=$loading', (
      tester,
    ) async {
      final repo = _DelayedRepository(databaseService: service);
      if (!loading) repo.release.complete();
      final requests = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => RssSplitViewPage(
              source: source,
              repository: repo,
              refreshInvoker: (url, {bool force = false}) async {
                requests.add(url);
                return RssRefreshTask(sourceUrl: url, force: force)..complete(
                  const RssRefreshResult(
                    fetched: 0,
                    inserted: 0,
                    updated: 0,
                    perSortCount: {},
                    duration: Duration.zero,
                  ),
                );
              },
            ),
          ),
          ...getRssRoutes(),
        ],
      );
      addTearDown(router.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(Size(before.toDouble(), 800));
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => RssStarProvider()),
            ChangeNotifierProvider(
              create: (_) => RSSManagementProvider(databaseService: service),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      if (!loading) await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('文章列表选项'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('编辑源'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, '新标题');
      if (!rename) await tester.enterText(fields.at(1), newUrl);
      await tester.binding.setSurfaceSize(Size(after.toDouble(), 800));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (cancel) {
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃修改'));
      } else {
        await tester.tap(find.text('保存'));
      }
      await tester.pumpAndSettle();
      final url = cancel || rename ? oldUrl : newUrl;
      void verifyList() {
        expect(find.text(cancel ? '原源' : '新标题'), findsOneWidget);
        expect(find.text('缓存文章'), findsOneWidget);
        expect(
          tester.widget<RssArticleTile>(find.byType(RssArticleTile)).isStarred,
          isTrue,
        );
        expect(
          find.byKey(ValueKey('rss-article-row-$url@$link')),
          findsOneWidget,
        );
      }

      verifyList();
      if (loading) {
        repo.release.complete();
        await tester.pumpAndSettle();
        verifyList();
      }
      await tester.tap(find.byTooltip('刷新订阅'));
      await tester.pumpAndSettle();
      expect(requests, [url]);
    });
  }
}
