import 'dart:async';

import 'package:legado_ios/pages/login/universal_login_page.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/login/source_login_page.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/source_login_policy.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';
import 'package:sqflite/sqflite.dart';

class _LoginRouteObserver extends NavigatorObserver {
  final firstPop = Completer<Route<dynamic>>();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!firstPop.isCompleted) firstPop.complete(route);
    super.didPop(route, previousRoute);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    await JsEngine.resetInstance();
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE caches (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL,
            create_time INTEGER NOT NULL DEFAULT 0,
            deadline INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE cookies (
            url TEXT PRIMARY KEY,
            cookie TEXT NOT NULL DEFAULT '',
            updated_at INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await JsEngine.resetInstance();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  testWidgets('点击自定义登录按钮直接完成并接受未变化的登录头', (tester) async {
    const sourceUrl = 'https://legacy.credentials.test/';
    const header = '{"Authorization":"Bearer same"}';
    await tester.runAsync(
      () => CacheRepository().setLoginHeader(sourceUrl, header),
    );
    SourceLoginResult? result;
    final source = BookSource(
      bookSourceUrl: sourceUrl,
      bookSourceName: '脚本源',
      loginUi: '[{"name":"登　录","type":"button","action":"Login()"}]',
      loginUrl: "function Login(){ source.putLoginHeader('$header'); }",
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<SourceLoginResult>(
                  MaterialPageRoute(
                    builder: (_) => SourceLoginPage(
                      loginUrl: source.loginUrl!,
                      baseUrl: sourceUrl,
                      source: source,
                    ),
                  ),
                );
              },
              child: const Text('打开脚本登录'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开脚本登录'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('登　录'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.hasLoginHeader, isTrue);
    expect(result!.attempt?.sourceUrl, sourceUrl);
    expect(
      await tester.runAsync(() => CacheRepository().getLoginHeader(sourceUrl)),
      header,
    );
    expect(find.byType(SourceLoginPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首次自定义登录header写入可采集并返回原生结果', (tester) async {
    const sourceUrl = 'https://legacy-first-write.credentials.test/';
    const header = '{"Authorization":"Bearer token"}';
    final source = BookSource(
      bookSourceUrl: sourceUrl,
      bookSourceName: '首次写入源',
      loginUi: '[{"name":"登录","type":"button","action":"Login()"}]',
      loginUrl: "function Login(){source.putLoginHeader('$header');}",
    );
    SourceLoginResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<SourceLoginResult>(
                  MaterialPageRoute(
                    builder: (_) => SourceLoginPage(
                      loginUrl: source.loginUrl!,
                      baseUrl: sourceUrl,
                      source: source,
                    ),
                  ),
                );
              },
              child: const Text('打开首次写入登录'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开首次写入登录'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('登录'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.hasLoginHeader, isTrue);
    expect(
      await tester.runAsync(() => CacheRepository().getLoginHeader(sourceUrl)),
      header,
    );
  });

  test(
    'singleton engine executes legacy login prelude and header write',
    () async {
      const sourceUrl = 'https://legacy-singleton.credentials.test/';
      const header = '{"Authorization":"Bearer token"}';
      final source = BookSource(
        bookSourceUrl: sourceUrl,
        bookSourceName: '通用源',
        loginUi: '[{"name":"登录","type":"button","action":"Login()"}]',
        loginUrl:
            "function Login(){source.putLoginHeader('$header'); return 'done';}",
      );
      final context = <String, dynamic>{
        'source': Map<String, dynamic>.from(source.toJson()),
        'baseUrl': sourceUrl,
        'result': <String, String>{},
      };

      final value = await SourceLoginPolicy.interactive(
        () => JsEngine.instance.evaluateWithContext(
          '''
var result = {};
if (typeof source !== 'undefined' && source && typeof source.putLoginInfo === 'function') {
  source.putLoginInfo(JSON.stringify(result));
}
${source.loginUrl}
Login();
''',
          context: context,
          isolate: false,
        ),
      ).timeout(const Duration(seconds: 3));
      expect(value, 'done');

      await JsBridge.flushLoginHeaderWrites(
        sourceUrl,
      ).timeout(const Duration(seconds: 3));
      expect(await CacheRepository().getLoginHeader(sourceUrl), header);
    },
  );

  testWidgets('direct page header persistence callback returns bool', (
    tester,
  ) async {
    const sourceUrl = 'https://direct-callback.credentials.test/';
    const header = '{"Authorization":"Bearer token"}';
    final source = BookSource(
      bookSourceUrl: sourceUrl,
      bookSourceName: '直接回调源',
      loginUi: '[{"name":"登录","type":"button","action":"Login()"}]',
      loginUrl: "function Login(){source.putLoginHeader('$header');}",
    );
    bool? result;
    var saved = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => SourceLoginPage(
                      loginUrl: source.loginUrl!,
                      baseUrl: sourceUrl,
                      source: source,
                      onLoginCompleted: (loginContext, loginResult) async {
                        saved = await SourceLoginFlowHelper.persistLoginResult(
                          loginResult,
                          sourceUrl: sourceUrl,
                        );
                        if (loginContext.mounted && saved) {
                          Navigator.of(loginContext).pop(true);
                        }
                      },
                    ),
                  ),
                );
              },
              child: const Text('打开直接callback登录'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开直接callback登录'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('登录'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(saved, isTrue);
    expect(result, isTrue);
    expect(
      await tester.runAsync(() => CacheRepository().getLoginHeader(sourceUrl)),
      header,
    );
  });

  testWidgets('header-only result skips empty cookie snapshot persistence', (
    tester,
  ) async {
    const sourceUrl = 'https://header-only.credentials.test/';
    const header = '{"Authorization":"Bearer token"}';
    await tester.runAsync(
      () => CacheRepository().setLoginHeader(sourceUrl, header),
    );
    final result = SourceLoginResult(
      hasLoginHeader: true,
      attempt: JsBridge.beginLoginAttempt(sourceUrl),
    );

    final saved = await tester.runAsync(
      () => SourceLoginFlowHelper.persistLoginResult(
        result,
        sourceUrl: sourceUrl,
      ).timeout(const Duration(seconds: 3)),
    );

    expect(saved, isTrue);
    expect(
      await tester.runAsync(() => CacheRepository().getLoginHeader(sourceUrl)),
      header,
    );
    expect(
      await tester.runAsync(
        () => CacheRepository().getCacheValue('loginCookieUrls_$sourceUrl'),
      ),
      isNull,
    );
  });

  testWidgets('WebView empty snapshot is collected and clears stale cookies', (
    tester,
  ) async {
    const sourceUrl = 'https://webview-empty-capture.credentials.test/login';
    const header = '{"X-Login-State":"authenticated"}';
    final cookieManager = CookieManager();
    addTearDown(() async => cookieManager.clearAll());
    await tester.runAsync(() async {
      await cookieManager.initialize();
      await cookieManager.clearAll();
      await cookieManager.replaceCookie(sourceUrl, 'sid=stale');
      await CacheRepository().setLoginHeader(sourceUrl, header);
    });

    final source = BookSource(
      bookSourceUrl: sourceUrl,
      bookSourceName: '空快照测试源',
    );
    SourceLoginResult? collectedResult;
    var saved = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => SourceLoginPage(
                      loginUrl: sourceUrl,
                      baseUrl: sourceUrl,
                      source: source,
                      cookieReaderOverride: (_) async => const [],
                      webViewBuilderOverride:
                          ({
                            required initialUri,
                            required onPageStarted,
                            required onPageFinished,
                            required onWebResourceError,
                          }) => const SizedBox.expand(),
                      onLoginCompleted: (loginContext, loginResult) async {
                        collectedResult = loginResult;
                        saved = await SourceLoginFlowHelper.persistLoginResult(
                          loginResult,
                          sourceUrl: sourceUrl,
                        );
                        if (loginContext.mounted && saved) {
                          Navigator.of(loginContext).pop(true);
                        }
                      },
                    ),
                  ),
                );
              },
              child: const Text('打开空快照登录'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开空快照登录'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.tap(find.text('保存登录信息'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(saved, isTrue);
    expect(collectedResult?.hasLoginHeader, isTrue);
    expect(collectedResult?.attempt?.sourceUrl, sourceUrl);
    expect(collectedResult?.cookieDataByUrl[sourceUrl], isEmpty);
    expect(cookieManager.getCookie(sourceUrl), isNull);
    expect(
      await tester.runAsync(
        () => CacheRepository().getCacheValue('loginCookieUrls_$sourceUrl'),
      ),
      contains(sourceUrl),
    );
    await tester.runAsync(cookieManager.clearAll);
  });

  test('authoritative empty WebView snapshot clears stale cookie', () async {
    const sourceUrl = 'https://webview-empty.credentials.test/login';
    const header = '{"Authorization":"Bearer token"}';
    final manager = CookieManager();
    await manager.initialize();
    await manager.clearAll();
    await manager.replaceCookie(sourceUrl, 'sid=stale');
    await CacheRepository().setLoginHeader(sourceUrl, header);

    final saved = await SourceLoginFlowHelper.persistLoginResult(
      SourceLoginResult(
        hasLoginHeader: true,
        cookieDataByUrl: {sourceUrl: []},
        attempt: JsBridge.beginLoginAttempt(sourceUrl),
      ),
      sourceUrl: sourceUrl,
    ).timeout(const Duration(seconds: 3));

    expect(saved, isTrue);
    expect(manager.getCookie(sourceUrl), isNull);
    expect(
      await CacheRepository().getCacheValue('loginCookieUrls_$sourceUrl'),
      contains(sourceUrl),
    );
    await manager.clearAll();
  });

  testWidgets('通用登录的数组配置保存凭据并返回 bool，兼容现有路由', (tester) async {
    const url = 'https://universal.credentials.test/';
    final source = BookSource(
      bookSourceUrl: url,
      bookSourceName: '通用源',
      loginUi: '[{"name":"登录","type":"button","action":"Login()"}]',
      loginUrl:
          """function Login(){source.putLoginHeader('{"Authorization":"Bearer token"}');}""",
    );
    final navigationResult = Completer<bool?>();
    final observer = _LoginRouteObserver();
    Route<bool>? pushedRoute;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final route = MaterialPageRoute<bool>(
                  builder: (_) => UniversalLoginPage(bookSource: source),
                );
                pushedRoute = route;
                try {
                  navigationResult.complete(
                    await Navigator.of(context).push<bool>(route),
                  );
                } catch (error, stackTrace) {
                  navigationResult.completeError(error, stackTrace);
                }
              },
              child: const Text('打开通用登录'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开通用登录'));
    await tester.pumpAndSettle();
    // QuickJS starts an XHR polling timer that flutter_js does not cancel on
    // dispose. Initialize it outside the widget test's fake clock, like the
    // other native login flows in this suite.
    await tester.runAsync(() => JsEngine.instance.initialize());
    await tester.tap(find.widgetWithText(OutlinedButton, '登录'));
    await tester.pump();
    for (var round = 0; round < 20 && !observer.firstPop.isCompleted; round++) {
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (observer.firstPop.isCompleted) break;
      }
      if (!observer.firstPop.isCompleted) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
      }
    }
    expect(observer.firstPop.isCompleted, isTrue);
    final poppedRoute = await observer.firstPop.future;
    expect(identical(poppedRoute, pushedRoute), isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    expect(navigationResult.isCompleted, isTrue);
    expect(await navigationResult.future, isTrue);

    final engine = JsEngine.instance;
    expect(engine.runtimeActiveOperationCount, 0);
    expect(engine.runtimeQueuedOperationCount, 0);
    try {
      await tester.runAsync(() async {
        await JsBridge.flushLoginHeaderWrites(
          url,
        ).timeout(const Duration(seconds: 5));
        expect(
          await CacheRepository()
              .getLoginHeader(url)
              .timeout(const Duration(seconds: 5)),
          '{"Authorization":"Bearer token"}',
        );
      });
    } finally {
      await tester.runAsync(
        () => JsEngine.resetInstance().timeout(const Duration(seconds: 5)),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('有 loginUi 的脚本型书源应展示登录表单而不是 WebView 手动登录页', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;

    final source = BookSource(
      bookSourceUrl: 'https://m.19shuyuan.com#test',
      bookSourceName: '19书院',
      loginUi: '''
[
  {"name": "网站地址", "type": "text"},
  {"name": "用户名", "type": "text"},
  {"name": "密码", "type": "password"},
  {"name": "登录按钮", "type": "button", "action": "Login()"}
]
''',
      loginUrl: "eval(eval(java.importScript(lycurl)+'')[0].loginUrl);",
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginPage(
          loginUrl: source.loginUrl!,
          baseUrl: source.bookSourceUrl,
          source: source,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('登录 - 19书院'), findsOneWidget);
    expect(find.text('网站地址'), findsOneWidget);
    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('登录按钮'), findsOneWidget);
    expect(find.text('执行登录'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.textContaining('请在网页中手动完成登录'), findsNothing);
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
  });

  testWidgets('有 Login 动作的 loginUi 仍展示通用执行登录入口', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    debugPrint = binding.debugPrintOverride;

    final source = BookSource(
      bookSourceUrl: 'https://m.19shuyuan.com#test',
      bookSourceName: '19书院',
      loginUi: '''
[
  {"name": "用户名", "type": "text"},
  {"name": "密码", "type": "password"},
  {"name": "🔺登　录🔺", "type": "button", "action": "Login()"}
]
''',
      loginUrl: '''
function Login(){
  source.putLoginHeader('sessionid=abc123');
}
''',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginPage(
          loginUrl: source.loginUrl!,
          baseUrl: source.bookSourceUrl,
          source: source,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('🔺登　录🔺'), findsOneWidget);
    expect(find.text('执行登录'), findsOneWidget);
    expect(find.textContaining('Function login not implements'), findsNothing);
    expect(tester.takeException(), isNull);

    debugPrint = binding.debugPrintOverride;
  });
}
