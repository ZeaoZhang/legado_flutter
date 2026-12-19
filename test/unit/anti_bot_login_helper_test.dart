import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/anti_bot_login_helper.dart';

void main() {
  group('AntiBotLoginHelper', () {
    final source = BookSource(
      bookSourceUrl: 'https://www.example.com',
      bookSourceName: '测试书源',
      loginUrl: 'https://www.example.com/login',
    );

    test('Cloudflare 错误应映射为 NeedsLoginException', () {
      final exception = AntiBotLoginHelper.mapToNeedsLogin(
        source: source,
        operation: '搜索失败',
        antiBotError: '检测到反爬验证(cloudflareChallenge)，但当前环境 WebView 不可用',
        requestUrl: 'https://m.example.com/search?q=test',
      );

      expect(exception, isNotNull);
      expect(exception!.domain, equals('example.com'));
      expect(exception.cookieKey, equals('cf_clearance'));
      expect(exception.loginUrl, equals('https://m.example.com/search?q=test'));
    });

    test('plain HTTP errors do not prompt for login', () {
      for (final error in ['403 Forbidden: Access Denied', '503 Service Unavailable']) {
        expect(
          AntiBotLoginHelper.mapToNeedsLogin(
            source: source,
            operation: '搜索失败',
            fallbackError: error,
          ),
          isNull,
        );
      }
    });

    test('纯 jsRequired 场景不应触发登录映射', () {
      final exception = AntiBotLoginHelper.mapToNeedsLogin(
        source: source,
        operation: '搜索失败',
        antiBotError: '检测到页面需要 JavaScript 渲染（jsRequired）',
        requestUrl: 'https://www.example.com/list',
      );

      expect(exception, isNull);
    });

    test('登录验证场景应回退到书源登录地址', () {
      final exception = AntiBotLoginHelper.mapToNeedsLogin(
        source: source,
        operation: '详情失败',
        antiBotError: '该页面需要登录，请先在浏览器中登录后重试。',
        requestUrl: 'invalid-url',
        responseUrl: '',
      );

      expect(exception, isNotNull);
      expect(exception!.cookieKey, equals('session'));
      expect(exception.loginUrl, equals('https://www.example.com/login'));
    });
  });
}
