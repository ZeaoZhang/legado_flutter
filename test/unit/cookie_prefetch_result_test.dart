import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/cookie_prefetch_result.dart';

/// CookiePrefetchResult 数据类单元测试
///
/// 测试 CookiePrefetchResult 的工厂方法和属性
void main() {
  group('CookiePrefetchResult', () {
    group('success() 工厂方法', () {
      test('应该创建成功状态的结果', () {
        final result = CookiePrefetchResult.success();

        expect(result.success, isTrue);
        expect(result.needsLogin, isFalse);
        expect(result.domain, isNull);
        expect(result.cookieKey, isNull);
        expect(result.loginUrl, isNull);
        expect(result.reason, isNull);
      });
    });

    group('needsLogin() 工厂方法', () {
      test('应该创建需要登录状态的结果（带必需参数）', () {
        final result = CookiePrefetchResult.needsLogin(
          domain: 'example.com',
          cookieKey: 'authToken',
        );

        expect(result.success, isFalse);
        expect(result.needsLogin, isTrue);
        expect(result.domain, equals('example.com'));
        expect(result.cookieKey, equals('authToken'));
        expect(result.loginUrl, isNull);
        expect(
          result.reason,
          equals('Cookie "authToken" is required for example.com'),
        );
      });

      test('应该创建需要登录状态的结果（带可选参数）', () {
        final result = CookiePrefetchResult.needsLogin(
          domain: 'example.com',
          cookieKey: 'authToken',
          loginUrl: 'https://www.example.com/login',
          reason: 'Cookie "authToken" is missing',
        );

        expect(result.success, isFalse);
        expect(result.needsLogin, isTrue);
        expect(result.domain, equals('example.com'));
        expect(result.cookieKey, equals('authToken'));
        expect(result.loginUrl, equals('https://www.example.com/login'));
        expect(result.reason, equals('Cookie "authToken" is missing'));
      });
    });

    group('failed() 工厂方法', () {
      test('应该创建失败状态的结果', () {
        final result = CookiePrefetchResult.failed(reason: 'Network error');

        expect(result.success, isFalse);
        expect(result.needsLogin, isFalse);
        expect(result.domain, isNull);
        expect(result.cookieKey, isNull);
        expect(result.loginUrl, isNull);
        expect(result.reason, equals('Network error'));
      });
    });

    group('状态一致性', () {
      test('success 和 needsLogin 不能同时为 true', () {
        final successResult = CookiePrefetchResult.success();
        expect(successResult.success && successResult.needsLogin, isFalse);

        final needsLoginResult = CookiePrefetchResult.needsLogin(
          domain: 'test.com',
          cookieKey: 'token',
        );
        expect(
          needsLoginResult.success && needsLoginResult.needsLogin,
          isFalse,
        );

        final failedResult = CookiePrefetchResult.failed(reason: 'error');
        expect(failedResult.success && failedResult.needsLogin, isFalse);
      });

      test('needsLogin 为 true 时，domain 和 cookieKey 必须存在', () {
        final result = CookiePrefetchResult.needsLogin(
          domain: 'test.com',
          cookieKey: 'token',
        );

        expect(result.needsLogin, isTrue);
        expect(result.domain, isNotNull);
        expect(result.cookieKey, isNotNull);
      });
    });
  });
}
