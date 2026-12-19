import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/source/login/source_login_page.dart';

void main() {
  group('resolveLoginUrl', () {
    test('直接返回有效的 HTTP URL', () {
      expect(
        resolveLoginUrl('https://fanqienovel.com/', null),
        equals('https://fanqienovel.com/'),
      );
      expect(
        resolveLoginUrl('http://www.example.com/', null),
        equals('http://www.example.com/'),
      );
    });

    test('从 JS 代码中提取 java.startBrowserAwait URL', () {
      const jsCode = '''
// 登录及登录检查
function login_(openBrowser, checkMode) {
    if (openBrowser) {
        try {
            java.startBrowserAwait("https://fanqienovel.com/", "登录")
        } catch (e) {
            java.toast(e)
        }
    }
}
''';
      expect(resolveLoginUrl(jsCode, null), equals('https://fanqienovel.com/'));
    });

    test('从 JS 代码中提取 startBrowserAwait URL（无 java. 前缀）', () {
      const jsCode = '''
function login() {
    startBrowserAwait("https://example.com/login", "Login")
}
''';
      expect(
        resolveLoginUrl(jsCode, null),
        equals('https://example.com/login'),
      );
    });

    test('从 JS 代码中提取 java.startBrowser URL', () {
      const jsCode = '''
function login() {
    java.startBrowser("https://test.com/auth", "验证")
}
''';
      expect(resolveLoginUrl(jsCode, null), equals('https://test.com/auth'));
    });

    test('无法提取时使用 baseUrl 作为兜底', () {
      const jsCode = '''
// 一些没有 startBrowserAwait 的 JS 代码
function test() {
    console.log("hello");
}
''';
      expect(
        resolveLoginUrl(jsCode, 'https://m.qidian.com/#'),
        equals('https://m.qidian.com'),
      );
    });

    test('处理相对路径 loginUrl（以 / 开头）', () {
      // loginUrl 是以 / 开头的绝对路径时，拼接 baseUrl 的 scheme 和 host
      expect(
        resolveLoginUrl('/login', 'https://example.com/page'),
        equals('https://example.com/login'),
      );
    });

    test('无法解析时返回原始值', () {
      const invalidJs = '''
// 没有有效 URL 的 JS 代码
function test() {}
''';
      // 没有 baseUrl 时，返回原始值
      expect(resolveLoginUrl(invalidJs, null), equals(invalidJs.trim()));
    });

    test('处理带单引号的 URL', () {
      const jsCode =
          "java.startBrowserAwait('https://single-quote.com/', 'title')";
      expect(
        resolveLoginUrl(jsCode, null),
        equals('https://single-quote.com/'),
      );
    });

    test('优先提取 login 函数中的登录地址而不是 logout 地址', () {
      const jsCode = '''
function login() {
  let resp = java.startBrowserAwait(`https://accounts.pixiv.net/login, {"headers": {"User-Agent": "UA"}}`, '登录账号', false)
}

function logout() {
  java.startBrowser("https://www.pixiv.net/logout.php", "退出账号")
}
''';
      expect(
        resolveLoginUrl(jsCode, 'https://www.pixiv.net/novel'),
        equals('https://accounts.pixiv.net/login'),
      );
    });

    test('在只有 loginUrl 时可从 JS startBrowser 提取非 logout 地址', () {
      const jsCode = '''
java.startBrowser("https://example.com/logout", "退出")
java.startBrowser("https://example.com/login", "登录")
''';
      expect(
        resolveLoginUrl(jsCode, null),
        equals('https://example.com/login'),
      );
    });
  });
}
