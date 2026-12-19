import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/auto_webview_client.dart';
import 'package:legado_ios/apis/network/ultimate_book_source_client.dart';
import 'package:legado_ios/services/book_source_health_monitor.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A test-only AutoWebViewClient subclass that records initialize()
/// invocations and throws on configured attempts.
class _CountingAutoWebViewClient extends AutoWebViewClient {
  int callCount = 0;
  int throwCount = 0;

  @override
  Future<void> initialize() {
    callCount++;
    if (throwCount > 0 && callCount <= throwCount) {
      return Future.error(
          Exception('Fake initialization failure #$callCount'));
    }
    return Future.value();
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'legado_book_source_health':
          '{"fake-src":{"sourceId":"fake-src","sourceName":"FakeSource","successCount":1,"failureCount":0,"consecutiveFailures":0,"lastCheck":"2026-01-01T00:00:00.000","responseTimes":[200],"errorTypes":{},"isDisabled":false}}',
      'legado_book_source_analytics':
          '[{"sourceId":"fake-src","sourceName":"FakeSource","url":"https://fake.example","success":true,"statusCode":200,"timestamp":"2026-01-01T00:00:00.000"}]',
    });
  });

  group('concurrent idempotence', () {
    test('four concurrent initializers share one in-flight future each',
        () async {
      // Call all pairs BEFORE awaiting anything.
      final enhancedFut1 = EnhancedBookSourceFetchService.instance.initialize();
      final enhancedFut2 = EnhancedBookSourceFetchService.instance.initialize();

      final ultimateFut1 = UltimateBookSourceClient().initialize();
      final ultimateFut2 = UltimateBookSourceClient().initialize();

      final healthFut1 = BookSourceHealthMonitor().initialize();
      final healthFut2 = BookSourceHealthMonitor().initialize();

      final analyticsFut1 = BookSourceAnalytics().initialize();
      final analyticsFut2 = BookSourceAnalytics().initialize();

      // Each concurrent pair must be the IDENTICAL Future object.
      expect(identical(enhancedFut1, enhancedFut2), isTrue,
          reason: 'Enhanced concurrent calls must share one in-flight future');
      expect(identical(ultimateFut1, ultimateFut2), isTrue,
          reason: 'Ultimate concurrent calls must share one in-flight future');
      expect(identical(healthFut1, healthFut2), isTrue,
          reason:
              'HealthMonitor concurrent calls must share one in-flight future');
      expect(identical(analyticsFut1, analyticsFut2), isTrue,
          reason:
              'Analytics concurrent calls must share one in-flight future');

      // Await all.
      await Future.wait([
        enhancedFut1, enhancedFut2,
        ultimateFut1, ultimateFut2,
        healthFut1, healthFut2,
        analyticsFut1, analyticsFut2,
      ]);

      // After initialization, seeded data must be observable.
      final health = BookSourceHealthMonitor().getAllHealth();
      expect(health.containsKey('fake-src'), isTrue,
          reason: 'Seeded health entry must survive concurrent init');

      final events = BookSourceAnalytics().getEventsForSource('fake-src');
      expect(events, isNotEmpty,
          reason: 'Seeded analytics event must survive concurrent init');
      expect(events.first.url, 'https://fake.example');
    });

    test('failed init retries, success stops further retry', () async {
      final failClient = _CountingAutoWebViewClient();
      failClient.throwCount = 1;

      final client = UltimateBookSourceClient.forTesting(
        autoWebView: failClient,
      );

      // Concurrent pair must share one future.
      final fut1 = client.initialize();
      final fut2 = client.initialize();
      expect(identical(fut1, fut2), isTrue,
          reason: 'Concurrent calls must share one in-flight future');

      // First call — fake thrown once, caught by _performInitialize.
      await fut1;
      expect(failClient.callCount, 1,
          reason: 'One fake invocation serves both concurrent futures');

      // Retry — should succeed.
      await client.initialize();
      expect(failClient.callCount, 2,
          reason: 'Retry should invoke initialize() again');

      // Post-success — should not invoke again.
      await client.initialize();
      expect(failClient.callCount, 2,
          reason: 'Post-success must not re-invoke initialize()');
    });
  });
}