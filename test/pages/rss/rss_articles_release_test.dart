import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/pages/rss/rss_articles_page.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/pages/rss/rss_split_view_page.dart';
import 'package:legado_ios/providers/rss_articles_provider.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/utils/rss_read_record_key.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;
  late RssSource source;
  late _InMemoryRssRepository pageRepository;

  Future<void> seedRssData() async {
    source = const RssSource(
      sourceUrl: 'https://release-rss.example/feed.xml',
      sourceName: '发布测试 RSS',
      sourceGroup: '发布测试',
      contentRenderMode: 2,
    );
    final repository = RssRepository(databaseService: dbService);
    await repository.insertOrUpdateSource(source);
    await repository.insertOrUpdateArticles([
      RssArticle(
        origin: source.sourceUrl,
        link: 'https://release-rss.example/a',
        title: '发布测试文章 A',
        order: 2,
        pubDate: 'Tue, 19 May 2026 10:00:00 +0800',
        description: '<p>摘要 A</p>',
        content: rssLongContent('正文 A'),
      ),
      RssArticle(
        origin: source.sourceUrl,
        link: 'https://release-rss.example/b',
        title: '发布测试文章 B',
        order: 1,
        pubDate: 'Tue, 19 May 2026 09:00:00 +0800',
        description: '<p>摘要 B</p>',
        content: rssLongContent('正文 B'),
      ),
    ]);
    pageRepository = _InMemoryRssRepository(
      source: source,
      articles: [
        RssArticle(
          origin: source.sourceUrl,
          link: 'https://release-rss.example/a',
          title: '发布测试文章 A',
          order: 2,
          pubDate: '2026-05-19T10:00:00+08:00',
          description: '<p>摘要 A</p>',
          content: rssLongContent('正文 A'),
        ),
        RssArticle(
          origin: source.sourceUrl,
          link: 'https://release-rss.example/b',
          title: '发布测试文章 B',
          order: 1,
          pubDate: '2026-05-19T09:00:00+08:00',
          description: '<p>摘要 B</p>',
          content: rssLongContent('正文 B'),
        ),
      ],
    );
  }

  Future<RssRefreshTask> noOpRefresh(
    String sourceUrl, {
    bool force = false,
  }) async {
    final task = RssRefreshTask(sourceUrl: sourceUrl, force: force);
    task.complete(
      const RssRefreshResult(
        fetched: 0,
        inserted: 0,
        updated: 0,
        perSortCount: <String, int>{},
        duration: Duration.zero,
      ),
    );
    return task;
  }

  Widget withStarProvider(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) =>
              RssStarProvider(repository: _InMemoryRssStarRepository()),
        ),
        ChangeNotifierProvider(create: (_) => RssReaderSettingsProvider()),
      ],
      child: MaterialApp(home: child),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await createRssTestTables(db);
      },
    );
    await dbService.setTestDatabase(testDb);
    await seedRssData();
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('RSS 文章 Provider 可加载文章并标记已读', () async {
    final provider = RssArticlesProvider(
      repository: RssRepository(databaseService: dbService),
      refreshInvoker: noOpRefresh,
    );

    await provider.initialize(source);

    expect(provider.hasArticles, isTrue);
    expect(provider.sortedAndFilteredArticles.map((a) => a.title), [
      '发布测试文章 A',
      '发布测试文章 B',
    ]);

    await provider.markArticleRead(provider.articles.first);
    expect(provider.articles.first.read, isTrue);
    expect(
      Sqflite.firstIntValue(
        await testDb.rawQuery('SELECT COUNT(*) FROM rss_read_records'),
      ),
      1,
    );

    provider.dispose();
  });

  test('RSS ArticlesProvider loads all scope from aggregate query', () async {
    final provider = RssArticlesProvider(
      repository: RssRepository(databaseService: dbService),
      refreshInvoker: noOpRefresh,
    );
    addTearDown(provider.dispose);

    await provider.initializeScope(const RssArticleListScope.all());

    expect(provider.scope.title, '全部文章');
    expect(provider.hasArticles, isTrue);
    expect(provider.sourceByUrl[source.sourceUrl]?.sourceName, '发布测试 RSS');
  });

  test(
    'RSS ArticlesProvider preserves existing articles when source refresh fails',
    () async {
      final provider = RssArticlesProvider(
        repository: RssRepository(databaseService: dbService),
        refreshInvoker: (sourceUrl, {force = false}) async {
          final task = RssRefreshTask(sourceUrl: sourceUrl, force: force);
          Future.microtask(() => task.fail(StateError('network down')));
          return task;
        },
      );
      addTearDown(provider.dispose);

      await provider.initialize(source);
      expect(provider.hasArticles, isTrue);

      await provider.refresh(force: true);

      expect(provider.hasArticles, isTrue);
      expect(provider.inlineError, contains('刷新失败'));
    },
  );

  test('RSS 文章 Provider 批量删除仅删除选中的源文章', () async {
    const duplicateSource = RssSource(
      sourceUrl: 'https://release-rss.example/duplicate.xml',
      sourceName: '重复链接 RSS',
      sourceGroup: '发布测试',
    );
    const duplicateLink = 'https://release-rss.example/a';
    final repository = RssRepository(databaseService: dbService);
    await repository.insertOrUpdateSource(duplicateSource);
    await repository.insertOrUpdateArticle(
      RssArticle(
        origin: duplicateSource.sourceUrl,
        link: duplicateLink,
        title: '重复链接文章',
        order: 3,
        content: rssLongContent('重复链接正文'),
      ),
    );
    await repository.markArticleAsRead(
      origin: source.sourceUrl,
      link: duplicateLink,
    );
    await repository.markArticleAsRead(
      origin: duplicateSource.sourceUrl,
      link: duplicateLink,
    );

    final provider = RssArticlesProvider(
      repository: repository,
      refreshInvoker: noOpRefresh,
    );
    await provider.initialize(source);
    provider.enterSelectionMode();
    provider.toggleArticleSelection(
      provider.articles.firstWhere((article) => article.link == duplicateLink),
    );

    await provider.batchDelete();

    expect(
      (await repository.getArticlesByOrigin(
        source.sourceUrl,
      )).any((article) => article.link == duplicateLink),
      isFalse,
    );
    expect(
      (await repository.getArticlesByOrigin(
        duplicateSource.sourceUrl,
      )).single.link,
      duplicateLink,
    );
    expect(
      await repository.isRead(
        RssReadRecordKey.forArticle(source.sourceUrl, duplicateLink),
      ),
      isFalse,
    );
    expect(
      await repository.isRead(
        RssReadRecordKey.forArticle(duplicateSource.sourceUrl, duplicateLink),
      ),
      isTrue,
    );

    provider.dispose();
  });

  test('RSS 文章 Provider 清空文章会清理复合阅读记录', () async {
    const duplicateLink = 'https://release-rss.example/a';
    final repository = RssRepository(databaseService: dbService);
    await repository.markArticleAsRead(
      origin: source.sourceUrl,
      link: duplicateLink,
    );

    final provider = RssArticlesProvider(
      repository: repository,
      refreshInvoker: noOpRefresh,
    );
    await provider.initialize(source);

    await provider.deleteAllArticles();

    expect(await repository.getArticlesByOrigin(source.sourceUrl), isEmpty);
    expect(
      await repository.isRead(
        RssReadRecordKey.forArticle(source.sourceUrl, duplicateLink),
      ),
      isFalse,
    );

    provider.dispose();
  });

  testWidgets('RSS 文章列表页可从数据库打开并展示文章', (tester) async {
    await tester.pumpWidget(
      withStarProvider(
        RssArticlesPage(
          source: source,
          refreshInvoker: noOpRefresh,
          repository: pageRepository,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(find.text('发布测试 RSS'), findsWidgets);
    expect(find.text('发布测试文章 A'), findsOneWidget);
    expect(find.text('发布测试文章 B'), findsOneWidget);
  });

  testWidgets('RSS 阅读内容原生模式显示原生正文', (tester) async {
    final article = RssArticle(
      origin: source.sourceUrl,
      link: '',
      content: '<p>Native body text</p>',
    );

    await tester.pumpWidget(
      withStarProvider(
        RssArticleReaderContent(
          article: article,
          source: const RssSource(
            sourceUrl: 'https://release-rss.example/feed.xml',
            sourceName: '发布测试 RSS',
            contentRenderMode: ContentRenderMode.native,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Native body text'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('rss-native-reader-surface')),
      findsOneWidget,
    );
    expect(find.byType(WebViewWidget), findsNothing);
  });

  testWidgets('RSS 阅读内容显示封面图时仍走原生阅读路径', (tester) async {
    final article = RssArticle(
      origin: source.sourceUrl,
      link: '',
      content: '<p>Native body text with image</p>',
      image: 'https://img.example.com/a.jpg',
    );

    await tester.pumpWidget(
      withStarProvider(
        RssArticleReaderContent(
          article: article,
          source: const RssSource(
            sourceUrl: 'https://release-rss.example/feed.xml',
            sourceName: '发布测试 RSS',
            contentRenderMode: ContentRenderMode.native,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('rss-native-reader-surface')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('rss-reader-lead-media')), findsOneWidget);
    expect(find.byType(WebViewWidget), findsNothing);
  });

  testWidgets('RSS 分栏视图宽屏展示列表和阅读详情，窄屏回落文章列表', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    await tester.pumpWidget(
      withStarProvider(
        RssSplitViewPage(
          source: source,
          refreshInvoker: noOpRefresh,
          repository: pageRepository,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(find.text('发布测试文章 A'), findsOneWidget);
    expect(find.text('选择一篇文章开始阅读'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(390, 800));
    await tester.pumpWidget(
      withStarProvider(
        RssSplitViewPage(
          source: source,
          refreshInvoker: noOpRefresh,
          repository: pageRepository,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(find.text('发布测试 RSS'), findsWidgets);
    expect(find.text('发布测试文章 A'), findsAtLeastNWidgets(1));

    await tester.binding.setSurfaceSize(null);
  });
}

class _InMemoryRssRepository extends RssRepository {
  _InMemoryRssRepository({
    required RssSource source,
    required List<RssArticle> articles,
  }) : _source = source,
       _articles = List<RssArticle>.from(articles);

  RssSource _source;
  final List<RssArticle> _articles;

  @override
  Future<RssSource?> getSourceByUrl(String sourceUrl) async {
    return sourceUrl == _source.sourceUrl ? _source : null;
  }

  @override
  Future<List<RssSource>> getAllSources({String? orderBy}) async {
    return <RssSource>[_source];
  }

  @override
  Future<List<RssArticle>> getLatestArticlesWithRead(
    String origin, {
    int? limit,
    int? offset,
    String? sort,
  }) async {
    final start = offset ?? 0;
    final matching =
        _articles
            .where(
              (item) =>
                  item.origin == origin && (sort == null || item.sort == sort),
            )
            .toList()
          ..sort((a, b) => b.order.compareTo(a.order));
    if (start >= matching.length) return <RssArticle>[];
    final end = limit == null
        ? matching.length
        : (start + limit).clamp(0, matching.length);
    return matching.sublist(start, end);
  }

  @override
  Future<int> updateSource(RssSource source) async {
    _source = source;
    return 1;
  }

  @override
  Future<void> markArticleAsRead({
    required String origin,
    required String link,
  }) async {
    final index = _articles.indexWhere(
      (item) => item.origin == origin && item.link == link,
    );
    if (index != -1) {
      _articles[index] = _articles[index].markAsRead();
    }
  }
}

class _InMemoryRssStarRepository extends RssStarRepository {
  final Set<String> _starredKeys = <String>{};

  @override
  Future<bool> isStarred(String origin, String link) async {
    return _starredKeys.contains('$origin@$link');
  }

  @override
  Future<void> insertRssStar(RssStar star) async {
    _starredKeys.add('${star.origin}@${star.link}');
  }

  @override
  Future<int> deleteRssStar(String origin, String link) async {
    return _starredKeys.remove('$origin@$link') ? 1 : 0;
  }

  @override
  Future<List<RssStar>> getAllRssStars() async => <RssStar>[];

  @override
  Future<List<String>> getAllGroups() async => <String>[];
}
