@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';

/// 测试AnalyzeUrl对URL fragment的处理
void main() {
  // 初始化Flutter测试绑定
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AnalyzeUrl Fragment处理测试', () {
    test('应该移除bookSourceUrl中的fragment标记', () async {
      // 测试用例：书源URL包含emoji标记
      final analyzeUrl = AnalyzeUrl(
        originalUrl: '/search?key={{key}}',
        baseUrl: 'http://www.example.com#🎃', // 包含emoji fragment
        variables: {'key': '测试'},
      );

      await analyzeUrl.init();

      // 验证：生成的URL不应该包含fragment
      final processedUrl = analyzeUrl.getUrl();

      expect(processedUrl, equals('http://www.example.com/search?key=%E6%B5%8B%E8%AF%95'));
      expect(processedUrl, isNot(contains('#')));
      expect(processedUrl, isNot(contains('🎃')));
    });

    test('应该移除bookSourceUrl中的普通fragment', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: '/api/books',
        baseUrl: 'https://www.test.com#mark123', // 包含普通文本fragment
        variables: {},
      );

      await analyzeUrl.init();

      final processedUrl = analyzeUrl.getUrl();

      expect(processedUrl, equals('https://www.test.com/api/books'));
      expect(processedUrl, isNot(contains('#mark123')));
    });

    test('应该正确处理没有fragment的URL', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: '/search',
        baseUrl: 'http://www.clean.com', // 没有fragment
        variables: {},
      );

      await analyzeUrl.init();

      final processedUrl = analyzeUrl.getUrl();

      expect(processedUrl, equals('http://www.clean.com/search'));
    });

    test('应该处理绝对URL（忽略baseUrl的fragment）', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: 'http://www.other.com/page',
        baseUrl: 'http://www.main.com#ignored', // fragment应该被忽略
        variables: {},
      );

      await analyzeUrl.init();

      final processedUrl = analyzeUrl.getUrl();

      // 绝对URL不受baseUrl影响
      expect(processedUrl, equals('http://www.other.com/page'));
    });

    test('应该移除多个#符号后的所有内容', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: '/test',
        baseUrl: 'http://www.example.com#tag1#tag2', // 多个#
        variables: {},
      );

      await analyzeUrl.init();

      final processedUrl = analyzeUrl.getUrl();

      // 应该从第一个#开始移除
      expect(processedUrl, equals('http://www.example.com/test'));
      expect(processedUrl, isNot(contains('#')));
    });
  });
}
