import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/enhanced_http_client.dart';
import 'package:legado_ios/apis/network/smart_retry_strategy.dart';

void main() {
  group('SmartRetryStrategy', () {
    test('Cloudflare 失败后用增强反爬参数重试并触发回调', () async {
      final attempts = <Map<String, Object?>>[];
      final retryReasons = <String>[];
      var callCount = 0;

      final client = EnhancedHttpClient(
        requestHandler:
            ({
              required url,
              method = 'GET',
              headers,
              data,
              queryParameters,
              enableAntiCrawler = true,
              enableEnhancedHeaders = true,
              cancelToken,
            }) async {
              attempts.add({
                'url': url,
                'method': method,
                'enableAntiCrawler': enableAntiCrawler,
                'enableEnhancedHeaders': enableEnhancedHeaders,
              });
              callCount++;
              if (callCount == 1) {
                return Response<String>(
                  requestOptions: RequestOptions(path: url),
                  statusCode: 503,
                  data: '''
                    <html>
                      <title>Just a moment...</title>
                      <script>window.__cf_chl_opt = {};</script>
                    </html>
                  ''',
                );
              }
              return Response<String>(
                requestOptions: RequestOptions(path: url),
                statusCode: 200,
                data: 'ok',
              );
            },
      );
      final retry = SmartRetryStrategy(
        httpClient: client,
        strategy: RetryStrategy.fixed,
        baseDelay: Duration.zero,
        maxRetries: 2,
      );

      final response = await retry.executeWithRetry(
        url: 'https://example.com/book',
        enableAutoWebView: false,
        onRetry: (_, reason) => retryReasons.add(reason),
      );

      expect(response.body, equals('ok'));
      expect(attempts, hasLength(2));
      expect(attempts[0]['enableAntiCrawler'], isFalse);
      expect(attempts[0]['enableEnhancedHeaders'], isFalse);
      expect(attempts[1]['enableAntiCrawler'], isTrue);
      expect(attempts[1]['enableEnhancedHeaders'], isTrue);
      expect(retryReasons, equals(['Cloudflare 挑战']));
    });

    test('executeQuick 使用增强请求参数', () async {
      Map<String, Object?>? capturedAttempt;
      final client = EnhancedHttpClient(
        requestHandler:
            ({
              required url,
              method = 'GET',
              headers,
              data,
              queryParameters,
              enableAntiCrawler = true,
              enableEnhancedHeaders = true,
              cancelToken,
            }) async {
              capturedAttempt = {
                'url': url,
                'method': method,
                'enableAntiCrawler': enableAntiCrawler,
                'enableEnhancedHeaders': enableEnhancedHeaders,
              };
              return Response<String>(
                requestOptions: RequestOptions(path: url),
                statusCode: 200,
                data: 'quick',
              );
            },
      );

      final response = await SmartRetryStrategy(
        httpClient: client,
      ).executeQuick(url: 'https://example.com/quick', method: 'POST');

      expect(response.body, equals('quick'));
      expect(capturedAttempt?['url'], equals('https://example.com/quick'));
      expect(capturedAttempt?['method'], equals('POST'));
      expect(capturedAttempt?['enableAntiCrawler'], isTrue);
      expect(capturedAttempt?['enableEnhancedHeaders'], isTrue);
    });
  });

  group('AdaptiveRetryStrategy', () {
    test('成功和失败都会更新域名统计', () async {
      var shouldFail = false;
      final client = EnhancedHttpClient(
        requestHandler:
            ({
              required url,
              method = 'GET',
              headers,
              data,
              queryParameters,
              enableAntiCrawler = true,
              enableEnhancedHeaders = true,
              cancelToken,
            }) async {
              if (shouldFail) {
                throw Exception('boom');
              }
              return Response<String>(
                requestOptions: RequestOptions(path: url),
                statusCode: 200,
                data: 'ok',
              );
            },
      );
      final retry = AdaptiveRetryStrategy(
        httpClient: client,
        baseDelay: Duration.zero,
        maxRetries: 1,
      );

      await retry.executeWithRetry(
        url: 'https://stats.example/book/1',
        enableAutoWebView: false,
      );
      shouldFail = true;
      await expectLater(
        retry.executeWithRetry(
          url: 'https://stats.example/book/2',
          enableAutoWebView: false,
        ),
        throwsException,
      );

      final stats = retry.getStats('stats.example');
      expect(stats, isNotNull);
      expect(stats!.successCount, equals(1));
      expect(stats.failureCount, equals(1));
      expect(stats.totalRequests, equals(2));
      expect(stats.successRate, equals(0.5));
    });
  });

  group('DomainStats', () {
    test('默认成功率为 1，记录后按总请求计算', () {
      final stats = DomainStats();

      expect(stats.successRate, equals(1.0));
      stats.recordFailure();
      expect(stats.successRate, equals(0.0));
      stats.recordSuccess();
      expect(stats.successRate, equals(0.5));
      expect(stats.totalRequests, equals(2));
    });
  });
}
