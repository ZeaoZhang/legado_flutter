import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/source_login_policy.dart';
import 'package:legado_ios/services/javascript/start_browser_service.dart';
import 'package:legado_ios/services/web/webview_factory.dart';

class _RecordingBrowser extends StartBrowserService {
  _RecordingBrowser() : super(webViewService: WebViewFactory.instance);
  int opens = 0;
  @override
  Future<void> open({
    required String url,
    String title = '',
    bool allowInteractiveLogin = true,
  }) async {
    opens++;
  }

  @override
  Future<String> openAndAwait({
    required String url,
    String title = '',
    bool refetchAfterSuccess = true,
    bool allowInteractiveLogin = true,
  }) async {
    opens++;
    return '<html>登录完成</html>';
  }
}

void main() {
  test('普通规则的两个浏览器接口都禁止可见导航并产生认证信号', () async {
    final browser = _RecordingBrowser();
    final bridge = JsBridge(startBrowserService: browser);
    await bridge.handleCall('startBrowser', ['https://login.policy.test/']);
    await bridge.handleCall('startBrowserAwait', [
      'https://login.policy.test/',
    ]);
    expect(browser.opens, 0);
    expect(bridge.blockedLoginRequest, isA<NeedsLoginException>());
    bridge.allowInteractiveLogin = true;
    await bridge.handleCall('startBrowserAwait', [
      'https://login.policy.test/',
    ]);
    expect(browser.opens, 1);
  });

  test('串行 JS 队列捕获各自场景，手动登录不污染随后搜索', () async {
    final browser = _RecordingBrowser();
    final engine = JsEngine.create(
      jsBridge: JsBridge(startBrowserService: browser),
    );
    final interactive = SourceLoginPolicy.interactive(
      () => engine.evaluateWithContext(
        'java.startBrowser("https://login.policy.test/"); 1;',
      ),
    );
    final search = engine.evaluateWithContext(
      'java.startBrowserAwait("https://login.policy.test/"); 2;',
    );
    await expectLater(search, throwsA(isA<NeedsLoginException>()));
    await interactive;
    expect(browser.opens, 1);
    expect(SourceLoginPolicy.allowInteractive, isFalse);
    engine.dispose();
  });

  test('脚本在被拒绝的浏览器调用后抛错，仍保留可供换源识别的登录信号', () async {
    final browser = _RecordingBrowser();
    final engine = JsEngine.create(
      jsBridge: JsBridge(startBrowserService: browser),
    );
    await expectLater(
      engine.evaluateWithContext(
        'java.startBrowser("https://login.policy.test/"); throw new Error("abort");',
      ),
      throwsA(isA<NeedsLoginException>()),
    );
    expect(browser.opens, 0);
    engine.dispose();
  });

  test('服务层拒绝后台浏览器请求时不等待导航器', () async {
    final service = StartBrowserService(
      webViewService: WebViewFactory.instance,
    );
    await service.open(
      url: 'https://login.policy.test/',
      allowInteractiveLogin: false,
    );
    expect(
      await service.openAndAwait(
        url: 'https://login.policy.test/',
        allowInteractiveLogin: false,
      ),
      '',
    );
  });
}
