import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';

/// NeedsLoginException 异常类单元测试
///
/// 测试 NeedsLoginException 的创建和属性
void main() {
  group('NeedsLoginException', () {
    group('构造函数', () {
      test('应该正确创建异常（带所有参数）', () {
        final exception = NeedsLoginException(
          bookSourceName: '起点限免（优+）',
          bookSourceUrl: 'https://m.qidian.com',
          domain: 'qidian.com',
          cookieKey: '_csrfToken',
          loginUrl: 'https://www.qidian.com/login',
          message: 'Cookie "_csrfToken" is required for qidian.com',
        );

        expect(exception.bookSourceName, equals('起点限免（优+）'));
        expect(exception.bookSourceUrl, equals('https://m.qidian.com'));
        expect(exception.domain, equals('qidian.com'));
        expect(exception.cookieKey, equals('_csrfToken'));
        expect(exception.loginUrl, equals('https://www.qidian.com/login'));
        expect(
          exception.message,
          equals('Cookie "_csrfToken" is required for qidian.com'),
        );
      });

      test('应该支持可选的 loginUrl', () {
        final exception = NeedsLoginException(
          bookSourceName: '测试书源',
          bookSourceUrl: 'https://test.com',
          domain: 'test.com',
          cookieKey: 'authToken',
          message: 'Cookie required',
        );

        expect(exception.bookSourceName, equals('测试书源'));
        expect(exception.bookSourceUrl, equals('https://test.com'));
        expect(exception.domain, equals('test.com'));
        expect(exception.cookieKey, equals('authToken'));
        expect(exception.loginUrl, isNull);
        expect(exception.message, equals('Cookie required'));
      });
    });

    group('异常捕获', () {
      test('应该能够被正确捕获', () {
        void throwException() {
          throw NeedsLoginException(
            bookSourceName: '测试书源',
            bookSourceUrl: 'https://test.com',
            domain: 'test.com',
            cookieKey: 'token',
            message: 'Test exception',
          );
        }

        expect(throwException, throwsA(isA<NeedsLoginException>()));
      });

      test('应该能够访问异常属性', () {
        try {
          throw NeedsLoginException(
            bookSourceName: '起点中文网',
            bookSourceUrl: 'https://www.qidian.com',
            domain: 'qidian.com',
            cookieKey: '_csrfToken',
            loginUrl: 'https://passport.qidian.com',
            message: 'Login required',
          );
        } on NeedsLoginException catch (e) {
          expect(e.bookSourceName, equals('起点中文网'));
          expect(e.domain, equals('qidian.com'));
          expect(e.cookieKey, equals('_csrfToken'));
          expect(e.loginUrl, isNotNull);
          expect(e.message, equals('Login required'));
        }
      });
    });

    group('异常信息', () {
      test('message 应该包含关键信息', () {
        final exception = NeedsLoginException(
          bookSourceName: '起点中文网',
          bookSourceUrl: 'https://www.qidian.com',
          domain: 'qidian.com',
          cookieKey: '_csrfToken',
          message: 'Cookie "_csrfToken" is required for qidian.com',
        );

        expect(exception.message, contains('_csrfToken'));
        expect(exception.message, contains('qidian.com'));
      });

      test('toString() 应该返回有意义的字符串', () {
        final exception = NeedsLoginException(
          bookSourceName: '测试书源',
          bookSourceUrl: 'https://test.com',
          domain: 'test.com',
          cookieKey: 'authToken',
          message: 'Authentication required',
        );

        final stringRepresentation = exception.toString();
        expect(stringRepresentation, contains('NeedsLoginException'));
      });
    });

    group('实际使用场景', () {
      test('应该能够在异常处理流程中使用', () {
        Future<void> simulateApiCall() async {
          // 模拟检测到需要登录
          throw NeedsLoginException(
            bookSourceName: '起点限免',
            bookSourceUrl: 'https://m.qidian.com',
            domain: 'qidian.com',
            cookieKey: '_csrfToken',
            loginUrl: 'https://www.qidian.com',
            message: 'Cookie missing, login required',
          );
        }

        expect(
          simulateApiCall,
          throwsA(
            predicate(
              (e) =>
                  e is NeedsLoginException &&
                  e.domain == 'qidian.com' &&
                  e.cookieKey == '_csrfToken',
            ),
          ),
        );
      });

      test('应该提供完整的登录上下文', () {
        final exception = NeedsLoginException(
          bookSourceName: '起点中文网',
          bookSourceUrl: 'https://www.qidian.com',
          domain: 'qidian.com',
          cookieKey: '_csrfToken',
          loginUrl: 'https://passport.qidian.com/login',
          message: 'CSRF token required',
        );

        // 验证异常提供了所有需要的登录上下文
        expect(exception.bookSourceName, isNotNull);
        expect(exception.bookSourceUrl, isNotNull);
        expect(exception.domain, isNotNull);
        expect(exception.cookieKey, isNotNull);
        expect(exception.loginUrl, isNotNull);

        // 这些信息应该足够让 UI 层显示登录对话框
        final loginContext = {
          'source': exception.bookSourceName,
          'domain': exception.domain,
          'cookie': exception.cookieKey,
          'loginUrl': exception.loginUrl ?? 'https://www.${exception.domain}',
        };

        expect(loginContext['source'], isNotNull);
        expect(loginContext['domain'], isNotNull);
        expect(loginContext['cookie'], isNotNull);
        expect(loginContext['loginUrl'], isNotNull);
      });
    });
  });
}
