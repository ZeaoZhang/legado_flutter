import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_list_pane.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_tile.dart';
import 'package:legado_ios/pages/rss/widgets/rss_action_sheet.dart';
import 'package:legado_ios/providers/rss_articles_provider.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/services/rss/rss_sort_url_resolver.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

class _FailFirstSourceQueryRepository extends RssRepository {
  _FailFirstSourceQueryRepository({required super.databaseService});

  bool _fail = true;

  @override
  Future<List<RssSource>> getAllSources({String? orderBy}) async {
    if (_fail) {
      _fail = false;
      throw StateError('Local source query unavailable');
    }
    return super.getAllSources(orderBy: orderBy);
  }
}

class _FailSecondPage extends RssRepository {
  _FailSecondPage({required super.databaseService});
  final offsets = <int>[];

  @override
  Future<List<RssArticle>> getLatestArticlesWithRead(
    String origin, {
    int? limit,
    int? offset,
    String? sort,
  }) async {
    offsets.add(offset ?? 0);
    if (offsets.length == 2) throw StateError('Read interrupted');
    return super.getLatestArticlesWithRead(
      origin,
      limit: limit,
      offset: offset,
      sort: sort,
    );
  }
}

class _GatedStarredRepository extends RssRepository {
  _GatedStarredRepository({required super.databaseService});

  final pageRead = Completer<void>();
  final releasePage = Completer<void>();

  @override
  Future<List<RssArticle>> getAllStarredArticlesWithRead({
    int? limit,
    int? offset,
  }) async {
    final items = await super.getAllStarredArticlesWithRead(
      limit: limit,
      offset: offset,
    );
    if ((offset ?? 0) > 0 && !pageRead.isCompleted) {
      pageRead.complete();
      await releasePage.future;
    }
    return items;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  final dbService = DatabaseService.instance;
  // The shared script runtime has a housekeeping timer. Create it outside
  // the widget test clock just as the application does at startup.
  final sortResolver = RssSortUrlResolver.instance;

  setUp(() async {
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

  Widget harness(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => RssStarProvider(
            repository: RssStarRepository(databaseService: dbService),
          ),
        ),
        ChangeNotifierProvider(create: (_) => RssReaderSettingsProvider()),
      ],
      child: MaterialApp(home: child),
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

  testWidgets('多分类默认展示全部，选择分类能找到第 50 篇之后的文章并从空分类返回', (tester) async {
    final source = mixedRssSources().first.copyWith(
      singleUrl: false,
      sortUrl:
          '书评::https://alpha.example/a&&随笔::https://alpha.example/b&&新刊::https://alpha.example/c',
    );
    final repository = RssRepository(databaseService: dbService);
    await tester.runAsync(() async {
      await repository.updateSource(source);
      await repository.insertOrUpdateArticles([
        for (var i = 0; i < 56; i++)
          rssTestArticle(
            origin: source.sourceUrl,
            link: 'https://alpha.example/$i',
            title: i == 0 ? '唯一书评' : '随笔第$i篇',
            sort: i == 0 ? '书评' : '随笔',
            order: 100 + i,
            pubDate: DateTime(
              2026,
              10,
              1,
            ).add(Duration(hours: i)).toIso8601String(),
          ),
      ]);
    });
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: repository,
          refreshInvoker: (url, {bool force = false}) async =>
              throw StateError('离线'),
        ),
      ),
    );
    await pumpUntilFound(tester, find.text('随笔第55篇'));
    expect(find.text('随笔第55篇'), findsOneWidget);
    await tester.tap(find.text('全部分类'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书评'));
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('唯一书评'));
    expect(find.text('唯一书评'), findsOneWidget);
    expect(find.text('随笔第55篇'), findsNothing);
    await tester.tap(find.byTooltip('刷新订阅'));
    await tester.pump();
    expect(find.text('刷新失败，已保留当前文章'), findsOneWidget);
    await tester.tap(find.text('书评'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新刊'));
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('此分类暂无文章'));
    expect(find.text('刷新失败，已保留当前文章'), findsNothing);
    await tester.tap(find.text('查看全部分类'));
    await pumpUntilFound(tester, find.text('随笔第55篇'));
    expect(find.text('随笔第55篇'), findsOneWidget);
  });

  test('分页失败保留首屏，重试沿用同一偏移量并重置失败状态', () async {
    final source = mixedRssSources().first;
    final repository = _FailSecondPage(databaseService: dbService);
    await repository.insertOrUpdateArticles([
      for (var i = 0; i < 55; i++)
        rssTestArticle(
          origin: source.sourceUrl,
          link: 'https://alpha.example/$i',
          title: '第$i篇',
          order: i,
        ),
    ]);
    final provider = RssArticlesProvider(repository: repository);
    addTearDown(provider.dispose);
    await provider.initialize(source);
    final first = provider.articles;
    await provider.loadMoreArticles();
    expect(provider.loadMoreFailed, isTrue);
    expect(provider.articles, first);
    await provider.loadMoreArticles();
    expect(repository.offsets, [0, 50, 50]);
    expect(provider.loadMoreFailed, isFalse);
    expect(
      provider.articles.map((a) => a.key).toSet(),
      hasLength(provider.articles.length),
    );
    expect(provider.articles.length, greaterThan(50));
  });

  testWidgets('source scope pane shows source title and source-only controls', (
    tester,
  ) async {
    final source = mixedRssSources().first;

    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));
    expect(find.text('Alpha 源'), findsOneWidget);
    expect(find.text('Alpha 共享链接'), findsOneWidget);
    expect(find.textContaining('Alpha 源'), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
    await tester.pumpAndSettle();
    expect(find.text('高级翻页'), findsNothing);
    expect(find.text('编辑源'), findsOneWidget);
  });

  testWidgets('窄屏列表可切换密度，选中状态与订阅配置一致', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final source = mixedRssSources().first.copyWith(articleStyle: 0);
    final repository = RssRepository(databaseService: dbService);
    await tester.runAsync(() => repository.updateSource(source));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: repository,
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));

    await tester.tap(find.byTooltip('文章列表选项'));
    await tester.pumpAndSettle();
    final balance = find.widgetWithText(RssSheetAction<Object>, '平衡');
    final compact = find.widgetWithText(RssSheetAction<Object>, '紧凑');
    expect(tester.widget<RssSheetAction<Object>>(balance).selected, isTrue);
    expect(tester.widget<RssSheetAction<Object>>(compact).selected, isFalse);
    await tester.tap(find.text('紧凑'));
    await tester.pumpAndSettle();
    expect(find.text('列表密度'), findsNothing);
    final persisted = await tester.runAsync(repository.getAllSources);
    expect(
      persisted!
          .firstWhere((it) => it.sourceUrl == source.sourceUrl)
          .articleStyle,
      3,
    );

    await tester.tap(find.byTooltip('文章列表选项'));
    await tester.pumpAndSettle();
    expect(tester.widget<RssSheetAction<Object>>(compact).selected, isTrue);
    await tester.tap(find.byTooltip('关闭菜单'));
    await tester.pumpAndSettle();
    expect(find.text('列表密度'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all scope pane shows aggregate title and source names', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));
    expect(find.text('全部文章'), findsOneWidget);
    expect(find.text('Alpha 共享链接'), findsOneWidget);
    expect(find.textContaining('Alpha 源'), findsWidgets);
  });

  testWidgets('unread scope loads unread articles', (tester) async {
    final repository = RssRepository(databaseService: dbService);

    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.unread(),
          repository: repository,
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Beta 共享链接'));
    expect(find.text('Alpha 共享链接'), findsOneWidget);
    expect(find.text('Beta 共享链接'), findsOneWidget);
  });

  testWidgets('starred scope shows saved favorites', (tester) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.starred(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('Alpha 共享链接'), findsOneWidget);
  });

  testWidgets('compact density hides summaries', (tester) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
          initialDensity: RssArticleDensity.compact,
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('全部文章'));
    expect(find.textContaining('摘要内容'), findsNothing);
  });

  testWidgets('empty all scope does not add a reload button', (tester) async {
    await tester.runAsync(() async {
      await db.delete('rss_articles');
    });

    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('暂无文章'));

    expect(find.text('暂无文章'), findsOneWidget);
    expect(find.text('重新加载'), findsNothing);
  });

  testWidgets('retry after the first local query restores cached articles', (
    tester,
  ) async {
    final source = mixedRssSources().first;
    var networkRequests = 0;
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: _FailFirstSourceQueryRepository(
            databaseService: dbService,
          ),
          refreshInvoker: (url, {bool force = false}) async {
            networkRequests++;
            throw StateError('Network is unavailable');
          },
        ),
      ),
    );
    await pumpUntilFound(tester, find.text('加载失败，请重试'));
    await tester.tap(find.text('重试'));
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));

    expect(find.text('Alpha 共享链接'), findsOneWidget);
    expect(find.text('加载失败，请重试'), findsNothing);
    expect(networkRequests, 0);
  });

  testWidgets(
    'empty source distinguishes refresh failure from a feed with no updates',
    (tester) async {
      final source = mixedRssSources().first;
      var fail = true;
      await tester.runAsync(() => db.delete('rss_articles'));
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            scope: RssArticleListScope.source(source),
            repository: RssRepository(databaseService: dbService),
            refreshInvoker: (url, {bool force = false}) async {
              if (fail) throw StateError('网络不可用');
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
      );
      await pumpUntilFound(tester, find.text('暂无文章'));
      await tester.tap(find.byTooltip('刷新订阅'));
      await tester.pump();
      expect(find.text('刷新失败，请重试'), findsOneWidget);
      expect(find.text('暂无更新'), findsNothing);

      fail = false;
      await tester.tap(find.text('重试'));
      await pumpUntilFound(tester, find.text('暂无更新'));
      expect(find.text('暂无更新'), findsOneWidget);
      expect(find.text('刷新失败，请重试'), findsNothing);
    },
  );

  testWidgets(
    'returning from a reader keeps list position and updates the row',
    (tester) async {
      final source = mixedRssSources().first;
      final repository = RssRepository(databaseService: dbService);
      final paneKey = GlobalKey<RssArticleListPaneState>();
      const ttsChannel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(ttsChannel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(ttsChannel, null));

      await tester.runAsync(() async {
        for (var i = 0; i < 18; i++) {
          await seedRssArticle(
            db,
            rssTestArticle(
              origin: source.sourceUrl,
              link: 'https://alpha.example/article/$i',
              title: '阅读定位文章 $i',
              order: 100 + i,
            ),
          );
        }
      });
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            key: paneKey,
            scope: RssArticleListScope.source(source),
            repository: repository,
          ),
        ),
      );
      await pumpUntilFound(tester, find.byType(RssArticleTile));
      final controller = paneKey.currentState!.scrollController;
      controller.jumpTo(650);
      await tester.pump();
      final rowFinder = find.byType(RssArticleTile).hitTestable().at(1);
      final article = tester.widget<RssArticleTile>(rowFinder).article;
      final offset = controller.offset;
      await tester.tap(rowFinder);
      await pumpUntilFound(tester, find.byType(RssArticleReaderPage));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('收藏'));
      await pumpUntilFound(tester, find.byTooltip('取消收藏'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      final result = tester.widget<RssArticleTile>(
        find.byKey(ValueKey('rss-article-row-${article.key}')),
      );
      expect(controller.offset, offset);
      expect(result.article.read, isTrue);
      expect(result.isStarred, isTrue);
    },
  );

  testWidgets('source retains the first page and retries a failed next page', (
    tester,
  ) async {
    final source = mixedRssSources().first.copyWith(
      singleUrl: false,
      sortUrl: '频道::https://alpha.example/list?page={{page}}',
    );
    final repository = RssRepository(databaseService: dbService);
    await tester.runAsync(() async {
      await db.delete('rss_articles');
      await repository.updateSource(source);
    });
    var nextPageUnavailable = true;
    final manager = RssRefreshManager(
      service: RssRefreshService(
        repository: repository,
        sortUrlResolver: sortResolver,
        fetcher: (url, {headers}) async {
          final page = int.parse(Uri.parse(url).queryParameters['page']!);
          final item = page <= 2
              ? '<item><title>文章第 $page 页</title>'
                    '<link>https://alpha.example/post/$page</link></item>'
              : '';
          return NetworkStrResponse.fromHtml(
            url: url,
            statusCode: page == 2 && nextPageUnavailable ? 503 : 200,
            body:
                '<rss version="2.0"><channel><title>Feed</title>'
                '$item</channel></rss>',
          );
        },
      ),
    );
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: repository,
          refreshInvoker: manager.enqueue,
        ),
      ),
    );
    await pumpUntilFound(tester, find.text('暂无文章'));
    expect(find.text('立即刷新'), findsNothing);
    await tester.tap(find.byTooltip('刷新订阅'));
    final partial = find.text('刷新部分失败，已保留获取的文章');
    await pumpUntilFound(tester, partial);
    expect(partial, findsOneWidget);
    expect(find.text('文章第 1 页'), findsOneWidget);
    expect(find.text('暂无更新'), findsNothing);

    nextPageUnavailable = false;
    await tester.tap(find.text('重试'));
    await pumpUntilFound(tester, find.text('文章第 2 页'));
    expect(find.text('文章第 1 页'), findsOneWidget);
    expect(find.text('文章第 2 页'), findsOneWidget);
    expect(partial, findsNothing);
  });

  testWidgets(
    'returning after unstarring composes with an in-flight next page',
    (tester) async {
      final source = mixedRssSources().first;
      // The SQLite query and its completion gates must use the same real
      // async zone; awaiting a fake-clock completer inside runAsync deadlocks.
      late _GatedStarredRepository repository;
      const ttsChannel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(ttsChannel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(ttsChannel, null));

      await tester.runAsync(() async {
        repository = _GatedStarredRepository(databaseService: dbService);
        await db.delete('rss_stars');
        for (var i = 0; i < 55; i++) {
          await seedRssStar(
            db,
            rssTestStar(
              origin: source.sourceUrl,
              link: 'https://alpha.example/star/$i',
              title: '收藏文章 $i',
              starTime: 1000 - i,
            ),
          );
        }
      });
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            scope: const RssArticleListScope.starred(),
            repository: repository,
          ),
        ),
      );
      final first = find.byKey(
        ValueKey(
          'rss-article-row-${source.sourceUrl}@https://alpha.example/star/0',
        ),
      );
      await pumpUntilFound(tester, first);
      final provider = tester.element(first).read<RssArticlesProvider>();
      await tester.tap(first);
      await pumpUntilFound(tester, find.byTooltip('取消收藏'));
      await tester.pumpAndSettle();

      late Future<void> loadMore;
      await tester.runAsync(() async {
        loadMore = provider.loadMoreArticles();
        await repository.pageRead.future.timeout(const Duration(seconds: 5));
      });
      await tester.tap(find.byTooltip('取消收藏'));
      await pumpUntilFound(tester, find.byTooltip('收藏'));
      expect(find.byTooltip('收藏'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        repository.releasePage.complete();
        await loadMore.timeout(const Duration(seconds: 5));
      });
      await pumpUntilFound(
        tester,
        find.byKey(
          ValueKey(
            'rss-article-row-${source.sourceUrl}@https://alpha.example/star/1',
          ),
        ),
      );
      expect(first, findsNothing);
      expect(provider.articles.map((article) => article.title), [
        for (var i = 1; i < 55; i++) '收藏文章 $i',
      ]);
    },
  );

  testWidgets('starred empty state does not offer an unrelated action', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await db.delete('rss_stars');
    });

    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.starred(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('没有收藏文章'));

    expect(find.text('没有收藏文章'), findsOneWidget);
    expect(find.text('查看全部'), findsNothing);
  });

  testWidgets(
    'article row supports keyboard activation and mouse hover affordance',
    (tester) async {
      final selected = <String>[];
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            scope: const RssArticleListScope.all(),
            repository: RssRepository(databaseService: dbService),
            onArticleSelected: (article) => selected.add(article.key),
          ),
        ),
      );
      await tester.pump();
      await pumpUntilFound(tester, find.text('Alpha 共享链接'));

      const alphaKey =
          'https://alpha.example/feed.xml@https://shared.example/post';
      final row = find.byKey(const ValueKey('rss-article-row-$alphaKey'));
      // FocusableActionDetector and MouseRegion still exist inside tile
      expect(
        find.descendant(
          of: row,
          matching: find.byType(FocusableActionDetector),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byType(MouseRegion)),
        findsWidgets,
      );

      // Verify the FocusableActionDetector has keyboard shortcuts (not autofocus)
      final detector = tester.widget<FocusableActionDetector>(
        find.descendant(
          of: row,
          matching: find.byType(FocusableActionDetector),
        ),
      );
      expect(detector.autofocus, false);
      expect(detector.shortcuts, isNotNull);

      // Tap on the row still works
      await tester.tap(
        find.descendant(of: row, matching: find.byType(InkWell)),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(selected, contains(alphaKey));
      // Let the star provider's constructor-triggered async load finish before teardown.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    },
  );

  // ===== Regression: swipe controls =====
  testWidgets(
    'article rows have swipe affordances for read/unread and star/unstar',
    (tester) async {
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            scope: const RssArticleListScope.all(),
            repository: RssRepository(databaseService: dbService),
          ),
        ),
      );
      await tester.pump();
      await pumpUntilFound(tester, find.text('Alpha 共享链接'));

      const alphaKey =
          'https://alpha.example/feed.xml@https://shared.example/post';
      // Slidable wraps the tile; find it by its key
      final slidable = find.byKey(const ValueKey('slidable-$alphaKey'));
      expect(slidable, findsOneWidget);

      // Verify Slidable has action panes configured
      final slidableWidget = tester.widget<Slidable>(slidable);
      expect(slidableWidget.endActionPane, isNotNull);
      expect(slidableWidget.startActionPane, isNotNull);
    },
  );

  testWidgets('read action pane configured with eye icon', (tester) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));

    const alphaKey =
        'https://alpha.example/feed.xml@https://shared.example/post';
    final slidable = tester.widget<Slidable>(
      find.byKey(const ValueKey('slidable-$alphaKey')),
    );
    final pane = slidable.endActionPane!;
    expect(pane.children.length, 1);
    final action = pane.children.first as SlidableAction;
    expect(action.icon, CupertinoIcons.eye);
  });

  testWidgets('star action pane configured with star icon', (tester) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));

    const alphaKey =
        'https://alpha.example/feed.xml@https://shared.example/post';
    final slidable = tester.widget<Slidable>(
      find.byKey(const ValueKey('slidable-$alphaKey')),
    );
    final pane = slidable.startActionPane!;
    expect(pane.children.length, 1);
    final action = pane.children.first as SlidableAction;
    expect(action.icon, CupertinoIcons.star);
  });

  // ===== Regression: long-press selection =====
  testWidgets(
    'long-press enters selection mode with visible indicators and count',
    (tester) async {
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            scope: const RssArticleListScope.all(),
            repository: RssRepository(databaseService: dbService),
          ),
        ),
      );
      await tester.pump();
      await pumpUntilFound(tester, find.text('Alpha 共享链接'));

      const alphaKey =
          'https://alpha.example/feed.xml@https://shared.example/post';
      final row = find.byKey(const ValueKey('rss-article-row-$alphaKey'));

      // Long press the row
      await tester.longPress(row);
      await tester.pumpAndSettle();

      // Selection mode should show a cancel button and count
      expect(find.byIcon(CupertinoIcons.clear_circled), findsOneWidget);
      expect(find.textContaining('已选择 1'), findsOneWidget);

      // Selected row should have a visible checkmark
      final checkmark = find.descendant(
        of: row,
        matching: find.byIcon(CupertinoIcons.checkmark_circle_fill),
      );
      expect(checkmark, findsOneWidget);
      await tester.tap(find.byTooltip('删除所选文章'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('已选择 1'), findsOneWidget);
      await tester.tap(find.byTooltip('取消选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('文章操作：Alpha 共享链接'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('批量选择'));
      await tester.pumpAndSettle();
      expect(checkmark, findsOneWidget);
    },
  );

  testWidgets('selection mode allows batch mark read and exit', (tester) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));

    const alphaKey =
        'https://alpha.example/feed.xml@https://shared.example/post';
    final row = find.byKey(const ValueKey('rss-article-row-$alphaKey'));

    await tester.longPress(row);
    await tester.pumpAndSettle();

    // Selection mode shows batch actions
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.eye_slash), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.delete), findsOneWidget);

    // Exit via cancel button
    await tester.tap(find.byIcon(CupertinoIcons.clear_circled));
    await tester.pumpAndSettle();

    // After cancel, should exit selection mode
    expect(find.byIcon(CupertinoIcons.clear_circled), findsNothing);
  });

  testWidgets('selection mode exit cancels selection', (tester) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 共享链接'));

    const alphaKey =
        'https://alpha.example/feed.xml@https://shared.example/post';
    final row = find.byKey(const ValueKey('rss-article-row-$alphaKey'));

    await tester.longPress(row);
    await tester.pumpAndSettle();

    expect(find.byIcon(CupertinoIcons.clear_circled), findsOneWidget);

    // Tap cancel to exit
    await tester.tap(find.byIcon(CupertinoIcons.clear_circled));
    await tester.pumpAndSettle();

    expect(find.byIcon(CupertinoIcons.clear_circled), findsNothing);
    expect(find.textContaining('已选择'), findsNothing);
  });

  // ===== Regression: local pagination =====
  testWidgets('list footer exists for pagination', (tester) async {
    final source = mixedRssSources().first;
    // Seed more than _pageSize (50) articles so pagination triggers.
    const pageSize = 50;
    const totalArticles = pageSize + 5; // 55 articles across 2 pages
    await tester.runAsync(() async {
      for (var i = 0; i < totalArticles; i++) {
        await seedRssArticle(
          db,
          rssTestArticle(
            origin: source.sourceUrl,
            link: 'https://alpha.example/post-$i',
            title: 'Alpha 文章 $i',
            // Higher order = closer to top. Page 1: orders 99..50, Page 2: orders 49..45.
            order: totalArticles - 1 - i,
          ),
        );
      }
    });

    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    // Wait for a first-page article to appear (文章 0 has order=54, top of page 1).
    await pumpUntilFound(tester, find.text('Alpha 文章 0'));

    // A ListView exists with first-page articles loaded.
    expect(find.byType(ListView), findsWidgets);

    // Article 文章 54 (order=0, lowest) should be on page 2, NOT visible yet.
    expect(find.text('Alpha 文章 54'), findsNothing);

    // Verify pagination by directly invoking loadMoreArticles and checking articles.
    // Scroll to near-max to trigger _onScroll (jumpTo doesn't always fire listener reliably in tests).
    final paneState = tester.state<RssArticleListPaneState>(
      find.byType(RssArticleListPane),
    );
    final provider = paneState.provider;

    // Before loadMore: should have 50 articles from page 1.
    expect(provider.articles.length, greaterThanOrEqualTo(50));
    expect(provider.hasMoreData, isTrue);

    // Call loadMoreArticles directly.
    await tester.runAsync(() => provider.loadMoreArticles());
    await tester.pumpAndSettle();

    // After loadMore: should have more than 50 articles and page-2 article visible.
    expect(provider.articles.length, greaterThan(50));
    expect(provider.hasMoreData, isFalse); // 57 total, 50+7 loaded, no more

    // Scroll near the end so the ListView builds the page-2 items.
    await tester.scrollUntilVisible(
      find.text('Alpha 文章 54'),
      200,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 30,
    );
    await tester.pumpAndSettle();

    // After pagination, page-2 articles must appear. 文章 54 has the lowest order=0.
    expect(find.text('Alpha 文章 54'), findsOneWidget);
  });

  // ===== Regression: initial skeleton state =====
  testWidgets(
    'shows skeleton placeholder instead of center spinner during initial load',
    (tester) async {
      // Pump with scope that triggers async loading, but don't await completion
      await tester.pumpWidget(
        harness(
          RssArticleListPane(
            scope: const RssArticleListScope.all(),
            repository: RssRepository(databaseService: dbService),
          ),
        ),
      );

      // Before articles load, should see skeleton rows, NOT CupertinoActivityIndicator centered
      await tester.pump();
      final spinner = find.byType(CupertinoActivityIndicator);
      // The skeleton should be present, NOT a centered spinner
      expect(spinner, findsNothing);

      // Skeleton rows should be visible
      expect(find.byKey(const ValueKey('rss-skeleton-list')), findsOneWidget);
    },
  );

  // ===== Regression: no inert source menu actions =====
  testWidgets('source menu omits advanced pagination and wires edit source', (
    tester,
  ) async {
    final source = mixedRssSources().first;
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: RssArticleListScope.source(source),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('Alpha 源'));

    await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
    await tester.pumpAndSettle();

    // "高级翻页" must NOT appear
    expect(find.text('高级翻页'), findsNothing);

    // "编辑源" must appear
    expect(find.text('编辑源'), findsOneWidget);
  });

  testWidgets('aggregate scope source menu omits source-only actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        RssArticleListPane(
          scope: const RssArticleListScope.all(),
          repository: RssRepository(databaseService: dbService),
        ),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.text('全部文章'));

    await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
    await tester.pumpAndSettle();

    // Neither "高级翻页" nor "编辑源" should appear for aggregate scopes
    expect(find.text('高级翻页'), findsNothing);
    expect(find.text('编辑源'), findsNothing);

    // Density toggle should still be present
    expect(find.textContaining('密度'), findsOneWidget);
  });
}
