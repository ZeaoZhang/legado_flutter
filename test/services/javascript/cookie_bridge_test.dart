@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

/// JS Cookie Bridge 回归测试
///
/// 目标：
/// - `cookie.getKey()` 必须存在，且能同步返回字符串（避免 JavaScriptCore 下拿到 undefined）
/// - `cookie.setCookie()` 后同一段脚本内能立即读取到对应 key（对齐 Android 书源常见写法）
/// - `cookie.removeCookie()` 能清理域名下的 cookie
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JavaScript Cookie Bridge', () {
    late JsEngine jsEngine;

    setUp(() async {
      jsEngine = JsEngine.create();
      await jsEngine.initialize();
    });

    tearDown(() {
      jsEngine.dispose();
    });

    test('cookie.setCookie 后 cookie.getKey 同步可读', () async {
      const domain = 'cookie.test';
      final script =
          '''
        cookie.removeCookie("$domain");
        cookie.setCookie("$domain", "sessionid=abc123; foo=bar");
        cookie.getKey("$domain", "sessionid");
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(result, equals('abc123'));
    });

    test('cookie.removeCookie 会清理 key', () async {
      const domain = 'cookie.test2';
      final script =
          '''
        cookie.setCookie("$domain", "sessionid=xyz");
        cookie.removeCookie("$domain");
        cookie.getKey("$domain", "sessionid");
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(result, equals(''));
    });
  });
}
