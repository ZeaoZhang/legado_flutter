import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cloudflare_detector.dart';

void main() {
  group('CloudflareDetector', () {
    test('识别包含多个挑战特征的 Cloudflare 页面', () {
      const html = '''
        <html>
          <title>Just a moment...</title>
          <script>window.__cf_chl_opt = { cRay: "abc" };</script>
          <p>Enable JavaScript and cookies to continue</p>
        </html>
      ''';

      expect(CloudflareDetector.isChallengePage(html, 503), isTrue);
    });

    test('单个弱特征不应误判为挑战页', () {
      const html =
          '<html><title>Just a moment</title><p>normal page</p></html>';

      expect(CloudflareDetector.isChallengePage(html, 200), isFalse);
    });

    test('识别 Turnstile 和 WAF 拦截', () {
      expect(
        CloudflareDetector.isTurnstileChallenge(
          '<div class="cf-turnstile" data-sitekey="site-key"></div>',
        ),
        isTrue,
      );
      expect(
        CloudflareDetector.isWafBlock(
          '<html><body>cloudflare error 1020</body></html>',
          403,
        ),
        isTrue,
      );
      expect(
        CloudflareDetector.isWafBlock(
          '<html><body>cloudflare error 1020</body></html>',
          503,
        ),
        isFalse,
      );
    });

    test('提取 Ray ID 并生成可读错误信息', () {
      const html = '<footer>Ray ID: 7abc123def</footer>';

      final rayId = CloudflareDetector.extractRayId(html);
      final message = CloudflareDetector.generateErrorMessage(
        url: 'https://example.com/book',
        rayId: rayId,
        includeHint: false,
      );

      expect(rayId, equals('7abc123def'));
      expect(message, contains('检测到 Cloudflare 人机验证'));
      expect(message, contains('https://example.com/book'));
      expect(message, contains('Ray ID: 7abc123def'));
      expect(message, isNot(contains('提示:')));
    });
  });
}
