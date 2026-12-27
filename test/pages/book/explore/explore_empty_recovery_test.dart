import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/models/explore_result.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/book/explore/explore_page.dart';
import 'package:legado_ios/pages/book/explore/explore_result_page.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/providers/explore_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('重复页暂停自动翻页，仍可手动到达有新书的下一页', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.invalid',
      bookSourceName: '重复页',
    );
    final service = _PagedService(source)
      ..verified = true
      ..repeatSecondPage = true;
    final provider = ExploreProvider(_Repository([source]), service);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => provider,
        child: MaterialApp(
          home: ExploreResultPage(source: source, rule: _PagedService.rule),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(provider.books.single.name, 'Book 1');
    expect(provider.canAutoLoadMore, isFalse);
    expect(service.pages, [1, 2]);
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(service.pages, [1, 2, 3]);
    expect(find.text('Book 3'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    await provider.refresh();
    await tester.pumpAndSettle();
    expect(provider.canAutoLoadMore, isTrue);
  });

  testWidgets('短书单可继续加载，翻页和刷新失败均保留已有内容并重试对应页', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.invalid',
      bookSourceName: '短书单',
    );
    final service = _PagedService(source)..verified = true;
    final provider = ExploreProvider(_Repository([source]), service);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => provider,
        child: MaterialApp(
          home: ExploreResultPage(source: source, rule: _PagedService.rule),
        ),
      ),
    );
    await tester.pumpAndSettle();
    service.failPage = 2;
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('Book 1'), findsOneWidget);
    await provider.loadMore();
    expect(service.pages, [1, 2]);
    service.failPage = null;
    await tester.tap(find.text('下一页加载失败，点击重试'));
    await tester.pumpAndSettle();
    expect(find.text('Book 2'), findsOneWidget);
    service.failPage = 1;
    await provider.refresh();
    await tester.pumpAndSettle();
    expect(provider.currentPage, 2);
    expect(find.text('Book 2'), findsOneWidget);
    service.failPage = null;
    await tester.tap(find.text('刷新失败，已保留当前书单，点击重试'));
    await tester.pumpAndSettle();
    expect(service.pages, [1, 2, 2, 1, 1]);
    expect(find.text('Book 2'), findsNothing);
    await tester.tap(find.byTooltip('封面视图'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('Book 2'), findsOneWidget);
  });

  testWidgets('verification keeps page one and retries only the blocked page', (
    tester,
  ) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.invalid',
      bookSourceName: 'Verification',
    );
    final service = _PagedService(source);
    final provider = ExploreProvider(_Repository([source]), service);
    await tester.pumpWidget(
      ChangeNotifierProvider<ExploreProvider>(
        create: (_) => provider,
        child: MaterialApp(
          home: ExploreResultPage(source: source, rule: _PagedService.rule),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await provider.loadMore();
    await tester.pumpAndSettle();
    expect(find.text('Book 1'), findsOneWidget);
    expect(find.text('打开网页验证以继续加载'), findsOneWidget);
    await provider.loadMore();
    expect(service.pages, [1, 2]);
    service.verified = true;
    await provider.retryAfterVerification(service.challenge);
    await tester.pumpAndSettle();
    expect(service.pages, [1, 2, 2]);
    expect(find.text('Book 1'), findsOneWidget);
    expect(find.text('Book 2'), findsOneWidget);
    expect(find.text('打开网页验证以继续加载'), findsNothing);
  });

  testWidgets('普通登录失败保留第一页，手动打开登录并可取消', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.invalid',
      bookSourceName: 'Login',
    );
    final service = _PagedService(source, cookieKey: 'session');
    final provider = ExploreProvider(_Repository([source]), service);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              ExploreResultPage(source: source, rule: _PagedService.rule),
        ),
        GoRoute(
          path: AppRouter.sourceLogin,
          builder: (_, _) =>
              Scaffold(appBar: AppBar(title: const Text('书源登录页'))),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<ExploreProvider>(
        create: (_) => provider,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await provider.loadMore();
    await tester.pumpAndSettle();
    expect(find.text('Book 1'), findsOneWidget);
    expect(find.text('书源登录页'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('登录书源以继续加载'));
    await tester.pumpAndSettle();
    expect(find.text('书源登录页'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(service.pages, [1, 2]);
    expect(find.text('登录书源以继续加载'), findsOneWidget);
    service.verified = true;
    await provider.retryAfterVerification(service.challenge);
    await tester.pumpAndSettle();
    expect(service.pages, [1, 2, 2]);
    expect(find.text('Book 1'), findsOneWidget);
    expect(find.text('Book 2'), findsOneWidget);
    expect(find.text('登录书源以继续加载'), findsNothing);
  });

  testWidgets('returning from a failed category keeps the source list', (
    tester,
  ) async {
    final source = BookSource(
      bookSourceUrl: 'https://example.invalid',
      bookSourceName: '仍可浏览的书源',
    );
    final service = _Service();
    final provider = ExploreProvider(_Repository([source]), service);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => provider),
          Provider<BookSourceExploreService>.value(value: service),
        ],
        child: const MaterialApp(home: ExplorePage()),
      ),
    );
    await tester.pumpAndSettle();
    final appContext = tester.element(find.byType(ExplorePage));
    Navigator.of(appContext).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(appBar: AppBar(title: const Text('分类结果'))),
      ),
    );
    await tester.pumpAndSettle();
    await provider.selectSource(source);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(source.bookSourceName).hitTestable(), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets(
    'search stays available and finder includes sources without categories',
    (tester) async {
      final searchOnly = BookSource(
        bookSourceName: '仅搜索书站',
        bookSourceUrl: 'https://search-only.example/books',
        bookSourceGroup: '收藏分组',
        searchUrl: '/search?q={{key}}',
      );
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpExplore(tester, imported: [searchOnly]);

      expect(find.textContaining('暂无可逛分类'), findsOneWidget);
      for (final label in ['搜书', '筛选']) {
        expect(find.byTooltip(label).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoSearchTextField), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '仅音频书源'), findsOneWidget);
      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoSearchTextField), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, '找书源'));
      await tester.pumpAndSettle();
      final field = find.byType(CupertinoSearchTextField);
      for (final query in ['搜索书', 'search-only.example', '收藏分组']) {
        await tester.enterText(field, query);
        await tester.pump();
        expect(find.text('仅搜索书站'), findsOneWidget);
      }
      await tester.enterText(field, '/books');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的书源'), findsOneWidget);
      await tester.tap(find.text('清除筛选'));
      await tester.pumpAndSettle();
      expect(find.text('仅搜索书站'), findsOneWidget);
      await tester.tap(find.byTooltip('搜书'));
      await tester.pumpAndSettle();
      expect(find.text('搜书入口'), findsOneWidget);
    },
  );

  testWidgets('逛分类按组名精确合并，保留多组书源', (tester) async {
    final sources = [
      for (final (name, group) in [
        ('一站', '推荐,SciFi'),
        ('二站', '新书， scifi'),
        ('三站', 'SciFiPlus'),
      ])
        BookSource(
          bookSourceName: name,
          bookSourceUrl: 'https://example.invalid/$name',
          bookSourceGroup: group,
          exploreUrl: '/explore',
        ),
    ];
    await _pumpExplore(tester, imported: sources, discoverable: sources);
    await tester.tap(find.widgetWithText(ChoiceChip, 'SciFi'));
    await tester.pumpAndSettle();
    expect(find.text('一站'), findsOneWidget);
    expect(find.text('二站'), findsOneWidget);
    expect(find.text('三站'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '新书'), findsOneWidget);
    expect(
      tester.getCenter(find.widgetWithText(ChoiceChip, '推荐')).dx,
      lessThan(tester.getCenter(find.widgetWithText(ChoiceChip, 'SciFi')).dx),
      reason: '点击后分组不应跳到首位',
    );
  });

  testWidgets('窄屏大字可搜索超长分组，取消保留筛选，全部恢复所有来源', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final longName = 'Alpha${'长分组' * 40}';
    final sources = [
      BookSource(
        bookSourceName: '甲源',
        bookSourceUrl: 'https://a.example',
        bookSourceGroup: 'A，B, C, $longName',
        exploreUrl: '/books',
      ),
      BookSource(
        bookSourceName: '乙源',
        bookSourceUrl: 'https://b.example',
        bookSourceGroup: 'B',
        exploreUrl: '/books',
      ),
    ];
    final provider = await _pumpExplore(
      tester,
      imported: sources,
      discoverable: sources,
    );
    final picker = find.byTooltip('按分组筛选');
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoSearchTextField), 'alpha');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, longName));
    await tester.pumpAndSettle();
    provider.updateExploreKindCount(sources.first, 2);
    await tester.pumpAndSettle();
    expect(find.text('甲源'), findsOneWidget);
    expect(find.text('乙源'), findsNothing);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭分组筛选'));
    await tester.pumpAndSettle();
    expect(find.text('乙源'), findsNothing);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '全部书源'));
    await tester.pumpAndSettle();
    expect(find.text('乙源'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category group and type filters combine and survive mode changes',
    (tester) async {
      final reading = BookSource(
        bookSourceName: '文字分类甲',
        bookSourceUrl: 'https://text.example',
        bookSourceGroup: '甲组, 收藏',
        exploreUrl: '/text',
      );
      final audio = BookSource(
        bookSourceName: '音频分类乙',
        bookSourceUrl: 'https://audio.example',
        bookSourceGroup: '乙组',
        bookSourceType: BookType.audio,
        exploreUrl: '/audio',
      );
      await _pumpExplore(
        tester,
        imported: [reading, audio],
        discoverable: [reading, audio],
      );
      await tester.tap(find.widgetWithText(ChoiceChip, '甲组'));
      await tester.pumpAndSettle();
      expect(find.text('文字分类甲'), findsOneWidget);
      expect(find.text('音频分类乙'), findsNothing);

      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅音频书源'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的书源'), findsOneWidget);
      expect(find.text('清除类型：仅音频书源'), findsOneWidget);
      expect(find.text('清除分组：甲组'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, '找书源'));
      await tester.pumpAndSettle();
      expect(find.text('文字分类甲'), findsOneWidget);
      expect(find.text('音频分类乙'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '逛分类'));
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的书源'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, '乙组'));
      await tester.pumpAndSettle();
      expect(find.text('文字分类甲'), findsNothing);
      expect(find.text('音频分类乙'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '甲组'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除类型：仅音频书源'));
      await tester.pumpAndSettle();
      expect(find.text('文字分类甲'), findsOneWidget);
      expect(find.text('音频分类乙'), findsNothing);
      await tester.tap(find.text('清除分组：甲组'));
      await tester.pumpAndSettle();
      expect(find.text('文字分类甲'), findsOneWidget);
      expect(find.text('音频分类乙'), findsOneWidget);
    },
  );

  testWidgets(
    'source row loads categories and distinguishes failed and empty results',
    (tester) async {
      final source = BookSource(
        bookSourceName: '原始名称',
        bookSourceUrl: 'https://state.example',
        bookSourceGroup: '分组',
        exploreUrl: '@js: kinds()',
      );
      final result = Completer<List<ExploreKind>>();
      final provider = await _pumpExplore(
        tester,
        imported: [source],
        discoverable: [source],
        service: _Service()..load = (_) => result.future,
      );
      final row = find.bySemanticsLabel('原始名称');
      expect(row, findsOneWidget);
      final data = tester.getSemantics(row).getSemanticsData();
      expect(data.value, '正在加载分类，分组');
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      result.completeError(StateError('加载失败'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(row).getSemanticsData().value,
        '分类加载失败，点击重试，分组',
      );
      expect(find.text('正在加载分类'), findsNothing);
      provider.updateExploreKindCount(source, 0);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(row).getSemanticsData().value, '暂无分类，分组');
      expect(find.text('分类加载失败，点击重试'), findsNothing);
    },
  );

  testWidgets(
    'both discovery modes scroll their lists with the navigation actions',
    (tester) async {
      final sources = List.generate(
        20,
        (index) => BookSource(
          bookSourceName: '来源 $index',
          bookSourceUrl: 'https://source$index.example',
          exploreUrl: '/categories',
        ),
      );
      await _pumpExplore(tester, imported: sources, discoverable: sources);
      for (final mode in ['逛分类', '找书源']) {
        await tester.tap(find.widgetWithText(ChoiceChip, mode));
        await tester.pumpAndSettle();
        final scroll = find.byType(CustomScrollView);
        await tester.drag(scroll, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.text('来源 0').hitTestable(), findsNothing);
        expect(find.byTooltip('搜书').hitTestable(), findsOneWidget);
        await tester.drag(scroll, const Offset(0, 2000));
        await tester.pumpAndSettle();
        expect(find.text('来源 0').hitTestable(), findsOneWidget);
      }
    },
  );

  testWidgets('仅预取已构建的行，限制并发，详情页更新不被旧请求覆盖', (tester) async {
    final sources = List.generate(
      200,
      (index) => BookSource(
        bookSourceName: '来源 $index',
        bookSourceUrl: 'https://source$index.example',
        exploreUrl: '@js: kinds()',
      ),
    );
    final requests = <BookSource, Completer<List<ExploreKind>>>{};
    final provider = await _pumpExplore(
      tester,
      imported: sources,
      discoverable: sources,
      service: _Service()
        ..load = (source) =>
            (requests[source] = Completer<List<ExploreKind>>()).future,
    );
    expect(find.text('来源 0'), findsOneWidget);
    expect(requests.keys, sources.take(2));
    provider.updateExploreKindCount(sources.first, 3);
    requests[sources.first]!.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('3 个分类'), findsOneWidget);
    expect(requests.keys, sources.take(3));
    await tester.tap(find.widgetWithText(ChoiceChip, '找书源'));
    await tester.pumpAndSettle();
    for (final request in requests.values.skip(1)) {
      request.complete([]);
    }
    await tester.pumpAndSettle();
    expect(requests.keys, sources.take(3));
  });

  testWidgets('切回逛分类只更新书源分类数，不展示最近分类专栏', (tester) async {
    final source = BookSource(
      bookSourceName: '动态发现',
      bookSourceUrl: 'https://categories.example',
      exploreUrl: '@js: exploreKinds()',
    );
    await _pumpExplore(
      tester,
      imported: [source],
      discoverable: [source],
      service: _Service()..load = (_) async => [_PagedService.rule],
    );
    expect(find.textContaining('最近分类'), findsNothing);
    expect(find.text('1 个分类'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '找书源'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '逛分类'));
    await tester.pumpAndSettle();
    expect(find.textContaining('最近分类'), findsNothing);
    expect(find.text('动态发现'), findsOneWidget);
    expect(find.textContaining('1 个分类'), findsOneWidget);
  });

  testWidgets(
    'discovery separates missing sources from failed or empty queries',
    (tester) async {
      final repository = _Repository();
      final provider = ExploreProvider(repository, _Service());
      await tester.binding.setSurfaceSize(const Size(300, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider<ExploreProvider>(
          create: (_) => provider,
          child: MaterialApp(
            theme: ThemeData.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const ExplorePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('暂无可逛分类'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '找书源'), findsOneWidget);
      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoSearchTextField), '查询');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('搜索书源失败，请重试。'), findsOneWidget);
      expect(find.text('没有匹配的书源'), findsNothing);
      await tester.ensureVisible(find.byType(CupertinoSearchTextField));
      await tester.enterText(find.byType(CupertinoSearchTextField), '未提交');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('重试'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(repository.queries, ['查询', '查询']);
      expect(find.text('没有匹配的书源'), findsOneWidget);
      await tester.ensureVisible(find.text('清除名称：查询'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除名称：查询'));
      await tester.pumpAndSettle();
      expect(find.textContaining('暂无可逛分类'), findsOneWidget);
    },
  );
}

Future<ExploreProvider> _pumpExplore(
  WidgetTester tester, {
  required List<BookSource> imported,
  List<BookSource> discoverable = const [],
  _Service? service,
}) async {
  final provider = ExploreProvider(
    _Repository(discoverable),
    service ?? _Service(),
  );
  final sourceProvider = _SourceProvider(imported);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const ExplorePage()),
      GoRoute(
        path: AppRouter.search,
        builder: (_, _) => const Scaffold(body: Text('搜书入口')),
      ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(sourceProvider.dispose);
  addTearDown(provider.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ExploreProvider>.value(value: provider),
        ChangeNotifierProvider<BookSourceProvider>.value(value: sourceProvider),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return provider;
}

class _Repository extends Fake implements BookSourceRepository {
  _Repository([this.sources = const []]);

  final List<BookSource> sources;
  final queries = <String>[];

  @override
  Future<List<BookSource>> getExploreEnabledSources({String? orderBy}) async =>
      sources;

  @override
  Future<List<BookSource>> searchExploreEnabledSources(
    String keyword, {
    int? limit,
  }) async {
    queries.add(keyword);
    if (queries.length == 1) throw StateError('Discovery query failed');
    return [];
  }
}

class _SourceProvider extends BookSourceProvider {
  _SourceProvider(this.sources)
    : super.forTest(
        DatabaseService.instance,
        BookSourceImportExportService(
          databaseService: DatabaseService.instance,
        ),
      );

  @override
  final List<BookSource> sources;
}

class _PagedService extends _Service {
  _PagedService(BookSource source, {String cookieKey = 'cf_clearance'})
    : challenge = NeedsLoginException(
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        domain: 'example.invalid',
        cookieKey: cookieKey,
        message: '站点要求进行人机验证',
      );

  static const rule = ExploreKind(
    title: 'Recent',
    url: 'https://example.invalid/books/{{page}}',
  );
  final NeedsLoginException challenge;
  final pages = <int>[];
  bool verified = false;
  int? failPage;
  bool repeatSecondPage = false;

  @override
  List<ExploreKind> getExploreKinds(BookSource source) => [rule];

  @override
  Future<ExploreResult> explore(
    BookSource source,
    ExploreKind rule, {
    int page = 1,
    Duration timeout = const Duration(seconds: 5),
    int retryCount = 1,
    CancelToken? cancelToken,
  }) async {
    pages.add(page);
    if (page == failPage) {
      return ExploreResult.error(
        error: 'timeout',
        errorType: ExploreErrorType.networkError,
      );
    }
    if (page == 2 && !verified) throw challenge;
    final repeated = repeatSecondPage && page == 2;
    final book = repeated ? 1 : page;
    return ExploreResult.success(
      books: [
        SearchBook(
          bookUrl: '${source.bookSourceUrl}/books/$book',
          name: 'Book $book',
        ),
      ],
      currentPage: page,
      nextPageUrl: page == 1 || repeated ? '/books/${page + 1}' : null,
    );
  }
}

class _Service extends Fake implements BookSourceExploreService {
  Future<List<ExploreKind>> Function(BookSource)? load;

  @override
  Future<List<ExploreKind>> getExploreKindsAsync(BookSource source) async =>
      load?.call(source) ?? getExploreKinds(source);

  @override
  List<ExploreKind> getExploreKinds(BookSource source) => const [];

  @override
  String buildExploreKindsKey(BookSource source) => source.bookSourceUrl;

  @override
  DateTime? exploreKindsExpiry(String key) => null;
}
