@Tags(['network', 'js'])
library;

import 'dart:async';
import 'package:dio/dio.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:legado_ios/apis/network/http_client.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_security_config.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:legado_ios/services/network/domain_failure_gate.dart';
import 'package:legado_ios/services/web/headless_webview_service.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/web/webview_service.dart';

/// Fake WebViewService that throws MissingPluginException on every call,
/// then records whether subsequent calls were attempted.
class _FakeFailingWebViewService implements WebViewService {
  int getSourceCallCount = 0;
  final String missingPluginMethod;
  final Object? error;

  _FakeFailingWebViewService({
    this.missingPluginMethod = 'loadUrl',
    this.error,
  });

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
    getSourceCallCount++;
    if (error != null) throw error!;
    throw MissingPluginException(
      'No implementation found for method $missingPluginMethod on channel com.pichillilorenzo/flutter_inappwebview_0',
    );
  }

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
  }) async {
    return null;
  }

  @override
  Future<String?> getOverrideUrl({
    String? html,
    String? url,
    String? js,
    required String overrideUrlRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    return null;
  }

  @override
  Future<List<String>> getLoadedResources({
    required String url,
    String? sourceRegex,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = const Duration(seconds: 1),
  }) async {
    return [];
  }

  @override
  Future<SourceResult?> getSourcePooled({
    String? html,
    String? url,
    String? js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
  }) async {
    return null;
  }

  @override
  String? get lastExtractedCookies => null;

  @override
  RedirectInfo? get lastRedirectInfo => null;

  @override
  JsSecurityConfig get securityConfig => JsSecurityConfig.development;

  @override
  void updateSecurityConfig(JsSecurityConfig config) {}

  @override
  void clearCache() {}

  @override
  void clearExpiredCache() {}

  @override
  Map<String, dynamic> getCacheStats() => {};

  @override
  Future<Object?> evaluateJavaScript({
    required String url,
    required String js,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 5),
    Duration delayTime = Duration.zero,
    bool trackRedirect = true,
    CancelToken? cancelToken,
  }) async {
    return null;
  }

  @override
  Future<void> dispose() async {}

  @override
  bool isPlatformAvailable() => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AdaptiveFetcher', () {
    late AdaptiveFetcher fetcher;

    setUp(() {
      fetcher = AdaptiveFetcher.instance;
      DomainStrategyCache.instance.clearAll();
    });

    tearDown(() {
      DomainStrategyCache.instance.clearAll();
      AdaptiveFetcher.instance.resetWebViewCapabilityForTesting();
    });

    test('单例模式返回相同实例', () {
      final instance1 = AdaptiveFetcher.instance;
      final instance2 = AdaptiveFetcher.instance;
      expect(identical(instance1, instance2), isTrue);
    });

    test('clearStrategyCache 清除策略缓存', () {
      fetcher.clearStrategyCache();
      final stats = fetcher.getStrategyStats();
      // stats map exists and is well-formed
      expect(stats, isA<Map<String, dynamic>>());
    });

    test('getStrategyStats 返回统计信息', () {
      final stats = fetcher.getStrategyStats();
      expect(stats, isA<Map<String, dynamic>>());
    });

    test(
      'WebView timeout and probe failures should enter domain cooldown path',
      () {
        expect(
          fetcher.shouldRecordDomainFailureForTesting(
            Exception('webview source retrieval timed out'),
          ),
          isTrue,
        );
        expect(
          fetcher.shouldRecordDomainFailureForTesting(Exception('probePage')),
          isTrue,
        );
        expect(
          fetcher.shouldRecordDomainFailureForTesting(
            Exception('some random error'),
          ),
          isFalse,
        );
      },
    );

    test(
      'recordDomainFailures defaults to true for existing callers',
      () async {
        final fakeService = _FakeFailingWebViewService(
          error: TimeoutException('webview source retrieval timed out'),
        );
        final fetcher = AdaptiveFetcher.forTesting(
          webViewService: fakeService,
          webViewInitialized: true,
        );

        for (var i = 0; i < 3; i++) {
          await expectLater(
            fetcher.fetch(
              url: 'https://cooldown.example/page-$i',
              forceWebView: true,
              timeout: const Duration(milliseconds: 1),
            ),
            throwsA(anything),
          );
        }

        await expectLater(
          fetcher.fetch(
            url: 'https://cooldown.example/page-final',
            forceWebView: true,
            timeout: const Duration(milliseconds: 1),
          ),
          throwsA(isA<DomainFailureCooldownException>()),
        );
      },
    );

    test('recordDomainFailures false does not enter domain cooldown', () async {
      final fakeService = _FakeFailingWebViewService(
        error: TimeoutException('webview source retrieval timed out'),
      );
      final fetcher = AdaptiveFetcher.forTesting(
        webViewService: fakeService,
        webViewInitialized: true,
      );

      for (var i = 0; i < 4; i++) {
        await expectLater(
          fetcher.fetch(
            url: 'https://rss-cooldown.example/page-$i',
            forceWebView: true,
            timeout: const Duration(milliseconds: 1),
            recordDomainFailures: false,
          ),
          throwsA(isNot(isA<DomainFailureCooldownException>())),
        );
      }

      expect(fakeService.getSourceCallCount, 4);
    });
  });

  test('successful HTTP does not initialize WebView', () async {
    const url = 'https://lazy-webview-http.example/book';
    final dio = Dio();
    DioAdapter(dio: dio).onGet(
      url,
      (server) => server.reply(200, '''
        <html><head><script src="https://challenges.cloudflare.com/turnstile/v0/api.js" async defer></script></head>
        <body><a href="/book/1">Book text</a></body></html>
      '''),
    );
    var initializations = 0;
    final webView = _FakeFailingWebViewService();
    final fetcher = AdaptiveFetcher.forTesting(
      webViewService: webView,
      httpClient: HttpClient(dio: dio),
      initializeWebView: () async {
        initializations++;
      },
    );

    final result = await fetcher.fetch(url: url);

    expect(result.response.body, contains('Book text'));
    expect(result.usedStrategy, DomainStrategyType.http);
    expect(initializations, 0);
    expect(webView.getSourceCallCount, 0);
  });

  test(
    'a challenge response returns a verification error without a second request',
    () async {
      const url = 'https://challenge-header.example/book';
      final dio = Dio();
      var requests = 0;
      DioAdapter(dio: dio).onGet(url, (server) {
        requests++;
        server.reply(
          403,
          '',
          headers: {
            'cf-mitigated': ['challenge'],
          },
        );
      });
      final webView = _FakeFailingWebViewService();
      final fetcher = AdaptiveFetcher.forTesting(
        webViewService: webView,
        httpClient: HttpClient(dio: dio),
        initializeWebView: () async => fail('Challenge initialized WebView'),
      );

      final result = await fetcher.fetch(url: url);

      expect(result.response.isSuccess, isFalse);
      expect(result.response.statusCode, 403);
      expect(result.response.antiBotError, contains('Cloudflare'));
      expect(requests, 1);
      expect(webView.getSourceCallCount, 0);
      expect(
        DomainStrategyCache.instance.getStrategy(url),
        DomainStrategyType.http,
      );
    },
  );

  test('explicit WebView requests initialize the runtime on demand', () async {
    final webView = _FakeFailingWebViewService();
    final events = <String>[];
    final fetcher = AdaptiveFetcher.forTesting(
      webViewService: webView,
      initializeWebView: () async {
        expect(webView.getSourceCallCount, 0);
        events.add('initialize');
      },
    );

    await expectLater(
      fetcher.fetch(
        url: 'https://lazy-webview-forced.example/',
        forceWebView: true,
      ),
      throwsA(isA<WebViewUnavailableException>()),
    );
    expect(events, ['initialize']);
    expect(webView.getSourceCallCount, 1);
  });

  test('an eligible HTTP response initializes the WebView fallback', () async {
    const url = 'https://lazy-webview-fallback.example/book';
    final dio = Dio();
    final events = <String>[];
    DioAdapter(dio: dio).onGet(url, (server) {
      events.add('http');
      server.reply(200, '''
        <html><body><form action="/login"><input type="password"></form>
        <p>请登录后访问</p></body></html>
      ''');
    });
    final webView = _FakeFailingWebViewService();
    final fetcher = AdaptiveFetcher.forTesting(
      webViewService: webView,
      httpClient: HttpClient(dio: dio),
      initializeWebView: () async {
        events.add('initialize');
      },
    );

    await expectLater(
      fetcher.fetch(url: url, autoResolveLoginRequired: true),
      throwsA(
        isA<WebViewUnavailableException>().having(
          (e) => e.stage,
          'stage',
          'loadUrl',
        ),
      ),
    );
    expect(events, ['http', 'initialize']);
    expect(webView.getSourceCallCount, 1);
  });

  test('an already cancelled request never initializes WebView', () async {
    final token = CancelToken()..cancel();
    final fetcher = AdaptiveFetcher.forTesting(
      webViewService: _FakeFailingWebViewService(),
      initializeWebView: () async =>
          fail('Cancelled request initialized WebView'),
    );
    await expectLater(
      fetcher.fetch(
        url: 'https://lazy-webview-cancelled.example/',
        forceWebView: true,
        cancelToken: token,
      ),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
  });

  test(
    'login page returns a semantic error without starting WebView',
    () async {
      const url = 'https://example.com/protected';
      final dio = Dio();
      final adapter = DioAdapter(dio: dio);
      adapter.onGet(
        url,
        (server) => server.reply(200, '''
        <html><body>
          <form action="/login"><input type="password"></form>
          <p>请登录后访问</p>
        </body></html>
      '''),
      );
      final fakeService = _FakeFailingWebViewService();
      final fetcher = AdaptiveFetcher.forTesting(
        webViewService: fakeService,
        httpClient: HttpClient(dio: dio),
        initializeWebView: () async =>
            fail('Login response must not initialize WebView'),
      );

      final result = await fetcher.fetch(url: url);

      expect(result.usedStrategy, DomainStrategyType.http);
      expect(result.attempts, 1);
      expect(result.response.isSuccess, isFalse);
      expect(result.response.antiBotError, contains('需要登录'));
      expect(fakeService.getSourceCallCount, 0);
    },
  );

  group('WebViewUnavailableException', () {
    test('constructor with stage and platform', () {
      final ex = WebViewUnavailableException(
        'WebView not available',
        stage: 'loadUrl',
        platform: 'macos',
      );
      expect(ex.stage, 'loadUrl');
      expect(ex.platform, 'macos');
      expect(ex.antiBotDetection, isNull);
      expect(ex.message, 'WebView not available');
      expect(ex.toString(), contains('WebViewUnavailableException'));
      expect(ex.toString(), contains('loadUrl'));
    });

    test('constructor with antiBotDetection', () {
      final ex = WebViewUnavailableException(
        'Anti-bot detected',
        stage: 'evaluateJavascript',
        platform: 'ios',
        antiBotDetection: 'cloudflareChallenge',
      );
      expect(ex.antiBotDetection, 'cloudflareChallenge');
      expect(ex.stage, 'evaluateJavascript');
      expect(ex.platform, 'ios');
    });

    test('isWebViewUnavailableError recognizes MissingPluginException', () {
      final missingPlugin = MissingPluginException(
        'No implementation found for method loadUrl on channel com.pichillilorenzo/flutter_inappwebview_0',
      );
      expect(
        WebViewUnavailableException.isWebViewUnavailableError(missingPlugin),
        isTrue,
      );
    });

    test(
      'isWebViewUnavailableError recognizes WebViewUnavailableException',
      () {
        final ex = WebViewUnavailableException(
          'unavailable',
          stage: 'loadUrl',
          platform: 'macos',
        );
        expect(
          WebViewUnavailableException.isWebViewUnavailableError(ex),
          isTrue,
        );
      },
    );

    test('isWebViewUnavailableError does NOT classify arbitrary errors', () {
      expect(
        WebViewUnavailableException.isWebViewUnavailableError(
          Exception('random'),
        ),
        isFalse,
      );
      expect(
        WebViewUnavailableException.isWebViewUnavailableError(
          StateError('bad state'),
        ),
        isFalse,
      );
      expect(
        WebViewUnavailableException.isWebViewUnavailableError(
          TimeoutException('timeout'),
        ),
        isFalse,
      );
    });
  });

  group('WebViewCapabilityClassification', () {
    test(
      'MissingPluginException from WebView becomes WebViewUnavailableException with stage',
      () async {
        final fakeService = _FakeFailingWebViewService(
          missingPluginMethod: 'loadUrl',
        );
        final fetcher = AdaptiveFetcher.forTesting(
          webViewService: fakeService,
          webViewInitialized: true,
        );

        try {
          await fetcher.fetch(
            url: 'https://example.com/page',
            forceWebView: true,
          );
          fail('Expected WebViewUnavailableException');
        } on WebViewUnavailableException catch (e) {
          expect(e.stage, isNotNull);
          expect(e.platform, isNotNull);
          expect(e.message, isNotEmpty);
        }
      },
    );

    test(
      'second request skips WebView without calling service again',
      () async {
        final fakeService = _FakeFailingWebViewService(
          missingPluginMethod: 'loadUrl',
        );
        final fetcher = AdaptiveFetcher.forTesting(
          webViewService: fakeService,
          webViewInitialized: true,
        );

        // First request: hits WebView, fails, caches unavailability
        try {
          await fetcher.fetch(
            url: 'https://example.com/page1',
            forceWebView: true,
          );
        } on WebViewUnavailableException {
          // expected
        }

        final callCountAfterFirst = fakeService.getSourceCallCount;

        // Second request: should skip WebView, never call the service
        try {
          await fetcher.fetch(
            url: 'https://example.com/page2',
            forceWebView: true,
          );
        } on WebViewUnavailableException {
          // expected - but should come from cache, not new service call
        }

        // The service should NOT have been called again
        expect(fakeService.getSourceCallCount, callCountAfterFirst);
      },
    );

    test('HTTP-only path is available when WebView unavailable', () async {
      final fakeService = _FakeFailingWebViewService(
        missingPluginMethod: 'loadUrl',
      );
      final fetcher = AdaptiveFetcher.forTesting(
        webViewService: fakeService,
        webViewInitialized: true,
      );

      // Mark WebView as unavailable via a forced attempt
      try {
        await fetcher.fetch(
          url: 'https://example.com/page',
          forceWebView: true,
        );
      } on WebViewUnavailableException {
        // expected
      }

      // Capability is now cached as unavailable. Non-forced requests
      // should skip WebView stage entirely.
      // In test environment with no real network, HTTP will fail with a network error,
      // but should NOT throw WebViewUnavailableException.
      try {
        await fetcher.fetch(
          url: 'https://example.com/page3',
          forceWebView: false,
        );
      } on WebViewUnavailableException {
        fail('HTTP-only path should not throw WebViewUnavailableException');
      } catch (_) {
        // Network error is acceptable in test environment
      }
    });

    test(
      'hard anti-bot/forced-WebView request returns typed unavailable failure',
      () async {
        final fakeService = _FakeFailingWebViewService(
          missingPluginMethod: 'loadUrl',
        );
        final fetcher = AdaptiveFetcher.forTesting(
          webViewService: fakeService,
          webViewInitialized: true,
        );

        try {
          await fetcher.fetch(
            url: 'https://example.com/cloudflare-protected',
            forceWebView: true,
          );
          fail('Expected WebViewUnavailableException');
        } on WebViewUnavailableException catch (e) {
          expect(e.stage, isNotNull);
          expect(e.platform, isNotNull);
          expect(e.toString(), contains('WebViewUnavailableException'));
        }
      },
    );

    test('resetWebViewCapabilityForTesting restores unknown state', () async {
      final fakeService = _FakeFailingWebViewService(
        missingPluginMethod: 'loadUrl',
      );
      final fetcher = AdaptiveFetcher.forTesting(
        webViewService: fakeService,
        webViewInitialized: true,
      );

      // Trigger unavailability
      try {
        await fetcher.fetch(
          url: 'https://example.com/page',
          forceWebView: true,
        );
      } on WebViewUnavailableException {
        // expected
      }

      final callCountBeforeReset = fakeService.getSourceCallCount;

      // Reset
      fetcher.resetWebViewCapabilityForTesting();

      // Next forced WebView should try again (and fail again)
      try {
        await fetcher.fetch(
          url: 'https://example.com/page2',
          forceWebView: true,
        );
      } on WebViewUnavailableException {
        // expected
      }

      // Service should have been called again after reset
      expect(fakeService.getSourceCallCount, greaterThan(callCountBeforeReset));
    });

    test(
      'disposed InAppWebViewController becomes typed WebViewUnavailableException',
      () async {
        final fakeService = _FakeFailingWebViewService(
          error: StateError(
            'A MacOSInAppWebViewController was used after being disposed.\n'
            'Once the MacOSInAppWebViewController has been disposed, it can no longer be used.',
          ),
        );
        final fetcher = AdaptiveFetcher.forTesting(
          webViewService: fakeService,
          webViewInitialized: true,
        );

        await expectLater(
          fetcher.fetch(
            url: 'https://example.com/disposed',
            forceWebView: true,
          ),
          throwsA(
            isA<WebViewUnavailableException>()
                .having((e) => e.stage, 'stage', 'disposedController')
                .having((e) => e.message, 'message', contains('disposed')),
          ),
        );
      },
    );
  });

  group('AdaptiveFetchResult', () {
    test('toString 格式正确', () {
      final result = AdaptiveFetchResult(
        response: NetworkStrResponse.fromHtml(body: 'body', url: 'url'),
        usedStrategy: DomainStrategyType.http,
        attempts: 1,
        fromCachedStrategy: false,
        elapsedMs: 100,
      );
      final str = result.toString();
      expect(str, isA<String>());
      expect(str, contains('AdaptiveFetchResult'));
      expect(str, contains('strategy: http'));
      expect(str, contains('attempts: 1'));
      expect(str, contains('elapsed: 100ms'));
    });
  });
}
