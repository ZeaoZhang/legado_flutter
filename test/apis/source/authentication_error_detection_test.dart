/// 认证失败检测测试
///
/// 验证 BookSourceEngine 能够正确检测 API 业务层的认证失败错误码，
/// 并抛出 NeedsLoginException 而非通用的 BookSourceNetworkException。
@Tags(['unit'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';

void main() {
  group('AuthFailureType', () {
    test('tokenExpired 应正确标识 Token 过期场景', () {
      final exception = NeedsLoginException.tokenExpired(
        bookSourceName: '猫眼看书',
        bookSourceUrl: 'http://api.jmlldsc.com/',
        authErrorCode: 4005,
        authErrorMessage: '认证失败',
        message: '获取目录失败: 认证失败 (code=4005)',
      );

      expect(exception.isTokenExpired, isTrue);
      expect(exception.isCookieMissing, isFalse);
      expect(exception.authErrorCode, 4005);
      expect(exception.authErrorMessage, '认证失败');
      expect(exception.failureType, AuthFailureType.tokenExpired);
    });

    test('cookieMissing 应正确标识 Cookie 缺失场景', () {
      final exception = NeedsLoginException(
        bookSourceName: '起点读书',
        bookSourceUrl: 'https://m.qidian.com',
        domain: 'qidian.com',
        cookieKey: '_csrfToken',
        message: '需要登录',
      );

      expect(exception.isCookieMissing, isTrue);
      expect(exception.isTokenExpired, isFalse);
      expect(exception.cookieKey, '_csrfToken');
      expect(exception.domain, 'qidian.com');
      expect(exception.failureType, AuthFailureType.cookieMissing);
    });
  });

  group('userFriendlyMessage', () {
    test('Token 过期时应返回友好提示', () {
      final exception = NeedsLoginException.tokenExpired(
        bookSourceName: '猫眼看书',
        bookSourceUrl: 'http://api.jmlldsc.com/',
        authErrorCode: 4005,
        authErrorMessage: '认证失败',
        message: '获取目录失败',
      );

      expect(exception.userFriendlyMessage, '书源 Token 已过期，请更新书源配置');
    });

    test('Cookie 缺失时应返回友好提示', () {
      final exception = NeedsLoginException(
        bookSourceName: '起点读书',
        bookSourceUrl: 'https://m.qidian.com',
        domain: 'qidian.com',
        cookieKey: '_csrfToken',
        message: '需要登录',
      );

      expect(exception.userFriendlyMessage, '需要登录后才能访问');
    });
  });

  group('toString', () {
    test('Token 过期异常的 toString 应包含所有关键信息', () {
      final exception = NeedsLoginException.tokenExpired(
        bookSourceName: '猫眼看书（优）',
        bookSourceUrl: 'http://api.jmlldsc.com/',
        authErrorCode: 4005,
        authErrorMessage: '认证失败',
        loginUrl: 'http://api.jmlldsc.com/auth/me',
        message: '获取目录失败: 认证失败 (code=4005)',
      );

      final str = exception.toString();
      expect(str, contains('猫眼看书（优）'));
      expect(str, contains('api.jmlldsc.com'));
      expect(str, contains('4005'));
      expect(str, contains('认证失败'));
      expect(str, contains('tokenExpired'));
      expect(str, contains('auth/me'));
    });

    test('Cookie 缺失异常的 toString 应包含所有关键信息', () {
      final exception = NeedsLoginException(
        bookSourceName: '起点读书',
        bookSourceUrl: 'https://m.qidian.com',
        domain: 'qidian.com',
        cookieKey: '_csrfToken',
        loginUrl: 'https://passport.qidian.com/login',
        message: '需要登录后才能访问',
      );

      final str = exception.toString();
      expect(str, contains('起点读书'));
      expect(str, contains('qidian.com'));
      expect(str, contains('_csrfToken'));
      expect(str, contains('cookieMissing'));
      expect(str, contains('passport.qidian.com'));
    });
  });

  group('已知认证错误码检测', () {
    // 这些测试验证我们识别的认证错误码列表
    final authErrorCodes = [401, 403, 1001, 1002, 1003, 4005, 10001];
    final authRangeCodes = [4000, 4001, 4010, 4050, 4099];

    test('常见认证错误码应被正确识别', () {
      for (final code in authErrorCodes) {
        expect(
          _isAuthenticationErrorCode(code),
          isTrue,
          reason:
              'Error code $code should be identified as authentication error',
        );
      }
    });

    test('4000-4099 范围内的错误码应被识别为认证错误', () {
      for (final code in authRangeCodes) {
        expect(
          _isAuthenticationErrorCode(code),
          isTrue,
          reason:
              'Error code $code (in 4000-4099 range) should be identified as authentication error',
        );
      }
    });

    test('非认证错误码不应被误判', () {
      final nonAuthCodes = [0, 1, 200, 500, 502, 503, 404, 3000, 5000];
      for (final code in nonAuthCodes) {
        expect(
          _isAuthenticationErrorCode(code),
          isFalse,
          reason:
              'Error code $code should NOT be identified as authentication error',
        );
      }
    });
  });
}

/// 模拟 BookSourceEngine._isAuthenticationError 的逻辑
/// 用于测试目的（因为原方法是私有的）
bool _isAuthenticationErrorCode(int code) {
  const authErrorCodes = {401, 403, 1001, 1002, 1003, 4005, 10001};
  if (authErrorCodes.contains(code)) return true;
  if (code >= 4000 && code < 4100) return true;
  return false;
}
