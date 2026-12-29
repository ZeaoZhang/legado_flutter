import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/pages/about/about_page.dart';
import 'package:legado_ios/pages/about/changelog_page.dart';
import 'package:legado_ios/pages/about/contributors_page.dart';
import 'package:legado_ios/pages/about/licenses_page.dart';
import 'package:legado_ios/pages/settings/privacy_settings_page.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/utils/routes/rss_routes.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackageInfo.setMockInitialValues(
      appName: 'Legado Release Test',
      packageName: 'com.example.legadoIos',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  testWidgets('关于页和检查更新入口可见', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AboutPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('关于'), findsOneWidget);
    expect(find.text('com.example.legadoIos'), findsOneWidget);
    expect(
      find.text(isStoreRelease ? '前往 App Store 更新' : '检查更新'),
      findsOneWidget,
    );
    expect(find.text('开源协议'), findsOneWidget);
    expect(find.text('上游贡献者'), findsOneWidget);
    expect(find.text('上游更新日志'), findsOneWidget);
  });

  for (final outcome in ['success', 'false', 'exception']) {
    testWidgets(
      'store update opens configured product page: $outcome',
      (tester) async {
        final launcher = _installLauncher(outcome);
        await tester.pumpWidget(const MaterialApp(home: AboutPage()));
        final tile = find.text('前往 App Store 更新');
        await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(launcher.urls, [
          const String.fromEnvironment('LEGADO_STORE_URL'),
        ]);
        expect(
          find.textContaining('无法查看商店更新'),
          outcome == 'success' ? findsNothing : findsOneWidget,
        );
      },
      skip: !isStoreRelease || storeReleaseMaterials.storeUri == null,
    );

    testWidgets(
      'privacy policy opens configured destination: $outcome',
      (tester) async {
        final launcher = _installLauncher(outcome);
        await tester.pumpWidget(const MaterialApp(home: PrivacySettingsPage()));
        final tile = find.text('发行方隐私政策');
        await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(launcher.urls, [
          const String.fromEnvironment('LEGADO_PRIVACY_POLICY_URL'),
        ]);
        expect(
          find.text('无法打开隐私政策'),
          outcome == 'success' ? findsNothing : findsOneWidget,
        );
      },
      skip: storeReleaseMaterials.privacyPolicyUri == null,
    );
  }

  testWidgets(
    'support link reports launcher exception',
    (tester) async {
      final launcher = _installLauncher('exception');
      await tester.pumpWidget(const MaterialApp(home: AboutPage()));
      await tester.pumpAndSettle();
      final tile = find.text('技术支持');
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(launcher.urls, [
        isStoreRelease
            ? const String.fromEnvironment('LEGADO_SUPPORT_URL')
            : 'https://github.com/ZeaoZhang/legado_flutter/issues',
      ]);
      expect(find.text('无法打开链接'), findsOneWidget);
    },
    skip: isStoreRelease && storeReleaseMaterials.supportUri == null,
  );

  testWidgets('开源协议从打包声明读取，多包共用的声明可检索和查看', (tester) async {
    LicenseRegistry.addLicense(() async* {
      yield const LicenseEntryWithLineBreaks([
        'Flutter',
        'my_package',
      ], 'First license.');
      yield const LicenseEntryWithLineBreaks(['my_package'], 'Second license.');
    });
    addTearDown(LicenseRegistry.reset);
    await tester.pumpWidget(const MaterialApp(home: LicensesPage()));
    await tester.pumpAndSettle();

    expect(find.text('开源协议'), findsOneWidget);
    expect(find.text('Flutter'), findsOneWidget);
    expect(find.text('2 份许可声明'), findsOneWidget);
    await tester.enterText(find.byType(SearchBar), 'MY_PAC');
    await tester.pump();
    expect(find.text('Flutter'), findsNothing);
    await tester.tap(find.text('my_package'));
    await tester.pumpAndSettle();
    expect(find.text('First license.'), findsOneWidget);
    expect(find.text('Second license.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(SearchBar), 'not-a-real-package');
    await tester.pump();
    expect(find.text('未找到匹配的依赖库'), findsOneWidget);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('Flutter'), findsOneWidget);
  });

  testWidgets('贡献者和更新日志页可打开并显示数据', (tester) async {
    final contributorsDio = _dioWithResponse([
      {
        'login': 'release-tester',
        'id': 1,
        'avatar_url': 'https://example.com/avatar.png',
        'html_url': 'https://example.com/release-tester',
        'contributions': 9,
        'type': 'User',
      },
    ]);

    await tester.pumpWidget(
      MaterialApp(home: ContributorsPage(dio: contributorsDio)),
    );
    await tester.pump();
    expect(find.text('上游贡献者'), findsOneWidget);
    await _pumpUntilFound(tester, find.text('感谢所有贡献者'));
    expect(find.text('感谢所有贡献者'), findsOneWidget);
    expect(find.text('release-tester'), findsOneWidget);

    final changelogDio = _dioWithResponse([
      {
        'tag_name': 'v1.2.3',
        'name': 'Release 1.2.3',
        'body': '发布测试更新',
        'published_at': '2026-05-19T00:00:00Z',
        'html_url': 'https://example.com/releases/v1.2.3',
        'prerelease': false,
      },
    ]);

    await tester.pumpWidget(
      MaterialApp(home: ChangelogPage(dio: changelogDio)),
    );
    await tester.pump();
    expect(find.text('上游更新日志'), findsOneWidget);
    await _pumpUntilFound(tester, find.text('版本历史'));
    expect(find.text('版本历史'), findsOneWidget);
    expect(find.text('v1.2.3'), findsOneWidget);
  });

  testWidgets('RSS 文章相关路由缺少参数时显示明确错误态', (tester) async {
    final router = GoRouter(
      initialLocation: AppRouter.rssArticleReader,
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (context, state) => const Scaffold(body: Text('首页')),
        ),
        ...getRssRoutes(),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();

    expect(find.text('RSS'), findsOneWidget);
    expect(find.text('缺少 RSS 文章阅读参数'), findsOneWidget);
  });
}

_RecordingLauncher _installLauncher(String outcome) {
  final original = UrlLauncherPlatform.instance;
  final launcher = _RecordingLauncher(outcome);
  UrlLauncherPlatform.instance = launcher;
  addTearDown(() => UrlLauncherPlatform.instance = original);
  return launcher;
}

class _RecordingLauncher extends UrlLauncherPlatform {
  _RecordingLauncher(this.outcome);

  @override
  Null get linkDelegate => null;

  final String outcome;
  final urls = <String>[];

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    expect(options.mode, PreferredLaunchMode.externalApplication);
    if (outcome == 'exception') throw PlatformException(code: 'unavailable');
    return outcome == 'success';
  }
}

Dio _dioWithResponse(Object data) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<Object>(
            data: data,
            statusCode: 200,
            requestOptions: options,
          ),
        );
      },
    ),
  );
  return dio;
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 10; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}
