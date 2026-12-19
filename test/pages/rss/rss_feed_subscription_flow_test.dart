import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/pages/rss/rss_articles_page.dart';
import 'package:legado_ios/pages/rss/rss_main_page.dart';
import 'package:legado_ios/pages/rss/rss_management_screen.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/import/rss_import_preview_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_utils/rss_test_db.dart';

const _url = 'https://feed.invalid/atom.xml';
const _first = '第一篇 · 最新发布';
const _second = '第二篇 · 订阅摘要';
const _body =
    '''
<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
<title>独立测试订阅</title>
<entry><title>$_first</title><link href="/a"/><summary>这是第一篇的摘要。</summary></entry>
<entry><title>$_second</title><link href="/b"/><summary>这是第二篇的摘要。</summary></entry>
</feed>
''';

const _evidence = String.fromEnvironment('RSS_TEST_EVIDENCE');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final fromHome in [true, false]) {
    testWidgets('RSS ${fromHome ? '主页' : '管理页'}: 验证、取消、确认保存及立即阅读', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = fromHome
          ? const Size(390, 844)
          : const Size(320, 568);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 20);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      sqfliteFfiInit();
      final database = DatabaseService.instance;
      final db = (await tester.runAsync(() async {
        final isolated = await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, _) => createRssTestTables(db),
          ),
        );
        await database.setTestDatabase(isolated);
        return isolated;
      }))!;
      addTearDown(() async {
        database.clearTestDatabase();
        await db.close();
      });
      final repo = RssRepository(databaseService: database);
      final adapter = _FixtureFeedAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final provider = RSSManagementProvider(
        databaseService: database,
        rssRepository: repo,
        feedPreviewService: RssImportPreviewService(
          databaseService: database,
          dio: dio,
        ),
      );
      addTearDown(provider.dispose);
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => fromHome
                ? const Scaffold(body: RssMainPage())
                : const RSSManagementScreen(),
          ),
          GoRoute(
            path: AppRouter.rssArticleList,
            builder: (_, state) => Scaffold(
              body: RssArticlesPage.scope(
                scope: state.extra! as RssArticleListScope,
                repository: repo,
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      final captureKey = GlobalKey();
      if (_evidence.isNotEmpty) {
        await tester.runAsync(() async {
          for (final (family, path) in [
            ('RssEvidenceSans', '/System/Library/Fonts/Hiragino Sans GB.ttc'),
            (
              'CupertinoSystemDisplay',
              '/System/Library/Fonts/Hiragino Sans GB.ttc',
            ),
            (
              'CupertinoSystemText',
              '/System/Library/Fonts/Hiragino Sans GB.ttc',
            ),
            (
              'packages/cupertino_icons/CupertinoIcons',
              '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/cupertino_icons-1.0.9/assets/CupertinoIcons.ttf',
            ),
            (
              'MaterialIcons',
              '${Platform.environment['HOME']}/development/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ),
          ]) {
            final file = File(path);
            if (!await file.exists()) continue;
            final font = FontLoader(family)
              ..addFont(
                Future.value(ByteData.sublistView(await file.readAsBytes())),
              );
            await font.load();
          }
        });
      }
      Future<void> capture(String state) async {
        if (_evidence.isEmpty) return;
        final boundary =
            captureKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$_evidence/rss-${fromHome ? '390' : '320'}-$state.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.pumpWidget(
        ChangeNotifierProvider<RSSManagementProvider>.value(
          value: provider,
          child: RepaintBoundary(
            key: captureKey,
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: _evidence.isEmpty
                  ? null
                  : ThemeData(
                      platform: TargetPlatform.iOS,
                      fontFamily: 'RssEvidenceSans',
                    ),
              routerConfig: router,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(fromHome ? 1 : 2)),
                child: child!,
              ),
            ),
          ),
        ),
      );
      Future<void> waitFor(Finder finder) async {
        for (int i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await tester.pump(const Duration(milliseconds: 80));
          if (tester.takeException() case final Object error) {
            fail('$finder: $error');
          }
          if (finder.evaluate().isNotEmpty) {
            await tester.pump(const Duration(milliseconds: 380));
            return;
          }
        }
        fail('Expected $finder');
      }

      Future<void> tapVisible(Finder finder) async {
        await waitFor(finder);
        await tester.ensureVisible(finder);
        await tester.pump();
        expect(finder.hitTestable(), findsOneWidget);
        await tester.tap(finder);
        await tester.pump(const Duration(milliseconds: 380));
      }

      Future<void> open() async {
        if (fromHome) {
          await tapVisible(find.byTooltip('更多'));
        } else {
          expect(find.text('添加订阅源'), findsNothing);
        }
        await tapVisible(fromHome ? find.text('添加订阅') : find.byTooltip('添加订阅'));
      }

      final field = find.byKey(const ValueKey('rss-feed-address'));
      await open();
      final validate = find.text('验证并预览');
      await tester.enterText(field, 'not a url');
      await tapVisible(validate);
      expect(adapter.requests, isEmpty);
      expect(find.text('请输入完整的 HTTP 或 HTTPS 订阅地址。'), findsOneWidget);
      await tester.enterText(field, _url);
      await tapVisible(validate);
      await waitFor(find.text(_first));
      expect(await tester.runAsync(repo.getAllSources), isEmpty);
      await tapVisible(find.byTooltip('关闭'));
      expect(await tester.runAsync(repo.getAllSources), isEmpty);

      await open();
      await tester.enterText(field, _url);
      await tapVisible(validate);
      await waitFor(find.text(_second));
      expect(find.text('订阅并阅读').hitTestable(), findsOneWidget);
      await capture('preview');
      await tapVisible(find.text('订阅并阅读'));
      await waitFor(find.byType(RssArticlesPage));
      await waitFor(find.text(_first));
      expect(find.text(_second), findsOneWidget);
      await capture('articles');
      expect(adapter.requests, [
        _url,
        _url,
      ], reason: 'seed without a third network refresh');
      expect(provider.allArticleCount, 2);
      expect(provider.unreadArticleCount, 2);
      final sources = await tester.runAsync(repo.getAllSources);
      expect(sources!.single.sourceUrl, _url);
      expect(sources.single.enableJs, isFalse);
      final cached = await tester.runAsync(
        () => repo.getLatestArticlesWithRead(_url),
      );
      expect(cached!.map((article) => article.title), [_first, _second]);
      expect(cached.first.link, 'https://feed.invalid/a');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _FixtureFeedAdapter implements HttpClientAdapter {
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri.toString());
    return ResponseBody.fromString(
      _body.trim(),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/atom+xml; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
