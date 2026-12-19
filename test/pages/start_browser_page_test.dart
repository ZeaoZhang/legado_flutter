import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as native;
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/pages/browser/start_browser_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

const _url = 'https://browser-test.invalid/start';
const _redirect = 'https://browser-test.invalid/next';
const _source = '<html>visible page</html>';
const _refetched = '<html>refetched page</html>';

class _BrowserPlatform extends WebViewPlatform {
  late _Controller controller;
  bool returnFetchedSource = true;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _Controller(params, returnFetchedSource);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Delegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _View(params);
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();

  late PageEventCallback started;
  late PageEventCallback finished;

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {
    started = callback;
  }

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async {
    finished = callback;
  }

  @override
  Future<void> setOnProgress(ProgressCallback callback) async {}

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params, this.returnFetchedSource) : super.implementation();

  final bool returnFetchedSource;
  late _Delegate delegate;
  int reloadCount = 0;
  final List<String> scripts = [];

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> enableZoom(bool enabled) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate delegate,
  ) async {
    this.delegate = delegate as _Delegate;
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    delegate.started(params.uri.toString());
    delegate.started(_redirect);
    delegate.finished(_redirect);
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<Object> runJavaScriptReturningResult(String script) async {
    scripts.add(script);
    if (script == 'document.title') return '浏览器测试页面';
    if (script.contains('fetch(')) {
      return jsonEncode(returnFetchedSource ? _refetched : '');
    }
    return jsonEncode(_source);
  }
}

class _View extends PlatformWebViewWidget {
  _View(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _CookiePlatform extends native.InAppWebViewPlatform {
  late _CookieJar jar;

  @override
  native.PlatformCookieManager createPlatformCookieManager(
    native.PlatformCookieManagerCreationParams params,
  ) => jar = _CookieJar(params);
}

class _CookieJar extends native.PlatformCookieManager {
  _CookieJar(super.params) : super.implementation();

  final List<String> readUrls = [];
  final List<String> writtenCookies = [];
  Completer<void>? gate;

  @override
  Future<List<native.Cookie>> getCookies({
    required native.WebUri url,
    native.PlatformInAppWebViewController? iosBelow11WebViewController,
    native.PlatformInAppWebViewController? webViewController,
  }) async {
    readUrls.add(url.toString());
    await gate?.future;
    return [
      native.Cookie(
        name: 'test_session',
        value: 'local-only',
        path: '/',
        isSessionOnly: true,
      ),
    ];
  }

  @override
  Future<bool> setCookie({
    required native.WebUri url,
    required String name,
    required String value,
    String path = '/',
    String? domain,
    int? expiresDate,
    int? maxAge,
    bool? isSecure,
    bool? isHttpOnly,
    native.HTTPCookieSameSitePolicy? sameSite,
    native.PlatformInAppWebViewController? iosBelow11WebViewController,
    native.PlatformInAppWebViewController? webViewController,
  }) async {
    writtenCookies.add('$name=$value');
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _BrowserPlatform browser;
  late _CookiePlatform cookies;
  late WebViewPlatform? previousBrowser;
  late native.InAppWebViewPlatform? previousCookies;
  final ios = TargetPlatformVariant({TargetPlatform.iOS});

  setUpAll(() async {
    previousBrowser = WebViewPlatform.instance;
    previousCookies = native.InAppWebViewPlatform.instance;
    browser = _BrowserPlatform();
    cookies = _CookiePlatform();
    WebViewPlatform.instance = browser;
    native.InAppWebViewPlatform.instance = cookies;
    SharedPreferences.setMockInitialValues({'legado_cookie_store': '{}'});
    // Keep the persistence queue outside individual widget tests' fake clocks.
    await CookieManager().initialize();
    // Create the singleton against the fake platform before any page uses it.
    native.CookieManager.instance();
  });

  tearDownAll(() {
    if (previousBrowser != null) WebViewPlatform.instance = previousBrowser;
    if (previousCookies != null) {
      native.InAppWebViewPlatform.instance = previousCookies!;
    }
  });

  setUp(() {
    browser.returnFetchedSource = true;
    cookies.jar.readUrls.clear();
    cookies.jar.writtenCookies.clear();
    cookies.jar.gate = null;
  });

  Future<void> openBrowser(
    WidgetTester tester, {
    required ValueChanged<String?> onClosed,
    bool awaitResult = true,
    bool refetch = true,
    double width = 430,
    double scale = 1,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: CupertinoPageScaffold(
          child: Center(
            child: Builder(
              builder: (context) => CupertinoButton(
                onPressed: () async {
                  final result = await Navigator.of(context).push<String>(
                    CupertinoPageRoute<String>(
                      builder: (_) => StartBrowserPage(
                        url: _url,
                        awaitResult: awaitResult,
                        refetchAfterSuccess: refetch,
                      ),
                    ),
                  );
                  onClosed(result);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  Finder action(String label) => find.bySemanticsLabel(label);

  Future<void> settleFinish(WidgetTester tester) async {
    // SharedPreferences and the cookie queue also complete outside FakeAsync.
    for (
      var i = 0;
      i < 10 && find.byType(StartBrowserPage).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  void expectTapTarget(WidgetTester tester, String label) {
    final node = tester.getSemantics(action(label));
    expect(node.rect.width, greaterThanOrEqualTo(44), reason: label);
    expect(node.rect.height, greaterThanOrEqualTo(44), reason: label);
  }

  testWidgets('wide toolbar has Chinese accessible 44pt actions', (
    tester,
  ) async {
    await openBrowser(tester, onClosed: (_) {});
    for (final label in ['返回', '刷新', '完成', '更多']) {
      expectTapTarget(tester, label);
    }
    expect(find.text('完成'), findsOneWidget);
    await tester.tap(action('刷新'));
    expect(browser.controller.reloadCount, 1);
    await tester.tap(action('更多'));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsNothing);
    expectTapTarget(tester, '取消');
    await tester.tap(action('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(StartBrowserPage), findsOneWidget);
  }, variant: ios);

  testWidgets('narrow large text keeps finish and moves refresh to more', (
    tester,
  ) async {
    var closed = false;
    String? result;
    await openBrowser(
      tester,
      width: 320,
      scale: 2,
      onClosed: (value) {
        closed = true;
        result = value;
      },
    );
    expect(action('刷新'), findsNothing);
    expectTapTarget(tester, '完成');
    expectTapTarget(tester, '更多');
    await tester.tap(action('更多'));
    await tester.pumpAndSettle();
    expectTapTarget(tester, '刷新');
    expectTapTarget(tester, '取消');
    await tester.tap(action('刷新'));
    await tester.pumpAndSettle();
    expect(browser.controller.reloadCount, 1);
    expect(closed, isFalse);
    await tester.tap(action('返回'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
    expect(cookies.jar.readUrls, isEmpty);
  }, variant: ios);

  Future<void> ordinaryFinish(WidgetTester tester) async {
    var closed = false;
    String? result;
    await tester.runAsync(
      () => CookieManager().saveCookieData([
        CookieData(
          name: 'test_prefill',
          value: 'local-only',
          domain: Uri.parse(_url).host,
          sessionOnly: true,
        ),
      ]),
    );
    await openBrowser(
      tester,
      awaitResult: false,
      onClosed: (value) {
        closed = true;
        result = value;
      },
    );
    expect(cookies.jar.writtenCookies, contains('test_prefill=local-only'));
    await tester.tap(action('完成'));
    await settleFinish(tester);
    expect(closed, isTrue);
    expect(result, isNull);
    expect(cookies.jar.readUrls, [_url, _redirect]);
    expect(CookieManager().getCookie(_url), 'test_session=local-only');
    expect(browser.controller.scripts, ['document.title']);
  }

  Future<void> finishWhileBusy(WidgetTester tester) async {
    cookies.jar.readUrls.clear();
    String? result;
    await openBrowser(tester, onClosed: (value) => result = value);
    final gate = Completer<void>();
    cookies.jar.gate = gate;
    await tester.tap(action('完成'));
    await tester.tap(action('完成'));
    await tester.pump();
    expect(action('正在完成'), findsOneWidget);
    expect(cookies.jar.readUrls, [_url]);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(StartBrowserPage), findsOneWidget);
    gate.complete();
    await settleFinish(tester);
    expect(result, _refetched);
    expect(cookies.jar.readUrls, [_url, _redirect]);
    expect(
      browser.controller.scripts.where((script) => script.contains('fetch(')),
      hasLength(1),
    );
    cookies.jar.gate = null;
  }

  Future<void> emptyRefetch(WidgetTester tester) async {
    browser.returnFetchedSource = false;
    String? result;
    await openBrowser(tester, onClosed: (value) => result = value);
    await tester.tap(action('完成'));
    await settleFinish(tester);
    expect(result, _source);
    expect(
      browser.controller.scripts.any((script) => script.contains('outerHTML')),
      isTrue,
    );
  }

  Future<void> directSource(WidgetTester tester) async {
    String? result;
    await openBrowser(
      tester,
      refetch: false,
      onClosed: (value) => result = value,
    );
    await tester.tap(action('完成'));
    await settleFinish(tester);
    expect(result, _source);
    expect(
      browser.controller.scripts.any((script) => script.contains('fetch(')),
      isFalse,
    );
  }

  // The real cookie store serializes writes on a single Future chain. Keep
  // successive visits on one fake clock, including redirects and cancellation.
  testWidgets('完成同步 Cookie，防重复提交，按模式返回源码或关闭', (tester) async {
    await ordinaryFinish(tester);
    await finishWhileBusy(tester);
    await emptyRefetch(tester);
    await directSource(tester);
  }, variant: ios);
}
