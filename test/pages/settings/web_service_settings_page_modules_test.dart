import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/web_service_settings_page.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const _lanKey = 'web_server_allow_remote_access';

class _DelayedLanStore extends InMemorySharedPreferencesStore {
  _DelayedLanStore() : super.withData({'flutter.$_lanKey': true});

  final result = Completer<bool>();
  bool attempted = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.$_lanKey') {
      attempted = true;
      if (!await result.future) return false;
    }
    return super.setValue(valueType, key, value);
  }
}

class _ReadOnlyStore extends InMemorySharedPreferencesStore {
  _ReadOnlyStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

class _BrowserLauncher extends UrlLauncherPlatform {
  _BrowserLauncher(this.throws);

  @override
  Null get linkDelegate => null;

  final bool throws;
  String? destination;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    destination = url;
    expect(options.mode, PreferredLaunchMode.externalApplication);
    if (throws) throw PlatformException(code: 'unavailable');
    return false;
  }
}

class _FakeWebServiceProvider extends ChangeNotifier
    implements WebServiceProvider {
  _FakeWebServiceProvider({required bool running}) : _running = running;

  bool _running;

  @override
  bool get isRunning => _running;

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  int get port => 1122;

  @override
  List<String> get ipAddresses => const <String>['127.0.0.1'];

  @override
  String get primaryIpAddress => '127.0.0.1';

  @override
  String get fullAddress => 'http://127.0.0.1:1122';

  @override
  Future<void> initialize() async {}

  @override
  String? get serverAddress => 'http://127.0.0.1:1122';

  @override
  Future<bool> startServer({int? port}) async => true;

  @override
  Future<void> stopServer() async {
    _running = false;
    notifyListeners();
  }

  @override
  Future<bool> toggleServer({int? port}) async => !_running;

  @override
  Future<void> updatePort(int newPort) async {
    portUpdates.add(newPort);
  }

  final portUpdates = <int>[];
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required bool running,
  InMemorySharedPreferencesStore? store,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'web_service_settings':
        '{"webPort":1122,"remoteServerId":0,"keepScreenOn":false,"autoStart":false}',
  });

  if (store != null) SharedPreferencesStorePlatform.instance = store;
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<WebServiceProvider>(
          create: (_) => _FakeWebServiceProvider(running: running),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              SettingsProvider(settingsService: SettingsService(prefs)),
        ),
      ],
      child: const MaterialApp(home: WebServiceSettingsPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  Future<void> changePort(WidgetTester tester, String port) async {
    await tester.tap(find.byKey(const ValueKey('web-service-port-tile')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), port);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
  }

  testWidgets('服务未启动时显示新保存的端口', (tester) async {
    await _pumpPage(tester, running: false);
    await changePort(tester, '15861');
    final prefs = await SharedPreferences.getInstance();
    expect(
      (await SettingsService(prefs).loadWebServiceSettings()).webPort,
      15861,
    );
    expect(find.textContaining('下次启动使用 15861'), findsOneWidget);
  });

  testWidgets('写入失败保留端口编辑框和正在运行的服务', (tester) async {
    await _pumpPage(tester, running: true, store: _ReadOnlyStore());
    await changePort(tester, '15861');
    final engine =
        tester
                .element(find.byType(WebServiceSettingsPage))
                .read<WebServiceProvider>()
            as _FakeWebServiceProvider;
    expect(engine.portUpdates, isEmpty);
    expect(engine.isRunning, true);
    expect(find.textContaining('端口未保存'), findsOneWidget);
    expect(find.text('15861'), findsOneWidget);
    expect(find.textContaining('端口已更新'), findsNothing);
  });

  testWidgets('重启未切换到新端口时不宣告运行成功', (tester) async {
    await _pumpPage(tester, running: true);
    await changePort(tester, '15861');
    expect(find.textContaining('未能切换端口'), findsOneWidget);
    expect(find.textContaining('端口已更新'), findsNothing);
  });

  for (final outcome in ['success', 'false', 'exception']) {
    testWidgets('LAN disable waits for preference write: $outcome', (
      tester,
    ) async {
      final store = _DelayedLanStore();
      await _pumpPage(tester, running: true, store: store);
      final lanTile = find.text('允许局域网访问');
      await Scrollable.ensureVisible(tester.element(lanTile), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(lanTile);
      await tester.pumpAndSettle();

      expect(store.attempted, isTrue);
      expect(find.text('服务已停止'), findsOneWidget);
      expect(find.text('仅本机可访问'), findsNothing);
      final serviceSwitch = find.descendant(
        of: find.byKey(const ValueKey('web-service-enabled-switch')),
        matching: find.byType(CupertinoSwitch),
      );
      expect(tester.widget<CupertinoSwitch>(serviceSwitch).onChanged, isNull);

      if (outcome == 'exception') {
        store.result.completeError(PlatformException(code: 'write-failed'));
      } else {
        store.result.complete(outcome == 'success');
      }
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(_lanKey), outcome != 'success');
      expect(find.text('服务已停止'), findsOneWidget);
      if (outcome == 'success') {
        await prefs.reload();
        expect(prefs.getBool(_lanKey), isFalse);
        expect(find.text('仅本机可访问'), findsOneWidget);
        expect(
          tester.widget<CupertinoSwitch>(serviceSwitch).onChanged,
          isNotNull,
        );
      } else {
        expect(find.text('无法保存局域网设置，Web 服务保持停止。请重试。'), findsOneWidget);
        expect(find.text('仅本机可访问'), findsNothing);
        expect(tester.widget<CupertinoSwitch>(serviceSwitch).onChanged, isNull);
      }
    });
  }

  for (final throws in [false, true]) {
    testWidgets('browser tile reports launcher failure (throws: $throws)', (
      tester,
    ) async {
      final original = UrlLauncherPlatform.instance;
      final launcher = _BrowserLauncher(throws);
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = original);
      await _pumpPage(tester, running: true);
      final tile = find.text('浏览器地址');
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(launcher.destination, 'http://127.0.0.1:1122');
      expect(find.text('无法打开浏览器'), findsOneWidget);
    });
  }
  testWidgets('declining network sharing keeps the server local', (
    tester,
  ) async {
    await _pumpPage(tester, running: false);
    await tester.ensureVisible(find.text('允许局域网访问'));
    await tester.tap(find.text('允许局域网访问'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('仅本机可访问'), findsOneWidget);
  });

  testWidgets('shows module entry points while web service is running', (
    tester,
  ) async {
    await _pumpPage(tester, running: true);

    await tester.scrollUntilVisible(
      find.text('可访问模块'),
      240,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoSliverNavigationBar), findsOneWidget);
    expect(find.text('服务状态'), findsOneWidget);
    expect(find.text('访问地址'), findsOneWidget);
    expect(find.text('扫描二维码访问'), findsNothing);
    expect(find.text('允许局域网访问'), findsOneWidget);
    expect(find.text('可访问模块'), findsOneWidget);
    expect(find.text('书架 Web'), findsOneWidget);
    expect(find.text('阅读界面'), findsOneWidget);
    expect(find.text('书源管理'), findsOneWidget);
    expect(find.text('RSS 源管理'), findsOneWidget);
    expect(find.text('http://127.0.0.1:1122'), findsOneWidget);
    expect(find.text('http://127.0.0.1:1122/vue/'), findsOneWidget);
    expect(find.text('http://127.0.0.1:1122/vue/#/chapter'), findsOneWidget);
    expect(find.text('http://127.0.0.1:1122/vue/#/bookSource'), findsOneWidget);
    expect(find.text('http://127.0.0.1:1122/vue/#/rssSource'), findsOneWidget);
  });

  testWidgets('hides module entry points while web service is stopped', (
    tester,
  ) async {
    await _pumpPage(tester, running: false);

    expect(find.text('可访问模块'), findsNothing);
    expect(find.text('书架 Web'), findsNothing);
    expect(find.text('阅读界面'), findsNothing);
    expect(find.text('书源管理'), findsNothing);
    expect(find.text('RSS 源管理'), findsNothing);
    expect(find.text('http://127.0.0.1:1122/vue/#/bookSource'), findsNothing);
  });
}
