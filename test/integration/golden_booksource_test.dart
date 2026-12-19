@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';

/// 黄金书源集成测试
///
/// 使用实际书源的searchUrl和exploreUrl规则验证AnalyzeUrl的完整流程
/// 书源来源: /booksource_example/booksource_10.json
void main() {
  // 初始化Flutter binding（EnhancedJavaScriptEngine需要）
  TestWidgetsFlutterBinding.ensureInitialized();

  group('黄金书源 - 69书吧', () {
    const baseUrl = 'https://www.liujiushuba.com/';

    test('searchUrl - POST搜索，带body和变量替换', () async {
      // 实际书源配置
      const searchUrlRule = '''https://www.liujiushuba.com/search,{
  "body": "searchkey={{key}}",
  "method": "POST",
  "webView": true
}''';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: searchUrlRule,
        baseUrl: baseUrl,
        variables: {'key': '斗破苍穹'},
      );
      await analyzeUrl.init();

      // 验证URL解析
      expect(analyzeUrl.getUrl(), equals('https://www.liujiushuba.com/search'));

      // 验证method
      expect(analyzeUrl.getMethod(), equals('POST'));

      // 验证body中变量已替换
      expect(analyzeUrl.getBody(), equals('searchkey=斗破苍穹'));

      // 验证webView选项
      expect(analyzeUrl.useWebView(), equals(true));
    });

    test('exploreUrl - 玄幻分类（相对URL）', () async {
      const exploreUrlRule = '/sort/xuanhuan/1';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: exploreUrlRule,
        baseUrl: baseUrl,
        variables: {},
      );
      await analyzeUrl.init();

      // 验证相对URL解析为绝对URL
      expect(
        analyzeUrl.getUrl(),
        equals('https://www.liujiushuba.com/sort/xuanhuan/1'),
      );
      expect(analyzeUrl.getMethod(), equals('GET'));
    });

    test('exploreUrl - 武侠分类（相对URL）', () async {
      const exploreUrlRule = '/sort/wuxia/1';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: exploreUrlRule,
        baseUrl: baseUrl,
        variables: {},
      );
      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        equals('https://www.liujiushuba.com/sort/wuxia/1'),
      );
    });

    test('exploreUrl - 首页（根路径）', () async {
      const exploreUrlRule = '/';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: exploreUrlRule,
        baseUrl: baseUrl,
        variables: {},
      );
      await analyzeUrl.init();

      expect(analyzeUrl.getUrl(), equals('https://www.liujiushuba.com/'));
    });
  });

  group('黄金书源 - 其他典型场景', () {
    test('带分页变量的searchUrl', () async {
      // 模拟典型的分页搜索URL
      const searchUrlRule =
          'https://example.com/search?keyword={{key}}&page={{page}}';
      const baseUrl = 'https://example.com';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: searchUrlRule,
        baseUrl: baseUrl,
        variables: {'key': 'test', 'page': 2},
      );
      await analyzeUrl.init();

      expect(analyzeUrl.getUrl(), contains('keyword=test'));
      expect(analyzeUrl.getUrl(), contains('page=2'));
    });

    test('带分页占位符的exploreUrl', () async {
      // 模拟使用<,_1>分页占位符的书源
      const exploreUrlRule = '/list/xuanhuan<,_{{page}}>.html';
      const baseUrl = 'https://example.com';

      // 第1页：空字符串
      var analyzeUrl = AnalyzeUrl(
        originalUrl: exploreUrlRule,
        baseUrl: baseUrl,
        variables: {'page': 1},
      );
      await analyzeUrl.init();
      expect(
        analyzeUrl.getUrl(),
        equals('https://example.com/list/xuanhuan.html'),
      );

      // 第2页：_2
      analyzeUrl = AnalyzeUrl(
        originalUrl: exploreUrlRule,
        baseUrl: baseUrl,
        variables: {'page': 2},
      );
      await analyzeUrl.init();
      expect(
        analyzeUrl.getUrl(),
        equals('https://example.com/list/xuanhuan_2.html'),
      );
    });

    test('带JS的URL规则', () async {
      // 模拟使用<js>的URL规则
      const urlRule =
          '<js>page == 1 ? "/index.html" : "/page_" + page + ".html"</js>';
      const baseUrl = 'https://example.com';

      // 第1页
      var analyzeUrl = AnalyzeUrl(
        originalUrl: urlRule,
        baseUrl: baseUrl,
        variables: {'page': 1},
      );
      await analyzeUrl.init();
      expect(analyzeUrl.getUrl(), equals('https://example.com/index.html'));

      // 第2页
      analyzeUrl = AnalyzeUrl(
        originalUrl: urlRule,
        baseUrl: baseUrl,
        variables: {'page': 2},
      );
      await analyzeUrl.init();
      expect(analyzeUrl.getUrl(), equals('https://example.com/page_2.html'));
    });

    test('POST请求带GBK编码', () async {
      // 模拟典型的GBK编码POST搜索
      const searchUrlRule = '''https://example.com/search.php,{
  "method": "POST",
  "body": "searchkey={{key}}",
  "charset": "GBK"
}''';
      const baseUrl = 'https://example.com';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: searchUrlRule,
        baseUrl: baseUrl,
        variables: {'key': '测试'},
      );
      await analyzeUrl.init();

      expect(analyzeUrl.getUrl(), equals('https://example.com/search.php'));
      expect(analyzeUrl.getMethod(), equals('POST'));
      expect(analyzeUrl.getBody(), equals('searchkey=测试'));
      expect(analyzeUrl.getCharset(), equals('GBK'));
    });
  });

  group('黄金书源 - 边界场景', () {
    test('空变量处理', () async {
      const searchUrlRule = 'https://example.com/search?keyword={{key}}';
      const baseUrl = 'https://example.com';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: searchUrlRule,
        baseUrl: baseUrl,
        variables: {}, // 没有提供key变量
      );
      await analyzeUrl.init();

      // 应该优雅处理缺失变量
      expect(analyzeUrl.getUrl(), isNotEmpty);
    });

    test('复杂JSON选项（容错解析）', () async {
      // JavaScript对象风格（无引号键名）- 容错解析应该能处理
      const urlRule =
          'https://example.com/search,{method:"POST",body:"key={{key}}"}';
      const baseUrl = 'https://example.com';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: urlRule,
        baseUrl: baseUrl,
        variables: {'key': 'test'},
      );
      await analyzeUrl.init();

      expect(analyzeUrl.getUrl(), equals('https://example.com/search'));
      expect(analyzeUrl.getMethod(), equals('POST'));
      expect(analyzeUrl.getBody(), equals('key=test'));
    });

    test('混合场景：JS + 变量 + 选项', () async {
      // 非常复杂的真实场景
      const urlRule =
          '/search<,_p{{js page}}>.html?keyword={{key}},{"method":"POST","body":"page={{page}}"}';
      const baseUrl = 'https://example.com';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: urlRule,
        baseUrl: baseUrl,
        variables: {'page': 2, 'key': 'test'},
      );
      await analyzeUrl.init();

      expect(analyzeUrl.getUrl(), contains('/search_p2.html'));
      expect(analyzeUrl.getUrl(), contains('keyword=test'));
      expect(analyzeUrl.getMethod(), equals('POST'));
      expect(analyzeUrl.getBody(), equals('page=2'));
    });
  });
}
