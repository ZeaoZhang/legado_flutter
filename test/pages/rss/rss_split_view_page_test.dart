import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/pages/rss/rss_articles_page.dart';
import 'package:legado_ios/pages/rss/rss_split_view_page.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_list_pane.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_tile.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/rss_read_record_key.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  final dbService = DatabaseService.instance;

  setUp(() async {
    db = await openDatabase(inMemoryDatabasePath, version: 1, onCreate: (db, version) => createRssTestTables(db));
    await dbService.setTestDatabase(db);
    final source = rssTestSource(url: 'https://split.example/feed.xml', name: '分栏源');
    await seedRssSource(db, source);
    await seedRssArticle(db, rssTestArticle(origin: source.sourceUrl, link: 'https://split.example/a', title: '分栏文章 A', content: rssLongContent('分栏正文 A')));
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
  });

  Widget harness(Widget child) => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => RssStarProvider(repository: RssStarRepository(databaseService: dbService))),
      ChangeNotifierProvider(create: (_) => RssReaderSettingsProvider()),
    ],
    child: MaterialApp(home: child),
  );

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      if (finder.evaluate().isNotEmpty) return;
    }
  }

  testWidgets('split view switches exactly at the 840dp breakpoint', (tester) async {
    final source = rssTestSource(url: 'https://split.example/feed.xml', name: '分栏源');

    await tester.binding.setSurfaceSize(const Size(839, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(harness(RssSplitViewPage(source: source, repository: RssRepository(databaseService: dbService))));
    await tester.pump();
    await pumpUntilFound(tester, find.byType(RssArticlesPage));

    expect(find.byType(RssArticlesPage), findsOneWidget);
    expect(find.byKey(const ValueKey('rss-split-left-pane')), findsNothing);

    await tester.binding.setSurfaceSize(const Size(840, 800));
    await tester.pumpWidget(harness(RssSplitViewPage(source: source, repository: RssRepository(databaseService: dbService))));
    await tester.pump();
    await pumpUntilFound(tester, find.text('分栏文章 A'));

    expect(find.byType(RssArticleListPane), findsOneWidget);
    expect(find.byKey(const ValueKey('rss-split-divider')), findsOneWidget);
  });

  testWidgets('wide split view renders shared list pane and detail area', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final source = rssTestSource(url: 'https://split.example/feed.xml', name: '分栏源');

    await tester.pumpWidget(harness(RssSplitViewPage(source: source, repository: RssRepository(databaseService: dbService))));
    await tester.pump();
    await pumpUntilFound(tester, find.text('分栏文章 A'));

    expect(find.byType(RssArticleListPane), findsOneWidget);
    expect(find.text('分栏文章 A'), findsWidgets);
    await tester.tap(find.text('分栏文章 A').first);
    await pumpUntilFound(tester, find.byTooltip('收藏'));
    final actions = ['收藏', '重新提取正文', '网页查看', '浏览器打开', '阅读设置'];
    double right = 0;
    for (final label in actions) {
      final rect = tester.getRect(find.byTooltip(label));
      expect(rect.left, greaterThanOrEqualTo(right));
      expect(rect.shortestSide, greaterThanOrEqualTo(44));
      right = rect.right;
    }
    expect(right, lessThanOrEqualTo(1000));
  });

  testWidgets('selecting an article through the split callback persists its read record', (tester) async {
    final source = rssTestSource(url: 'https://split.example/feed.xml', name: '分栏源');
    RssArticle? selected;

    await tester.pumpWidget(harness(RssArticleListPane(
      scope: RssArticleListScope.source(source),
      repository: RssRepository(databaseService: dbService),
      onArticleSelected: (article) => selected = article,
    )));
    await tester.pump();
    await pumpUntilFound(tester, find.text('分栏文章 A'));

    final row = find.byKey(const ValueKey('rss-article-row-https://split.example/feed.xml@https://split.example/a'));
    await tester.tap(row);
    // Let the async _openArticle (including markArticleRead) complete.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();

    // Callback must receive an article already marked read.
    expect(selected, isNotNull);
    expect(selected!.read, isTrue);

    // The read record must exist in the database before the callback fired.
    late final List<Map<String, dynamic>> records;
    await tester.runAsync(() async {
      records = await db.query(
        RssRepository.rssReadRecordTable,
        where: 'record = ?',
        whereArgs: [RssReadRecordKey.forArticle(source.sourceUrl, 'https://split.example/a')],
      );
    });
    expect(records, hasLength(1));
  });

  testWidgets('split divider drags and double-tap resets', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final source = rssTestSource(url: 'https://split.example/feed.xml', name: '分栏源');

    await tester.pumpWidget(harness(RssSplitViewPage(source: source, repository: RssRepository(databaseService: dbService))));
    await tester.pump();
    await pumpUntilFound(tester, find.byKey(const ValueKey('rss-split-left-pane')));

    final leftPane = find.byKey(const ValueKey('rss-split-left-pane'));
    final before = tester.getSize(leftPane).width;
    await tester.drag(find.byKey(const ValueKey('rss-split-divider')), const Offset(80, 0));
    await tester.pump();
    final afterDrag = tester.getSize(leftPane).width;
    expect(afterDrag, greaterThan(before));

    await tester.tap(find.byKey(const ValueKey('rss-split-divider')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('rss-split-divider')));
    await tester.pump();
    expect(tester.getSize(leftPane).width, closeTo(350, 2));
    await tester.pump(const Duration(milliseconds: 500));
  });
}
