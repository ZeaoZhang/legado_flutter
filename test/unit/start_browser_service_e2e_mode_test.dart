import 'dart:async';
import 'package:dio/dio.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_security_config.dart';
import 'package:legado_ios/services/javascript/start_browser_service.dart';
import 'package:legado_ios/services/web/headless_webview_service.dart';
import 'package:legado_ios/services/web/webview_service.dart';

const bool _isE2eMode = bool.fromEnvironment(
  'LEGADO_E2E_MODE',
  defaultValue: false,
);

class _FakeWebViewService implements WebViewService {
  final List<String> requestedUrls = <String>[];

  @override
  Future<String?> getSource({
    String? html,
    String? url,
    String? js,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    String? chapterContentRule,
    CancelToken? cancelToken,
  }) async {
    if (url != null) {
      requestedUrls.add(url);
    }
    return '<html>$url</html>';
  }

  @override
  Future<void> dispose() async {}

  @override
  void clearCache() {}

  @override
  void clearExpiredCache() {}

  @override
  Future<String?> executeJs({
    String? html,
    String? url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  }) async => '';

  @override
  Future<Object?> evaluateJavaScript({
    required String url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  }) async => null;

  @override
  Map<String, dynamic> getCacheStats() => <String, dynamic>{};

  @override
  Future<List<String>> getLoadedResources({
    required String url,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = const Duration(seconds: 1),
  }) async => <String>[];

  @override
  Future<String?> getOverrideUrl({
    String? html,
    String? url,
    String? js,
    required String overrideUrlRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async => null;

  @override
  Future<SourceResult?> getSourcePooled({
    String? html,
    String? url,
    String? js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
  }) async => null;

  @override
  bool isPlatformAvailable() => true;

  @override
  String? get lastExtractedCookies => null;

  @override
  RedirectInfo? get lastRedirectInfo => null;

  @override
  JsSecurityConfig get securityConfig => const JsSecurityConfig();

  @override
  void updateSecurityConfig(JsSecurityConfig config) {}
}

void main() {
  if (!_isE2eMode) {
    return;
  }

  test(
    'open uses hidden webview in E2E mode instead of visible browser',
    () async {
      final _FakeWebViewService webViewService = _FakeWebViewService();
      final StartBrowserService service = StartBrowserService(
        webViewService: webViewService,
      );

      await service.open(url: 'https://example.com');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(webViewService.requestedUrls, <String>['https://example.com']);
    },
  );

  test('openAndAwait uses hidden webview in E2E mode', () async {
    final _FakeWebViewService webViewService = _FakeWebViewService();
    final StartBrowserService service = StartBrowserService(
      webViewService: webViewService,
    );

    final String html = await service.openAndAwait(url: 'https://example.com');

    expect(html, contains('https://example.com'));
    expect(webViewService.requestedUrls, <String>['https://example.com']);
  });
}
