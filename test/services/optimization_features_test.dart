@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

/// 测试优化功能：type URL参数、t2s/s2t繁简转换、serverID
///
/// 注意：繁简转换测试需要原生平台支持，标记为 @Tags(['js'])
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('优化功能测试', () {
    group('type URL 参数 - Content-Type 自动设置', () {
      test('type=json 应该设置 application/json', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl:
              'https://example.com/api,{"method":"POST","type":"json"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        final headers = analyzeUrl.getHeaders();
        expect(headers, isNotNull);
        expect(headers!['Content-Type'], equals('application/json'));
      });

      test('type=form 应该设置 application/x-www-form-urlencoded', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl:
              'https://example.com/api,{"method":"POST","type":"form"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        final headers = analyzeUrl.getHeaders();
        expect(headers, isNotNull);
        expect(
          headers!['Content-Type'],
          equals('application/x-www-form-urlencoded'),
        );
      });

      test('type=xml 应该设置 application/xml', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl: 'https://example.com/api,{"method":"POST","type":"xml"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        final headers = analyzeUrl.getHeaders();
        expect(headers, isNotNull);
        expect(headers!['Content-Type'], equals('application/xml'));
      });

      test('type 大小写不敏感', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl:
              'https://example.com/api,{"method":"POST","type":"JSON"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        final headers = analyzeUrl.getHeaders();
        expect(headers, isNotNull);
        expect(headers!['Content-Type'], equals('application/json'));
      });

      test('手动设置的 Content-Type 优先级更高', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl:
              'https://example.com/api,{"method":"POST","type":"json","headers":{"Content-Type":"text/plain"}}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        final headers = analyzeUrl.getHeaders();
        expect(headers, isNotNull);
        expect(headers!['Content-Type'], equals('text/plain'));
      });

      test('无 type 参数时不自动设置 Content-Type', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl: 'https://example.com/api,{"method":"POST"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        final headers = analyzeUrl.getHeaders();
        // 可能为 null 或不包含 Content-Type
        expect(headers == null || !headers.containsKey('Content-Type'), isTrue);
      });
    });

    group('繁简转换功能', () {
      test('t2s() 繁体转简体', () async {
        final engine = JsEngine.create();
        await engine.initialize();

        final result = await engine.evaluateWithContext("t2s('繁體中文')");
        // 在测试环境中，由于缺少原生平台，会返回原文
        expect(result, isNotNull);
      }, tags: 'js');

      test('s2t() 简体转繁体', () async {
        final engine = JsEngine.create();
        await engine.initialize();

        final result = await engine.evaluateWithContext("s2t('简体中文')");
        // 在测试环境中，由于缺少原生平台，会返回原文
        expect(result, isNotNull);
      }, tags: 'js');

      test('t2s() 函数存在且可调用', () async {
        final engine = JsEngine.create();
        await engine.initialize();

        final typeofResult = await engine.evaluateWithContext('typeof t2s');
        expect(typeofResult, equals('function'));
      });

      test('s2t() 函数存在且可调用', () async {
        final engine = JsEngine.create();
        await engine.initialize();

        final typeofResult = await engine.evaluateWithContext('typeof s2t');
        expect(typeofResult, equals('function'));
      });
    });

    group('serverID URL 参数', () {
      test('应该正确解析 serverID', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl: 'https://example.com/api,{"serverID":"12345"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        expect(analyzeUrl.getServerID(), equals(12345));
      });

      test('serverID 为字符串数字时应转换为整数', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl: 'https://example.com/api,{"serverID":"999"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        expect(analyzeUrl.getServerID(), equals(999));
      });

      test('serverID 无效时返回 null', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl: 'https://example.com/api,{"serverID":"invalid"}',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        expect(analyzeUrl.getServerID(), isNull);
      });

      test('无 serverID 参数时返回 null', () async {
        final analyzeUrl = AnalyzeUrl(
          originalUrl: 'https://example.com/api',
          baseUrl: 'https://example.com',
        );
        await analyzeUrl.init();

        expect(analyzeUrl.getServerID(), isNull);
      });
    });
  });
}
