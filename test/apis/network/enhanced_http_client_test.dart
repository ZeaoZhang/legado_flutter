import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/enhanced_http_client.dart';
import 'package:legado_ios/apis/network/http_client.dart' as app;

class _CookieResponseAdapter implements HttpClientAdapter {
  late RequestOptions request;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    requests.add(options);
    if (options.uri.path == '/start') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['/library/book'],
        },
      );
    }
    return ResponseBody.fromString(
      'ok',
      200,
      headers: {
        'set-cookie': ['fresh=1; Path=/'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('EnhancedHttpClient', () {
    late CookieManager cookieManager;

    setUp(() async {
      cookieManager = CookieManager();
      await cookieManager.clearAll();
    });

    tearDown(() async {
      await cookieManager.clearAll();
    });

    test('检测到 Cloudflare 挑战时抛出可读异常', () async {
      final client = EnhancedHttpClient(
        cookieManager: cookieManager,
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
              return Response<String>(
                requestOptions: RequestOptions(path: url),
                statusCode: 503,
                data: '''
                  <html>
                    <title>Just a moment...</title>
                    <script>window.__cf_chl_opt = {};</script>
                    <p>Ray ID: 7abc123def</p>
                  </html>
                ''',
              );
            },
      );

      expect(
        () => client.get('https://example.com/book'),
        throwsA(
          isA<CloudflareBypassException>()
              .having((e) => e.url, 'url', 'https://example.com/book')
              .having((e) => e.rayId, 'rayId', '7abc123def')
              .having((e) => e.message, 'message', contains('WebView 模式')),
        ),
      );
    });

    test('throwOnCloudflare=false 时返回挑战响应', () async {
      final client = EnhancedHttpClient(
        cookieManager: cookieManager,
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
            },
      );

      final response = await client.get(
        'https://example.com/book',
        throwOnCloudflare: false,
      );

      expect(response.statusCode, equals(503));
      expect(response.body, contains('Just a moment'));
    });

    test('合并请求 Cookie 并保存响应 Set-Cookie', () async {
      const url = 'https://cookies.example/book';
      await cookieManager.saveCookiesFromHeaders({
        'set-cookie': ['sessionid=seed; Path=/'],
      }, url);

      final adapter = _CookieResponseAdapter();
      final client = EnhancedHttpClient(
        httpClient: app.HttpClient(dio: Dio()..httpClientAdapter = adapter),
      );

      final response = await client.get(
        url,
        headers: {'Cookie': 'manual=1'},
        enableAntiCrawler: false,
      );

      expect(response.body, equals('ok'));
      expect(adapter.request.headers['Cookie'], contains('manual=1'));
      expect(adapter.request.headers['Cookie'], contains('sessionid=seed'));
      expect(cookieManager.getCookie(url), contains('sessionid=seed'));
      expect(cookieManager.getCookie(url), contains('fresh=1'));
    });

    test('重定向后选择与目标路径匹配的 Cookie', () async {
      const url = 'https://cookies.example/start';
      await cookieManager.saveCookiesFromHeaders({
        'set-cookie': ['layout=grid; Path=/library', 'locale=zh; Path=/'],
      }, url);
      final adapter = _CookieResponseAdapter();
      final client = EnhancedHttpClient(
        httpClient: app.HttpClient(dio: Dio()..httpClientAdapter = adapter),
      );
      await client.get(
        url,
        headers: {'Cookie': 'locale=en'},
        enableAntiCrawler: false,
      );
      expect(adapter.requests.map((r) => r.uri.path), [
        '/start',
        '/library/book',
      ]);
      expect(adapter.requests.first.headers['Cookie'], 'locale=en');
      expect(adapter.requests.last.headers['Cookie'], 'layout=grid; locale=en');
      adapter.requests.clear();
      await client.get(
        url,
        enableAntiCrawler: false,
        enableCookieManagement: false,
      );
      expect(adapter.requests.map((r) => r.headers['Cookie']), [null, null]);
    });

    test('enableCookieManagement=false 时不读取或保存 Cookie', () async {
      const url = 'https://cookies.example/no-cookie';
      await cookieManager.saveCookiesFromHeaders({
        'set-cookie': ['sessionid=seed; Path=/'],
      }, url);

      final adapter = _CookieResponseAdapter();
      final client = EnhancedHttpClient(
        httpClient: app.HttpClient(dio: Dio()..httpClientAdapter = adapter),
      );

      await client.get(
        url,
        headers: {'Cookie': 'manual=1'},
        enableAntiCrawler: false,
        enableCookieManagement: false,
      );

      expect(adapter.request.headers['Cookie'], 'manual=1');
      expect(cookieManager.getCookie(url), contains('sessionid=seed'));
      expect(cookieManager.getCookie(url), isNot(contains('fresh=1')));
    });
  });
}
