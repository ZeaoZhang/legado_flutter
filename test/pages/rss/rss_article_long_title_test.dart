import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_list_pane.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  final dbService = DatabaseService.instance;
  const longName = '这是一个非常非常长的订阅源名称用于验证窄屏最大字号下头部不会挤没文章列表区域并且保留完整无障碍名称';
  final source = rssTestSource(
    url: 'https://long.example/feed.xml',
    name: longName,
  );

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) => createRssTestTables(db),
    );
    await dbService.setTestDatabase(db);
    await seedRssSource(db, source);
    await seedRssArticle(
      db,
      rssTestArticle(
        origin: source.sourceUrl,
        link: 'https://long.example/a',
        title: '长标题源的文章',
        content: rssLongContent('正文'),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
  });

  Widget harness(Widget child) => MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) => RssStarProvider(
          repository: RssStarRepository(databaseService: dbService),
        ),
      ),
      ChangeNotifierProvider(create: (_) => RssReaderSettingsProvider()),
    ],
    child: MaterialApp(
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(3),
        ),
        child: app!,
      ),
      home: child,
    ),
  );

  testWidgets('280pt 分栏和最大字号下长源名限制高度且文章仍可点击', (tester) async {
    await tester.binding.setSurfaceSize(const Size(280, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RssArticle? selected;
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: RssRepository(databaseService: dbService),
          onArticleSelected: (article) => selected = article,
        ),
      ),
    );
    await tester.pump();
    final row = find.byKey(
      const ValueKey(
        'rss-article-row-https://long.example/feed.xml@https://long.example/a',
      ),
    );
    for (var i = 0; i < 30 && row.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(row, findsOneWidget);
    final title = find.text(longName);
    expect(title, findsOneWidget);
    expect(tester.widget<Text>(title).maxLines, 2);
    expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
    expect(find.bySemanticsLabel(longName), findsOneWidget);
    final rect = tester.getRect(row);
    expect(rect.top, lessThan(600));
    expect(rect.height, greaterThan(0));
    await tester.tap(row);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
    expect(selected, isNotNull);
    semantics.dispose();
  });
}
