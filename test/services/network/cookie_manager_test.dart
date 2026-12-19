import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';

void main() {
  group('CookieManager.limitCookieSize', () {
    late CookieManager manager;

    setUp(() {
      manager = CookieManager();
    });

    test('请求限长应优先保留认证 Cookie', () {
      final trackingCookies = List.generate(
        220,
        (i) => '_ga$i=${'x' * 24}',
      ).join('; ');
      final source =
          'sessionid=abc1234567890; cf_clearance=clear_token_123456; $trackingCookies';

      final limited = manager.limitCookieSize(
        source,
        maxSize: CookieManager.maxRequestCookieSize,
        preferAuthCookies: true,
      );

      expect(limited.length <= CookieManager.maxRequestCookieSize, isTrue);
      expect(limited.contains('sessionid=abc1234567890'), isTrue);
      expect(limited.contains('cf_clearance=clear_token_123456'), isTrue);
    });

    test('存储限长默认值应生效', () {
      final huge = List.generate(500, (i) => 'k$i=${'v' * 40}').join('; ');

      final limited = manager.limitCookieSize(huge);
      expect(limited.length <= CookieManager.maxCookieSize, isTrue);
    });
  });
}
