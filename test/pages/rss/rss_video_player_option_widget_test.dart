import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/pages/rss/rss_articles_page.dart';
import 'package:legado_ios/pages/rss/widgets/rss_video_player_option.dart';
import 'package:legado_ios/pages/rss/rss_native_video_player_page.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = RssSource(
    sourceUrl: 'https://other.example.com/feed.xml',
    sourceName: '视频订阅',
    contentRenderMode: ContentRenderMode.native,
    header: '{"Authorization":"not-for-other-hosts"}',
  );
  const videos = '''
    <rss><channel><title>Demo</title>
    <item><title>一段由 RSS 提供的视频</title><link>/watch/1</link>
      <description>订阅源发布的视频简介</description>
      <enclosure url="https://cdn.example.com/opaque" type="video/mp4"/>
    </item></channel></rss>
  ''';
  const links = '''
    <feed xmlns="http://www.w3.org/2005/Atom">
      <title>Demo</title><entry><title>一条平台视频</title>
      <link rel="alternate" href="https://www.youtube.com/watch?v=test_123"/>
    </entry></feed>
  ''';

  for (final withEnclosure in [false, true]) {
    testWidgets(
      'Bilibili Atom entry uses the Legado reader in auto mode (enclosure=$withEnclosure)',
      (tester) async {
        const source = RssSource(
          sourceUrl: 'https://feed.example.com/videos.atom',
          sourceName: '视频订阅',
          header: '{"Authorization":"feed-only"}',
          enabledCookieJar: false,
        );
        final title = withEnclosure ? 'Spring（春）' : '小角色大舞台';
        final original = withEnclosure
            ? 'https://www.bilibili.com/video/BV1Yb411g7VV/?p=1&t=6'
            : 'https://www.bilibili.com/video/BV1sr786BEFe/?p=1&t=6';
        // Spring is published under CC BY 4.0 (© Blender Foundation).
        // This is Blender's own file, not a stream retrieved from Bilibili.
        const enclosure =
            'https://video.blender.org/object-storage/web_videos/3d95fb3d-c866-42c8-9db1-fe82f48ccb95-240.mp4';
        final savedVideoPlatform = VideoPlayerPlatform.instance;
        final savedLauncher = UrlLauncherPlatform.instance;
        final videoPlatform = _VideoPlatform();
        final launcher = _RecordingLauncher();
        VideoPlayerPlatform.instance = videoPlatform;
        UrlLauncherPlatform.instance = launcher;
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(const Size(320, 650));
        const tts = MethodChannel('flutter_tts');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(tts, (_) async => 1);
        addTearDown(() async {
          messenger.setMockMethodCallHandler(tts, null);
          await tester.binding.setSurfaceSize(null);
          VideoPlayerPlatform.instance = savedVideoPlatform;
          UrlLauncherPlatform.instance = savedLauncher;
          unawaited(videoPlatform.events.close());
        });
        final parsed = await RssParser.parse(
          source: source,
          sortName: '',
          sortUrl: source.sourceUrl,
          responseUrl: source.sourceUrl,
          body:
              '''
            <feed xmlns="http://www.w3.org/2005/Atom">
              <title>视频订阅</title>
              <entry><title>$title</title>
                <link rel="alternate" href="${original.replaceAll('&', '&amp;')}"/>
                <summary type="html"><![CDATA[
                  <p>订阅提供的说明</p>
                  <script>window.video="https://unrelated.example/script-only.mp4";</script>
                ]]></summary>
                ${withEnclosure ? '<link rel="enclosure" type="video/mp4" href="$enclosure"/>' : ''}
              </entry>
            </feed>
          ''',
        );
        expect(source.contentRenderMode, ContentRenderMode.auto);
        expect(source.effectiveRenderMode, ContentRenderMode.webView);

        final boundaryKey = GlobalKey();
        const evidence = String.fromEnvironment('RSS_BILIBILI_EVIDENCE');
        if (evidence.isNotEmpty) await _loadEvidenceFonts(tester);
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: ChangeNotifierProvider(
              create: (_) => RssReaderSettingsProvider(),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData(
                  platform: TargetPlatform.iOS,
                  brightness: Brightness.dark,
                  fontFamily: evidence.isEmpty ? null : 'RssEvidenceSans',
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(evidence.isEmpty ? 2 : 1.3),
                  ),
                  child: child!,
                ),
                home: RssArticlesPage(
                  source: source,
                  repository: _VideoFixtureRepository(
                    source,
                    parsed.articles.single,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(find.byType(RssArticleReaderPage), findsOneWidget);
        expect(find.byType(WebViewWidget), findsNothing);
        expect(find.text('订阅提供的说明'), findsOneWidget);
        expect(launcher.urls, isEmpty);
        expect(videoPlatform.createCalls, 0);
        if (evidence.isNotEmpty) {
          await _capture(
            tester,
            boundaryKey,
            '$evidence/${withEnclosure ? 'bilibili-enclosure' : 'bilibili-link'}.png',
          );
        }
        if (withEnclosure) {
          final play = find.byTooltip('应用内播放');
          expect(play, findsOneWidget);
          await tester.ensureVisible(play);
          await tester.tap(play);
          await tester.pump();
          videoPlatform.events.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(seconds: 60),
              size: const Size(320, 180),
            ),
          );
          await tester.pumpAndSettle();
          expect(videoPlatform.lastUri, enclosure);
          expect(videoPlatform.lastHeaders, isEmpty);
          expect(videoPlatform.playCalls, 1);
          expect(find.byType(WebViewWidget), findsNothing);
          expect(find.byTooltip('全屏'), findsOneWidget);
          expect(find.byTooltip('快进 10 秒'), findsOneWidget);
        } else {
          expect(find.byTooltip('应用内播放'), findsNothing);
          expect(find.text('订阅未提供可在应用内播放的视频'), findsOneWidget);
          final external = find.text('前往哔哩哔哩');
          await tester.ensureVisible(external);
          await tester.tap(external);
          await tester.pumpAndSettle();
          expect(launcher.urls, [original]);
          expect(videoPlatform.createCalls, 0);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('explicit WebView remains an override for a Bilibili entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => RssReaderSettingsProvider(),
        child: const MaterialApp(
          home: Scaffold(
            body: RssArticleReaderContent(
              source: RssSource(
                sourceUrl: 'https://feed.example.com/videos.atom',
                sourceName: '视频订阅',
                contentRenderMode: ContentRenderMode.webView,
              ),
              article: RssArticle(
                origin: 'https://feed.example.com/videos.atom',
                link: 'https://www.bilibili.com/video/BV1sr786BEFe/',
                title: '小角色大舞台',
                description: '<p>订阅提供的说明</p>',
              ),
              initialWebErrorForTesting: '测试网页模式',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('网页加载失败'), findsOneWidget);
    expect(find.text('前往哔哩哔哩'), findsNothing);
    await tester.tap(find.text('返回原生摘要'));
    await tester.pumpAndSettle();
    expect(find.text('订阅提供的说明'), findsOneWidget);
    expect(find.text('前往哔哩哔哩'), findsOneWidget);
  });

  testWidgets('narrow article keeps audio playback actions accessible', (
    tester,
  ) async {
    var nativeTapped = false;
    Uri? external;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            child: RssVideoPlayerOption(
              htmlContent:
                  '<audio controls src="../media/episode.mp3"></audio>',
              baseUrl: 'https://example.com/post/1',
              articleUrl: 'https://example.com/post/1',
              onPlayNative: () => nativeTapped = true,
              onPlayInWebView: () {},
              onOpenMediaPage: (uri) => external = uri,
            ),
          ),
        ),
      ),
    );

    expect(find.text('音频'), findsOneWidget);
    await tester.tap(find.text('应用内播放'));
    expect(nativeTapped, isTrue);
    await tester.tap(find.text('打开原文'));
    expect(external.toString(), 'https://example.com/post/1');
    expect(tester.takeException(), isNull);
  });

  for (final (label, body) in [
    ('direct', videos),
    ('page', links),
    ('linux', videos),
  ]) {
    testWidgets('parsed video reaches reader and safe playback action ($label)', (
      tester,
    ) async {
      final entrySource = label == 'direct'
          ? source.copyWith(contentRenderMode: ContentRenderMode.auto)
          : source;
      const evidence = String.fromEnvironment('RSS_VIDEO_EVIDENCE');
      await tester.binding.setSurfaceSize(const Size(320, 620));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final key = GlobalKey();
      final launcher = _RecordingLauncher();
      final previous = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      const ttsChannel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(ttsChannel, (_) async => 1);
      addTearDown(() => messenger.setMockMethodCallHandler(ttsChannel, null));

      final result = await RssParser.parse(
        source: entrySource,
        sortName: '',
        sortUrl: source.sourceUrl,
        responseUrl: source.sourceUrl,
        body: body,
      );
      if (evidence.isNotEmpty) await _loadEvidenceFonts(tester);

      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ChangeNotifierProvider(
            create: (_) => RssReaderSettingsProvider(),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                platform: label == 'linux'
                    ? TargetPlatform.linux
                    : TargetPlatform.iOS,
                brightness: Brightness.dark,
                fontFamily: evidence.isEmpty ? null : 'RssEvidenceSans',
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(evidence.isEmpty ? 2 : 1.3),
                ),
                child: child!,
              ),
              home: RssArticleReaderPage(
                article: result.articles.single.markAsRead(),
                source: entrySource,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      if (evidence.isNotEmpty) {
        await _capture(tester, key, '$evidence/$label.png');
      }
      if (label == 'direct') {
        expect(find.text('订阅源发布的视频简介'), findsOneWidget);
        expect(find.text('当前显示订阅摘要'), findsOneWidget);
        expect(find.text('打开原文'), findsOneWidget);
        await tester.tap(find.text('应用内播放'));
        await tester.pumpAndSettle();
        // This widget harness has no OS decoding plugin; verify actionable failure.
        expect(find.text('无法加载媒体'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);
        if (evidence.isNotEmpty) {
          await _capture(tester, key, '$evidence/error.png');
        }
        await tester.tap(find.text('用浏览器打开原文'));
        await tester.pumpAndSettle();
        expect(launcher.urls, ['https://other.example.com/watch/1']);
        expect(find.text('无法加载媒体'), findsOneWidget);
      } else {
        expect(find.text('应用内播放'), findsNothing);
        final isLinux = label == 'linux';
        expect(
          find.byKey(const ValueKey('rss-external-video-window')),
          findsOneWidget,
        );
        await tester.tap(find.text(isLinux ? '浏览器打开' : '前往 YouTube'));
        await tester.pumpAndSettle();
        expect(launcher.urls, [
          isLinux
              ? 'https://cdn.example.com/opaque'
              : 'https://www.youtube.com/watch?v=test_123',
        ]);
      }
      expect(tester.takeException(), isNull);
    });
  }
  for (final isLive in [false, true]) {
    testWidgets(
      'article video remains inline and keeps one controller in full screen (live=$isLive)',
      (tester) async {
        const evidence = String.fromEnvironment('RSS_VIDEO_EVIDENCE');
        final oldPlatform = VideoPlayerPlatform.instance;
        final frame = File('$evidence/fixture-frame.png');
        final decoded = evidence.isNotEmpty && frame.existsSync()
            ? await tester.runAsync(() async {
                final codec = await ui.instantiateImageCodec(
                  frame.readAsBytesSync(),
                );
                try {
                  return (await codec.getNextFrame()).image;
                } finally {
                  codec.dispose();
                }
              })
            : null;
        final fake = _VideoPlatform(frame: decoded);
        VideoPlayerPlatform.instance = fake;
        addTearDown(() async {
          VideoPlayerPlatform.instance = oldPlatform;
          await fake.events.close();
          decoded?.dispose();
        });
        await tester.binding.setSurfaceSize(const Size(320, 620));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});
        if (evidence.isNotEmpty) await _loadEvidenceFonts(tester);
        final key = GlobalKey();

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ChangeNotifierProvider(
              create: (_) => RssReaderSettingsProvider(),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData(
                  platform: TargetPlatform.iOS,
                  brightness: Brightness.dark,
                  fontFamily: evidence.isEmpty ? null : 'RssEvidenceSans',
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(evidence.isEmpty ? 2 : 1.3),
                  ),
                  child: child!,
                ),
                home: RssArticleReaderPage(
                  article: RssArticle(
                    origin: source.sourceUrl,
                    title: '内嵌视频演示',
                    link: 'https://other.example.com/watch/1',
                    read: true,
                    content:
                        '<video src="https://cdn.example.com/demo.mp4"></video><p>视频说明</p>',
                  ),
                  source: source,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final window = find.byKey(const ValueKey('rss-inline-video-window'));
        expect(window, findsOneWidget);
        final size = tester.getSize(window);
        expect(size.width / size.height, closeTo(16 / 9, .01));
        expect(fake.createCalls, 0);
        await tester.ensureVisible(find.byTooltip('应用内播放'));
        await tester.tap(find.byTooltip('应用内播放'));
        await tester.pump();
        fake.events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: isLive ? Duration.zero : const Duration(seconds: 60),
            size: const Size(320, 180),
          ),
        );
        await tester.pumpAndSettle();
        expect(fake.createCalls, 1);
        expect(fake.playCalls, 1);
        expect(fake.lastHeaders, isEmpty);
        expect(find.byType(RssNativeVideoPlayerPage), findsNothing);
        expect(window, findsOneWidget);

        Future<void> tap(String tooltip) async {
          final target = find.byTooltip(tooltip);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        final progress = find.byKey(const ValueKey('rss-video-progress'));
        if (isLive) {
          expect(progress, findsNothing);
          expect(find.byTooltip('快进 10 秒'), findsNothing);
        } else {
          await tap('快进 10 秒');
          expect(fake.position, const Duration(seconds: 10));
          await tap('后退 10 秒');
          expect(fake.position, Duration.zero);
          await tester.ensureVisible(progress);
          await tester.tapAt(tester.getCenter(progress));
          await tester.pumpAndSettle();
          expect(fake.position.inSeconds, inInclusiveRange(28, 32));
        }
        final beforeFullscreen = fake.position;
        if (evidence.isNotEmpty && !isLive) {
          await _capture(tester, key, '$evidence/inline-controls.png');
        }
        await tap('全屏');
        expect(
          find.byKey(const ValueKey('rss-video-fullscreen')),
          findsOneWidget,
        );
        expect(fake.createCalls, 1);
        expect(fake.position, beforeFullscreen);
        if (!isLive) {
          await tap('快进 10 秒');
          expect(fake.position, beforeFullscreen + const Duration(seconds: 10));
        }
        await tap('暂停');
        if (evidence.isNotEmpty && !isLive) {
          await _capture(tester, key, '$evidence/fullscreen.png');
        }
        final beforeExit = fake.position;
        if (isLive) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        } else {
          await tap('退出全屏');
        }
        expect(window, findsOneWidget);
        expect(find.byTooltip('播放'), findsOneWidget);
        expect(fake.createCalls, 1);
        expect(fake.position, beforeExit);
        if (!isLive) {
          fake.events.addError(
            PlatformException(code: 'decoder_lost', message: 'decoder lost'),
          );
          await tester.pumpAndSettle();
          expect(find.text('无法加载媒体'), findsOneWidget);
          expect(find.text('用浏览器打开原文'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'player exposes browser fallback after playback starts and fails',
    (tester) async {
      final oldPlatform = VideoPlayerPlatform.instance;
      final fake = _VideoPlatform();
      VideoPlayerPlatform.instance = fake;
      addTearDown(() async {
        VideoPlayerPlatform.instance = oldPlatform;
        await fake.events.close();
      });
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: RssNativeVideoPlayerPage(
            mediaItems: const [
              RssMediaItem(
                url: 'https://safe.test/video.mp4',
                kind: RssMediaKind.video,
                sourceType: VideoSourceType.direct,
              ),
            ],
            onOpenFallback: () => opened = true,
          ),
        ),
      );
      await tester.pump();
      fake.events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 20),
          size: const Size(320, 180),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停'), findsOneWidget);
      await tester.tap(find.byTooltip('暂停'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('播放'), findsOneWidget);
      fake.events.addError(
        PlatformException(code: 'decoder_lost', message: 'decoder lost'),
      );
      await tester.pumpAndSettle();
      expect(find.text('无法加载媒体'), findsOneWidget);
      await tester.tap(find.text('用浏览器打开'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}

class _VideoPlatform extends VideoPlayerPlatform {
  _VideoPlatform({this.frame});
  final ui.Image? frame;
  final events = StreamController<VideoEvent>();
  Duration position = Duration.zero;
  int createCalls = 0;
  int playCalls = 0;
  String? lastUri;
  Map<String, String>? lastHeaders;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    createCalls++;
    lastUri = options.dataSource.uri;
    lastHeaders = options.dataSource.httpHeaders;
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> play(int playerId) async => playCalls++;
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> seekTo(int playerId, Duration target) async => position = target;
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) {
    final fixtureFrame = frame;
    if (fixtureFrame == null) return const SizedBox();
    return Stack(
      fit: StackFit.expand,
      children: [
        RawImage(image: fixtureFrame, fit: BoxFit.contain),
        const Positioned(
          top: 8,
          left: 8,
          child: ColoredBox(
            color: Colors.black87,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text('测试画面', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoFixtureRepository extends RssRepository {
  _VideoFixtureRepository(this.source, this.article);

  final RssSource source;
  final RssArticle article;

  @override
  Future<List<RssSource>> getAllSources({String? orderBy}) async => [source];

  @override
  Future<RssSource?> getSourceByUrl(String sourceUrl) async =>
      sourceUrl == source.sourceUrl ? source : null;

  @override
  Future<List<RssArticle>> getLatestArticlesWithRead(
    String origin, {
    int? limit,
    int? offset,
    String? sort,
  }) async => origin == article.origin && (sort == null || article.sort == sort)
      ? [article]
      : [];

  @override
  Future<void> markArticleAsRead({
    required String origin,
    required String link,
  }) async {}
}

class _RecordingLauncher extends UrlLauncherPlatform {
  @override
  Null get linkDelegate => null;
  final urls = <String>[];

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    urls.add(url);
    return true;
  }
}

Future<void> _loadEvidenceFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final (family, path) in [
      ('RssEvidenceSans', '/System/Library/Fonts/Hiragino Sans GB.ttc'),
      (
        'MaterialIcons',
        '${Platform.environment['HOME']}/development/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
    ]) {
      final file = File(path);
      if (await file.exists()) {
        await (FontLoader(family)..addFont(
              Future.value(ByteData.sublistView(await file.readAsBytes())),
            ))
            .load();
      }
    }
  });
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String path) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
