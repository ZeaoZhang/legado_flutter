import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';

void main() {
  test('classifies Cloudflare challenge failures as anti-bot', () {
    expect(
      RssRefreshService.classifyRssRefreshFailureForTesting(
        Exception('WebView 返回反爬验证页面(cloudflareChallenge)'),
      ),
      '站点反爬验证未通过，请在源登录/浏览器中完成验证后重试',
    );
  });

  test('classifies redirect failures as transport failures', () {
    expect(
      RssRefreshService.classifyRssRefreshFailureForTesting(
        Exception('RedirectException: Redirect limit exceeded'),
      ),
      '网络连接或 TLS/重定向失败，请检查源站可达性或代理设置',
    );
  });

  test('classifies handshake failures as transport failures', () {
    expect(
      RssRefreshService.classifyRssRefreshFailureForTesting(
        Exception('HandshakeException: Connection terminated during handshake'),
      ),
      '网络连接或 TLS/重定向失败，请检查源站可达性或代理设置',
    );
  });

  test('classifies unknown failures as generic refresh failures', () {
    expect(
      RssRefreshService.classifyRssRefreshFailureForTesting(Exception('other')),
      '刷新失败，请检查源规则或网络',
    );
  });
}
