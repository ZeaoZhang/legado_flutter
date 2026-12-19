import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_source_edit_screen.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_category_detector.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';

class _Detector extends Fake implements RssCategoryDetector {
  String? requestedOrigin;
  @override
  Future<CategoryDetectionResult> detect(String siteUrl) async {
    requestedOrigin = siteUrl;
    return CategoryDetectionResult(
      siteUrl: siteUrl,
      siteType: RssCategoryDetector.typeGenericCms,
      categories: const [
        DetectedCategory(name: '新分类', url: 'https://example.invalid/news'),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('关闭分类检测结果保留草稿和已添加的分类', (tester) async {
    final detector = _Detector();
    await tester.pumpWidget(
      MaterialApp(
        home: RssSourceEditScreen(
          rssSource: RssSource(
            sourceName: '示例',
            sourceUrl: 'https://example.invalid:8123/feed?lang=zh',
          ),
          categoryDetector: detector,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '未保存的名称');
    final input = find.byType(TextFormField).at(5);
    await tester.enterText(input, '旧分类::https://example.invalid/old');
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('智能检测分类'));
    expect(detector.requestedOrigin, 'https://example.invalid:8123');
    await tap(find.text('新分类'));
    final close = find.byTooltip('关闭分类检测结果');
    expect(tester.getSize(close).shortestSide, greaterThanOrEqualTo(44));
    await tap(close);
    expect(find.text('添加全部'), findsNothing);
    expect(find.text('未保存的名称'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(input).controller!.text,
      '旧分类::https://example.invalid/old&&新分类::https://example.invalid/news',
    );
    expect(find.byType(RssSourceEditScreen), findsOneWidget);
  });

  testWidgets('窄屏大字下过滤标签完整显示，保存仍有名称和足够热区', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: RssSourceEditScreen()));
    await tester.ensureVisible(find.text('内容过滤'));
    await tester.pumpAndSettle();
    final tab = find.widgetWithText(Tab, '内容过滤');
    expect(tester.getSize(tab).height, greaterThanOrEqualTo(66));
    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(find.text('内容过滤规则'), findsOneWidget);
    expect(
      tester.getSize(find.byTooltip('保存')).shortestSide,
      greaterThanOrEqualTo(44),
    );
  });
  testWidgets('RSS 编辑页调试源携带高级字段', (tester) async {
    RssSource? debugSource;
    final source = RssSource(
      sourceUrl: 'https://rss.example/feed.xml',
      sourceName: '调试RSS',
      sourceIcon: 'https://rss.example/icon.png',
      sourceGroup: '视频',
      sourceComment: 'comment',
      sortUrl: '分类::https://rss.example/cat.xml',
      variableComment: '变量说明',
      loginUrl: 'https://rss.example/login',
      loginUi: '[{"name":"u"}]',
      loginCheckJs: 'return true',
      ruleArticles: r'$.list',
      ruleTitle: r'$.title',
      ruleLink: r'$.url',
      ruleContent: '.content',
      header: '{"User-Agent":"Test"}',
      jsLib: 'function sign(){}',
      coverDecodeJs: '  decode(result);\n',
      style: 'body{color:red;}',
      injectJs: 'window.injected=true;',
      contentWhitelist: 'rss.example',
      contentBlacklist: 'ads.example',
      shouldOverrideUrlLoading: 'url.includes("ads")',
      concurrentRate: '1/1000',
      enabledCookieJar: false,
      singleUrl: true,
      articleStyle: 2,
      contentRenderMode: ContentRenderMode.native,
      enableJs: false,
      loadWithBaseUrl: false,
      customOrder: 9,
    );

    final router = GoRouter(
      initialLocation: AppRouter.rssSourceEdit,
      routes: [
        GoRoute(
          path: AppRouter.rssSourceEdit,
          builder: (context, state) => ChangeNotifierProvider(
            create: (_) => RSSManagementProvider(
              databaseService: DatabaseService.instance,
            ),
            child: RssSourceEditScreen(rssSource: source),
          ),
        ),
        GoRoute(
          path: AppRouter.rssSourceDebug,
          builder: (context, state) {
            debugSource = state.extra as RssSource;
            return const Scaffold(body: Text('RSS调试页'));
          },
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.bug_report));
    await tester.pumpAndSettle();

    expect(find.text('RSS调试页'), findsOneWidget);
    expect(debugSource, isNotNull);
    expect(debugSource!.sourceUrl, source.sourceUrl);
    expect(debugSource!.variableComment, source.variableComment);
    expect(debugSource!.loginUrl, source.loginUrl);
    expect(debugSource!.loginUi, source.loginUi);
    expect(debugSource!.loginCheckJs, source.loginCheckJs);
    expect(debugSource!.jsLib, source.jsLib);
    expect(debugSource!.style, source.style);
    expect(debugSource!.injectJs, source.injectJs);
    expect(debugSource!.contentWhitelist, source.contentWhitelist);
    expect(debugSource!.contentBlacklist, source.contentBlacklist);
    expect(
      debugSource!.shouldOverrideUrlLoading,
      source.shouldOverrideUrlLoading,
    );
    expect(debugSource!.concurrentRate, source.concurrentRate);
    expect(debugSource!.enabledCookieJar, isFalse);
    expect(debugSource!.enableJs, isFalse);
    expect(debugSource!.loadWithBaseUrl, isFalse);
    expect(debugSource!.sortUrl, source.sortUrl);
    expect(debugSource!.singleUrl, isTrue);
    expect(debugSource!.articleStyle, source.articleStyle);
    expect(debugSource!.coverDecodeJs, source.coverDecodeJs);
    expect(debugSource!.contentRenderMode, source.contentRenderMode);
  });
}
