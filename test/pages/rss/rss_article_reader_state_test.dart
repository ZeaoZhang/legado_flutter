import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/rss/rss_content_service.dart';
import 'package:legado_ios/services/rss/rss_media_request_context.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget harness(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => RssReaderSettingsProvider()),
      ChangeNotifierProvider(
        create: (_) => RssStarProvider(
          repository: RssStarRepository(
            databaseService: DatabaseService.instance,
          ),
        ),
      ),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ttsChannel = MethodChannel('flutter_tts');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, (_) async => 1);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, null);
  });

  for (final (size, scale, dark) in [
    (const Size(390, 844), 1.0, false),
    (const Size(320, 568), 2.0, true),
    (const Size(1200, 850), 1.0, true),
  ]) {
    testWidgets('文章阅读路由在 ${size.width} 下呈现长文', (t) async {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final articleLink = size.width == 320
          ? ''
          : 'https://reader.invalid/essay';
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const evidence = String.fromEnvironment('RSS_READER_EVIDENCE');
      if (evidence.isNotEmpty) {
        await t.runAsync(() async {
          for (final (family, path) in [
            ('RssEvidenceSans', '/System/Library/Fonts/Hiragino Sans GB.ttc'),
            (
              'MaterialIcons',
              '${Platform.environment['HOME']}/development/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ),
          ]) {
            final file = File(path);
            if (!await file.exists()) continue;
            await (FontLoader(family)..addFont(
                  Future.value(ByteData.sublistView(await file.readAsBytes())),
                ))
                .load();
          }
        });
      }
      final captureKey = GlobalKey();
      await t.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => RssReaderSettingsProvider(),
          child: RepaintBoundary(
            key: captureKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                brightness: dark ? Brightness.dark : Brightness.light,
                platform: TargetPlatform.iOS,
                fontFamily: evidence.isEmpty ? null : 'RssEvidenceSans',
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  padding: const EdgeInsets.only(top: 24, bottom: 20),
                ),
                child: child!,
              ),
              home: RssArticleReaderPage(
                article: RssArticle(
                  origin: 'https://reader.invalid/feed.xml',
                  link: articleLink,
                  title: '重拾安静阅读的节奏',
                  read: true,
                  pubDate: '2026-12-16T08:00:00Z',
                  content:
                      '<p>长文阅读需要留白，也需要适度的距离。'
                      '让视线回到文字本身，而不是反复在按钮之间切换。</p>'
                      '<h2>留一点时间给文字</h2>'
                      '${List.filled(14, '<p>从容阅读不意味着放慢所有动作。'
                      '找到顺眼的字距、合适的行宽，然后顺着文字读下去。</p>').join()}',
                ),
                source: const RssSource(
                  sourceUrl: 'https://reader.invalid/feed.xml',
                  sourceName: '城市阅读手记',
                  contentRenderMode: ContentRenderMode.native,
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('重拾安静阅读的节奏'), findsOneWidget);
      expect(find.byTooltip('阅读设置'), findsOneWidget);
      expect(t.takeException(), isNull);
      if (evidence.isNotEmpty) {
        Future<void> capture(String prefix) async {
          final boundary =
              captureKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '$evidence/$prefix-${size.width.toInt()}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await t.tap(find.byTooltip('阅读设置'));
        await t.pumpAndSettle();
        await capture('settings');
        Navigator.of(t.element(find.text('阅读偏好'))).pop();
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('更多阅读操作'));
        await t.pumpAndSettle();
        await capture('more');
        Navigator.of(t.element(find.text('复制链接'))).pop();
        await t.pumpAndSettle();
      }
      expect(find.text('城市阅读手记'), findsOneWidget);
      final title = find.text('重拾安静阅读的节奏');
      final headline = t.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      expect(headline.didExceedMaxLines, isFalse);
      if (scale == 2) expect(t.getSize(title).height, greaterThan(85));
      final before = t.widget<Text>(title).style!.fontSize!;
      final surface = find.byKey(const ValueKey('rss-native-reader-surface'));
      expect(t.getTopLeft(surface).dx, closeTo(t.getTopLeft(title).dx, 0.1));
      expect(t.getSize(surface).width, lessThanOrEqualTo(650));
      await t.tap(find.byTooltip('阅读设置'));
      await t.pumpAndSettle();
      final grow = find.byTooltip('增大字号');
      final addSpace = find.byTooltip('增大行距');
      expect(grow.hitTestable(), findsOneWidget);
      expect(addSpace.hitTestable(), findsOneWidget);
      await t.tap(grow);
      await t.tap(addSpace);
      await t.pumpAndSettle();
      final readerContext = t.element(title);
      final settings = readerContext.read<RssReaderSettingsProvider>();
      expect(settings.settings.fontSize, 17);
      expect(settings.settings.lineHeight, 1.7);
      expect(t.widget<Text>(title).style!.fontSize!, greaterThan(before));
      if (size.width == 390) {
        final night = find.text('深色');
        await t.ensureVisible(night);
        await t.tap(night);
        await t.pumpAndSettle();
        final prefs = await t.runAsync(() => SharedPreferences.getInstance());
        expect(
          prefs!.getString('rss_reader_settings'),
          contains('"darkMode":true'),
        );
        final reloaded = RssReaderSettingsProvider();
        addTearDown(reloaded.dispose);
        await t.runAsync(reloaded.initialize);
        expect(reloaded.settings.fontSize, 17);
        expect(reloaded.settings.lineHeight, 1.7);
        expect(reloaded.settings.darkMode, isTrue);
      }
      if (size.width == 320) {
        final immersive = find.text('沉浸');
        await t.ensureVisible(immersive);
        await t.tap(immersive);
        await t.pumpAndSettle();
        expect(settings.settings.fontSize, 18);
        expect(settings.settings.lineHeight, 1.85);

        final reset = find.text('恢复默认');
        await t.ensureVisible(reset);
        await t.tap(reset);
        await t.pumpAndSettle();
        expect(settings.settings.fontSize, 16);
        expect(settings.settings.lineHeight, 1.6);
      }
      await t.tap(find.byTooltip('关闭阅读设置'));
      await t.pumpAndSettle();
      if (dark || size.width == 390) {
        final appBar = t.widget<AppBar>(find.byType(AppBar));
        expect(appBar.backgroundColor!.computeLuminance(), lessThan(0.04));
      }
      await t.tap(find.byTooltip('更多阅读操作'));
      await t.pumpAndSettle();
      expect(find.text('朗读正文'), findsOneWidget);
      final copy = find.widgetWithText(PopupMenuItem<String>, '复制链接');
      expect(
        t.widget<PopupMenuItem<String>>(copy).enabled,
        articleLink.isNotEmpty,
      );
      if (size.width == 1200) {
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(copy, findsNothing);
      } else if (size.width == 390) {
        await t.tap(copy);
        await t.pumpAndSettle();
        expect(copied, articleLink);
        expect(find.text('链接已复制'), findsOneWidget);
      } else {
        await t.tap(copy);
        await t.pumpAndSettle();
        expect(copy, findsOneWidget);
        expect(copied, isNull);
        Navigator.of(t.element(copy)).pop();
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('窄屏大字下保留订阅摘要，不显示全文阅读时长', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      harness(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: const RssArticleReaderContent(
              article: RssArticle(
                origin: 'https://source.invalid/feed.xml',
                link: '',
                title: '订阅文章只有摘要',
                description: '<p>这是订阅作者填写的摘要。</p>',
              ),
              source: RssSource(
                sourceUrl: 'https://source.invalid/feed.xml',
                sourceName: '一个在窄屏双倍字下本来可能被截断的订阅源名称',
                contentRenderMode: ContentRenderMode.native,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    expect(find.text('当前显示订阅摘要'), findsOneWidget);
    expect(find.text('这是订阅作者填写的摘要。'), findsOneWidget);
    expect(find.textContaining('分钟'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'reader without extractable link shows retry and browser actions',
    (tester) async {
      await tester.pumpWidget(
        harness(
          const RssArticleReaderContent(
            article: RssArticle(
              origin: 'https://source.example/feed.xml',
              link: '',
              title: '无链接文章',
            ),
            source: RssSource(
              sourceUrl: 'https://source.example/feed.xml',
              sourceName: '测试源',
              contentRenderMode: ContentRenderMode.native,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('正文提取失败'), findsOneWidget);
      expect(find.text('重试提取'), findsOneWidget);
      expect(find.text('网页查看'), findsOneWidget);
    },
  );

  testWidgets(
    'webview failure offers reload browser and native-summary fallback',
    (tester) async {
      await tester.pumpWidget(
        harness(
          const RssArticleReaderContent(
            article: RssArticle(
              origin: 'https://source.example/feed.xml',
              link: 'https://source.example/a',
              title: '网页失败文章',
              content: '<p>缓存摘要内容</p>',
            ),
            source: RssSource(
              sourceUrl: 'https://source.example/feed.xml',
              sourceName: '测试源',
              contentRenderMode: ContentRenderMode.webView,
            ),
            initialWebErrorForTesting: '加载失败: net::ERR_FAILED',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('网页加载失败'), findsOneWidget);
      expect(find.text('重新加载'), findsOneWidget);
      expect(find.text('浏览器打开'), findsOneWidget);
      expect(find.text('返回原生摘要'), findsOneWidget);

      await tester.tap(find.text('返回原生摘要'));
      await tester.pump();
      expect(find.textContaining('缓存摘要内容'), findsOneWidget);
    },
  );

  testWidgets(
    'offline extraction failure keeps cached native content visible',
    (tester) async {
      await tester.pumpWidget(
        harness(
          RssArticleReaderContent(
            article: const RssArticle(
              origin: 'https://source.example/feed.xml',
              link: 'https://source.example/a',
              title: '离线文章',
              description: '<p>缓存摘要内容</p>',
            ),
            source: const RssSource(
              sourceUrl: 'https://source.example/feed.xml',
              sourceName: '测试源',
              contentRenderMode: ContentRenderMode.native,
            ),
            contentService: _ThrowingContentService(
              const SocketException('Failed host lookup'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('离线模式，正在显示已缓存正文'), findsOneWidget);
      expect(find.textContaining('缓存摘要内容'), findsOneWidget);
    },
  );

  testWidgets('长按首图沿用显示时的专用请求头，复制地址不包含请求选项', (tester) async {
    RssMediaRequestContext? selected;
    await tester.pumpWidget(
      harness(
        RssArticleReaderContent(
          article: const RssArticle(
            origin: 'https://source.example/feed.xml',
            link: 'https://source.example/a',
            title: '图文',
            image:
                'https://img.example/cover.jpg,{"headers":{"Referer":"https://inline.example/"}}',
            content: '<p>正文</p>',
          ),
          source: const RssSource(
            sourceUrl: 'https://source.example/feed.xml',
            sourceName: '测试源',
            header:
                '{"Referer":"https://source.example/","User-Agent":"Reader"}',
            enabledCookieJar: false,
            contentRenderMode: ContentRenderMode.native,
          ),
          onImageLongPress: (request) => selected = request,
          contentService: _ThrowingContentService(
            const SocketException('offline'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final lead = find.byKey(const ValueKey('rss-reader-lead-media'));
    final image = tester.widget<CachedNetworkImage>(
      find.descendant(of: lead, matching: find.byType(CachedNetworkImage)),
    );
    await tester.longPress(lead);
    expect(selected?.url, 'https://img.example/cover.jpg');
    expect(selected?.headers, same(image.httpHeaders));
    expect(selected?.headers?['Referer'], 'https://inline.example/');
    expect(selected?.headers?['User-Agent'], 'Reader');
  });
  testWidgets('wide native reader constrains readable width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      harness(
        RssArticleReaderContent(
          article: const RssArticle(
            origin: 'https://source.example/feed.xml',
            link: 'https://source.example/a',
            title: '宽屏文章',
            content: '<p>正文内容</p>',
          ),
          source: const RssSource(
            sourceUrl: 'https://source.example/feed.xml',
            sourceName: '测试源',
            contentRenderMode: ContentRenderMode.native,
          ),
          contentService: _ThrowingContentService(
            const SocketException('Failed host lookup'),
          ),
        ),
      ),
    );
    await tester.pump();

    final surface = tester.getSize(
      find.byKey(const ValueKey('rss-native-reader-surface')),
    );
    expect(surface.width, lessThanOrEqualTo(760));
  });
}

class _ThrowingContentService extends RssContentService {
  _ThrowingContentService(this.error) : super(fetcher: _NoopAdaptiveFetcher());

  final Object error;

  @override
  Future<RssArticle?> ensureArticleContent({
    required RssArticle article,
    required RssSource source,
    bool cacheResult = true,
  }) async {
    throw error;
  }
}

class _NoopAdaptiveFetcher implements AdaptiveFetcher {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
