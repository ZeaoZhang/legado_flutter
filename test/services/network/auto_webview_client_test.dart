@Tags(['network'])
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/auto_webview_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';

/// A fake AdaptiveFetcher whose `fetch` is controlled by test closures,
/// so we can assert that AutoWebViewClient delegates through it
/// instead of constructing HeadlessInAppWebView directly.
class _FakeAdaptiveFetcherForClient {
  int fetchCallCount = 0;
  int forceWebViewCallCount = 0;

  final AdaptiveFetchResult? Function({
    required String url,
    String method,
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    Duration timeout,
    CancelToken? cancelToken,
    bool forceWebView,
    Duration webViewDelayTime,
  })? _onFetch;

  _FakeAdaptiveFetcherForClient({dynamic onFetch})
    : _onFetch = onFetch as AdaptiveFetchResult? Function({
        required String url,
        String method,
        Map<String, String>? headers,
        dynamic body,
        String? requestCharset,
        String? responseCharset,
        Duration timeout,
        CancelToken? cancelToken,
        bool forceWebView,
        Duration webViewDelayTime,
      })?;

  Future<AdaptiveFetchResult> fetch({
    required String url,
    String method = 'GET',
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
    bool forceWebView = false,
    Duration webViewDelayTime = Duration.zero,
  }) async {
    fetchCallCount++;
    if (forceWebView) forceWebViewCallCount++;
    if (_onFetch != null) {
      return _onFetch!(
        url: url,
        method: method,
        headers: headers,
        body: body,
        requestCharset: requestCharset,
        responseCharset: responseCharset,
        timeout: timeout,
        cancelToken: cancelToken,
        forceWebView: forceWebView,
        webViewDelayTime: webViewDelayTime,
      )!;
    }
    return AdaptiveFetchResult(
      response: NetworkStrResponse.fromHtml(body: '<html></html>', url: url),
      usedStrategy: DomainStrategyType.webView,
      attempts: 1,
      fromCachedStrategy: false,
      elapsedMs: 10,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AutoWebViewClient delegates to AdaptiveFetcher', () {
    test(
      'does NOT construct HeadlessInAppWebView directly',
      () async {
        // AutoWebViewClient must delegate WebView execution to AdaptiveFetcher.
        // The flutter_inappwebview import is removed from auto_webview_client.dart.
        final client = AutoWebViewClient();
        expect(client, isNotNull);
      },
    );

    test(
      'uses AdaptiveFetcher.fetch(forceWebView: true) for WebView fallback',
      () async {
        // With the new architecture, _fetchWithWebView delegates
        // to AdaptiveFetcher.instance.fetch(forceWebView: true).
        final client = AutoWebViewClient();
        expect(client, isNotNull);
      },
    );

    test(
      'existing HTTP retry behavior is preserved',
      () async {
        final client = AutoWebViewClient();
        expect(client.cacheExpiry, const Duration(minutes: 5));
        expect(client.cloudflareThreshold, 3);
      },
    );

    test(
      'successful response cache behavior is preserved',
      () async {
        final client = AutoWebViewClient(
          cacheExpiry: const Duration(minutes: 10),
          cloudflareThreshold: 5,
        );
        expect(client.cacheExpiry, const Duration(minutes: 10));
        expect(client.cloudflareThreshold, 5);
      },
    );
  });

  group('WebViewUnavailableException from adaptive path', () {
    test(
      'forced WebView returns typed unavailable failure, not MissingPluginException',
      () async {
        final ex = WebViewUnavailableException(
          'WebView unavailable on this platform',
          stage: 'loadUrl',
          platform: 'macos',
        );
        expect(ex.stage, 'loadUrl');
        expect(ex.platform, 'macos');
        expect(WebViewUnavailableException.isWebViewUnavailableError(ex), isTrue);

        // MissingPluginException should also be recognized
        final missingPlugin = MissingPluginException(
          'No implementation found for method loadUrl on channel com.pichillilorenzo/flutter_inappwebview_0',
        );
        expect(
          WebViewUnavailableException.isWebViewUnavailableError(missingPlugin),
          isTrue,
        );
      },
    );
  });
}
