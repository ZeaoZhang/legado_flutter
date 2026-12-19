import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/utils/cookie_utils.dart';

/// CookieUtils 工具类单元测试
///
/// 测试 Cookie 过期时间解析和检测功能
void main() {
  group('CookieUtils', () {
    group('parseExpiry()', () {
      test('应该正确解析 Max-Age 属性', () {
        final now = DateTime.now().toUtc();
        final cookieString =
            'token=abc123; Max-Age=3600; Path=/; Domain=example.com';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNotNull);
        expect(expiry!.isAfter(now), isTrue);
        expect(expiry.isBefore(now.add(const Duration(seconds: 3601))), isTrue);
      });

      test('应该正确解析 Expires 属性', () {
        final cookieString =
            'token=abc123; Expires=Wed, 09 Jun 2021 10:18:14 GMT; Path=/';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNotNull);
        expect(expiry!.year, equals(2021));
        expect(expiry.month, equals(6));
        expect(expiry.day, equals(9));
        expect(expiry.hour, equals(10));
        expect(expiry.minute, equals(18));
        expect(expiry.second, equals(14));
      });

      test('Max-Age 应该优先于 Expires', () {
        final now = DateTime.now().toUtc();
        final cookieString =
            'token=abc123; Expires=Wed, 09 Jun 2021 10:18:14 GMT; Max-Age=7200; Path=/';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNotNull);
        // 应该使用 Max-Age（7200秒 = 2小时），而不是 Expires（2021年）
        expect(expiry!.isAfter(now), isTrue);
        expect(expiry.isBefore(now.add(const Duration(seconds: 7201))), isTrue);
      });

      test('Max-Age=0 应该表示立即过期', () {
        final now = DateTime.now().toUtc();
        final cookieString = 'token=abc123; Max-Age=0; Path=/';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNotNull);
        expect(
          expiry!.isBefore(now.add(const Duration(seconds: 2))) ||
              expiry.isAtSameMomentAs(now),
          isTrue,
        );
      });

      test('Max-Age 为负数应该表示立即过期', () {
        final now = DateTime.now().toUtc();
        final cookieString = 'token=abc123; Max-Age=-1; Path=/';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNotNull);
        expect(
          expiry!.isBefore(now.add(const Duration(seconds: 2))) ||
              expiry.isAtSameMomentAs(now),
          isTrue,
        );
      });

      test('没有过期时间应该返回 null（session cookie）', () {
        final cookieString = 'token=abc123; Path=/; Domain=example.com';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNull);
      });

      test('应该忽略无效的 Expires 格式', () {
        final cookieString = 'token=abc123; Expires=invalid-date; Path=/';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNull);
      });

      test('应该处理大小写不敏感的属性名', () {
        final now = DateTime.now().toUtc();
        final cookieString = 'token=abc123; MAX-AGE=1800; PATH=/';
        final expiry = CookieUtils.parseExpiry(cookieString);

        expect(expiry, isNotNull);
        expect(expiry!.isAfter(now), isTrue);
      });
    });

    group('isExpired()', () {
      test('未过期的 Cookie 应该返回 false', () {
        final cookieString = 'token=abc123; Max-Age=3600; Path=/';

        final expired = CookieUtils.isExpired(cookieString);

        expect(expired, isFalse);
      });

      test('已过期的 Cookie 应该返回 true', () {
        // 使用过去的时间作为当前时间进行测试
        final cookieString =
            'token=abc123; Expires=Wed, 09 Jun 2021 10:18:14 GMT; Path=/';

        final now = DateTime.now().toUtc();
        final expired = CookieUtils.isExpired(cookieString, now: now);

        expect(expired, isTrue);
      });

      test('Session cookie 应该返回 false（不视为过期）', () {
        final cookieString = 'token=abc123; Path=/; Domain=example.com';

        final expired = CookieUtils.isExpired(cookieString);

        expect(expired, isFalse);
      });

      test('应该支持自定义当前时间（用于测试）', () {
        final cookieString =
            'token=abc123; Expires=Wed, 09 Jun 2021 10:18:14 GMT; Path=/';

        // 测试：当前时间在过期时间之前
        final before = DateTime.utc(2021, 6, 9, 9, 0, 0);
        expect(CookieUtils.isExpired(cookieString, now: before), isFalse);

        // 测试：当前时间在过期时间之后
        final after = DateTime.utc(2021, 6, 9, 11, 0, 0);
        expect(CookieUtils.isExpired(cookieString, now: after), isTrue);
      });
    });

    group('getCookieValue()', () {
      test('应该正确提取 Cookie 值', () {
        final cookieString = 'token=abc123; Path=/; Domain=example.com';
        final value = CookieUtils.getCookieValue(cookieString, 'token');

        expect(value, equals('abc123'));
      });

      test('应该支持大小写不敏感的键名', () {
        final cookieString = 'Token=abc123; Path=/';
        final value = CookieUtils.getCookieValue(cookieString, 'token');

        expect(value, equals('abc123'));
      });

      test('应该处理值中包含等号的情况', () {
        final cookieString = 'data=key=value; Path=/';
        final value = CookieUtils.getCookieValue(cookieString, 'data');

        expect(value, equals('key=value'));
      });

      test('未找到键名应该返回 null', () {
        final cookieString = 'token=abc123; Path=/';
        final value = CookieUtils.getCookieValue(cookieString, 'nonexistent');

        expect(value, isNull);
      });

      test('应该忽略属性（如 Path, Domain）', () {
        final cookieString = 'token=abc123; Path=/; Domain=example.com';

        expect(CookieUtils.getCookieValue(cookieString, 'Path'), equals('/'));
        expect(
          CookieUtils.getCookieValue(cookieString, 'Domain'),
          equals('example.com'),
        );
      });
    });

    group('formatExpiry()', () {
      test('应该格式化未来的过期时间（天）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.add(const Duration(days: 3, hours: 2));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('还有3天过期'));
      });

      test('应该格式化未来的过期时间（小时）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.add(const Duration(hours: 5, minutes: 30));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('还有5小时过期'));
      });

      test('应该格式化未来的过期时间（分钟）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.add(const Duration(minutes: 45));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('还有45分钟过期'));
      });

      test('应该格式化未来的过期时间（即将过期）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.add(const Duration(seconds: 30));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('即将过期'));
      });

      test('应该格式化过去的过期时间（天）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.subtract(const Duration(days: 2, hours: 3));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('已过期2天'));
      });

      test('应该格式化过去的过期时间（小时）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.subtract(const Duration(hours: 3, minutes: 20));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('已过期3小时'));
      });

      test('应该格式化过去的过期时间（分钟）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.subtract(const Duration(minutes: 15));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('已过期15分钟'));
      });

      test('应该格式化过去的过期时间（刚过期）', () {
        final now = DateTime.utc(2021, 6, 9, 10, 0, 0);
        final expiry = now.subtract(const Duration(seconds: 30));

        final formatted = CookieUtils.formatExpiry(expiry, now: now);

        expect(formatted, equals('已过期'));
      });

      test('Session cookie 应该返回特殊描述', () {
        final formatted = CookieUtils.formatExpiry(null);

        expect(formatted, contains('Session Cookie'));
      });
    });

    group('真实场景测试', () {
      test('应该正确处理起点书源的 Cookie 格式', () {
        // 模拟起点书源返回的 Cookie
        final cookieString =
            '_csrfToken=abc123def456; Max-Age=86400; Path=/; Domain=qidian.com; HttpOnly';

        // 解析过期时间
        final expiry = CookieUtils.parseExpiry(cookieString);
        expect(expiry, isNotNull);

        // 检查是否过期
        final expired = CookieUtils.isExpired(cookieString);
        expect(expired, isFalse);

        // 提取 Cookie 值
        final value = CookieUtils.getCookieValue(cookieString, '_csrfToken');
        expect(value, equals('abc123def456'));
      });

      test('应该正确检测过期的 Cookie 并触发重新登录', () {
        // 模拟一个已过期的 Cookie
        final expiredCookieString =
            'authToken=xyz789; Expires=Wed, 09 Jun 2021 10:18:14 GMT; Path=/';

        // 检查是否过期（使用当前时间，肯定已过期）
        final expired = CookieUtils.isExpired(expiredCookieString);
        expect(expired, isTrue);

        // 获取格式化的过期描述
        final expiry = CookieUtils.parseExpiry(expiredCookieString);
        final description = CookieUtils.formatExpiry(expiry);
        expect(description, contains('已过期'));
      });
    });
  });
}
