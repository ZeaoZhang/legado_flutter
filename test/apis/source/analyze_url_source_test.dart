@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AnalyzeUrl source对象注入测试', () {
    test(
      'separate options preserve data and still execute explicit option JS',
      () async {
        final url = AnalyzeUrl(
          originalUrl:
              r'@js:"https://example.com/chapter?literal=%40js:0",{"webView":true,"headers":{"X-Label":"@js:0 {{page}} %26 $2"},"js":"result + \"&from=option\""}',
          baseUrl: 'https://example.com',
          hasSeparateRequestOptions: true,
          variables: {'page': 2},
        );

        await url.init();

        expect(Uri.parse(url.getUrl()).queryParameters, {
          'literal': '@js:0',
          'from': 'option',
        });
        expect(url.useWebView(), isTrue);
        expect(
          url.getHeaders(),
          containsPair('X-Label', r'@js:0 {{page}} %26 $2'),
        );
      },
    );
    test(
      'URL and field rules share initialized source library state',
      () async {
        final source = BookSource(
          bookSourceUrl: 'https://shared-library.example',
          bookSourceName: 'Shared library',
          jsLib:
              'let calls = 0; '
              'function formatValue(input) { return (++calls) + "-" + input; }',
        );
        final analyzer = RuleAnalyzer();
        final url = AnalyzeUrl(
          originalUrl: '@js:"/" + formatValue(key)',
          baseUrl: source.bookSourceUrl,
          variables: {'key': 'search'},
          ruleAnalyzer: analyzer,
          bookSource: source,
        );

        await url.init();
        expect(url.getUrl(), 'https://shared-library.example/1-search');
        expect(
          await analyzer.analyze(
            '@js:formatValue(result)',
            'field',
            context: {'source': source.toJson()},
          ),
          '2-field',
        );
      },
    );

    test('应该正确注入source对象并支持getKey()方法', () async {
      // 创建测试书源
      final bookSource = BookSource(
        bookSourceUrl: 'http://test.example.com',
        bookSourceName: '测试书源',
        searchUrl: '@js:source.getKey()',
      );

      // 创建AnalyzeUrl实例
      final analyzeUrl = AnalyzeUrl(
        originalUrl: '@js:source.getKey()',
        baseUrl: 'http://test.example.com',
        variables: {'key': 'test', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
        bookSource: bookSource,
      );

      // 初始化并处理URL
      await analyzeUrl.init();

      // 验证结果
      final processedUrl = analyzeUrl.getUrl();

      // 应该返回bookSourceUrl
      expect(processedUrl, equals('http://test.example.com'));
    });

    test('应该支持通过 source.key 访问书源标识', () async {
      final bookSource = BookSource(
        bookSourceUrl: 'http://test.example.com',
        bookSourceName: '测试书源',
        searchUrl: '@js:source.key',
      );

      final analyzeUrl = AnalyzeUrl(
        originalUrl: '@js:source.key',
        baseUrl: 'http://test.example.com',
        variables: {'key': 'test', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
        bookSource: bookSource,
      );

      await analyzeUrl.init();
      expect(analyzeUrl.getUrl(), equals('http://test.example.com'));
    });

    test('应该兼容 java.connect(source.getKey()).raw().request().url() 旧规则', () async {
      final bookSource = BookSource(
        bookSourceUrl: 'http://test.example.com',
        bookSourceName: '测试书源',
        searchUrl:
            '{{java.connect(source.getKey()).raw().request().url()}}modules/article/search.php',
      );

      final analyzeUrl = AnalyzeUrl(
        originalUrl:
            '{{java.connect(source.getKey()).raw().request().url()}}modules/article/search.php',
        baseUrl: 'http://test.example.com',
        variables: {'key': 'test', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
        bookSource: bookSource,
      );

      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        equals('http://test.example.com/modules/article/search.php'),
      );
    });

    test('应该在没有bookSource时不报错', () async {
      // 创建AnalyzeUrl实例（没有bookSource）
      final analyzeUrl = AnalyzeUrl(
        originalUrl: 'http://test.example.com/search?key={{key}}',
        baseUrl: 'http://test.example.com',
        variables: {'key': 'test', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
      );

      // 初始化并处理URL
      await analyzeUrl.init();

      // 验证结果
      final processedUrl = analyzeUrl.getUrl();

      expect(processedUrl, contains('test'));
    });

    test('应该兼容复杂的 java.connect(source.getKey()) 搜索规则', () async {
      const originalUrl = '''{{
	var su=source.getKey();
su=su.includes("#")?su.match(/([^\\#]+)\\#/)[1]:su;
var contentData=java.connect(su);
var posturl=String(contentData.raw().request().url());
posturl = posturl.slice(-1)=='/'?posturl.slice(0,-1):posturl;
posturl + '/search.php?searchkey='+encodeURIComponent(key)+'&action=login&submit=';
}},{
  "method": "get",
  "webView": true
}''';

      final bookSource = BookSource(
        bookSourceUrl: 'http://ttk.tw#cookie',
        bookSourceName: '天天小说（优+++）',
        searchUrl: originalUrl,
      );

      final analyzeUrl = AnalyzeUrl(
        originalUrl: originalUrl,
        baseUrl: 'http://ttk.tw',
        variables: {'key': '真实历史默认游戏', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
        bookSource: bookSource,
      );

      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        equals(
          'http://ttk.tw/search.php?searchkey=%E7%9C%9F%E5%AE%9E%E5%8E%86%E5%8F%B2%E9%BB%98%E8%AE%A4%E6%B8%B8%E6%88%8F&action=login&submit=',
        ),
      );
      expect(analyzeUrl.useWebView(), isTrue);
    });

    test('应该兼容全免小说这类纯 JS 搜索 URL 规则', () async {
      const originalUrl = '''@js:
time=Date.now();
t="appid=qmbook&brand=XIAOMI&channel=Tencent&ctype=1&device_id=test-device&keywords="+key+"&model=10X&optype=3&ostype=0&osversion=7.1.2&package_name=com.martian.qmbook&page="+(page-1)+"&pageSize=10&searchType=1&sourceName=tf&t="+time+"&token=test-only&uid=10000001&version_code=410&version_name=1.5.9&key=tfbook_free";
sign=java.md5Encode(t).toUpperCase();
r=String(t).replace(/key=tfbook_free/,'sign=')+sign;
"http://qmbook.taoyuewenhua.net/authopt/ty/search_books?"+r;''';

      final bookSource = BookSource(
        bookSourceUrl: 'http://qmbook.taoyuewenhua.net/',
        bookSourceName: '💠 全免小说',
        searchUrl: originalUrl,
      );

      final analyzeUrl = AnalyzeUrl(
        originalUrl: originalUrl,
        baseUrl: 'http://qmbook.taoyuewenhua.net/',
        variables: {'key': '真实历史默认游戏', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
        bookSource: bookSource,
      );

      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        startsWith('http://qmbook.taoyuewenhua.net/authopt/ty/search_books?'),
      );
      expect(
        analyzeUrl.getUrl(),
        contains(
          'keywords=%E7%9C%9F%E5%AE%9E%E5%8E%86%E5%8F%B2%E9%BB%98%E8%AE%A4%E6%B8%B8%E6%88%8F',
        ),
      );
    });

    test('AnalyzeUrl 的 java.put/java.get 应使用当前 URL 解析上下文', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl:
            '@js:java.put("foo", key); "https://example.com/" + java.get("foo")',
        baseUrl: 'https://example.com',
        variables: {'key': '真实历史默认游戏', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
      );

      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        equals(
          'https://example.com/%E7%9C%9F%E5%AE%9E%E5%8E%86%E5%8F%B2%E9%BB%98%E8%AE%A4%E6%B8%B8%E6%88%8F',
        ),
      );
    });

    test('应支持 @js: 仅赋值 result 而不显式返回的 URL 规则', () async {
      const originalUrl = r'''@js:
result = "https://m.weibo.cn/api/container/getIndex?containerid=100103type%3D1%26q%3D{{key}}%26t%3D&page_type=searchall&page={{page}}";
if(/^#.*?#$/.test(key)){
  key = key.match(/^#(.*?)#$/)[1];
  result = `https://m.weibo.cn/api/container/getIndex?containerid=100103type%3D38%26q%3D${key}%26t%3D&page_type=searchall&page={{page}}`;
}''';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: originalUrl,
        baseUrl: 'https://m.weibo.cn',
        variables: {'key': '真实历史默认游戏', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
      );

      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        equals(
          'https://m.weibo.cn/api/container/getIndex?containerid=100103type%3D1%26q%3D%E7%9C%9F%E5%AE%9E%E5%8E%86%E5%8F%B2%E9%BB%98%E8%AE%A4%E6%B8%B8%E6%88%8F%26t%3D&page_type=searchall&page=1',
        ),
      );
    });

    test('应支持 @js: 通过 ur/url 中间变量返回 URL 规则', () async {
      const originalUrl = r'''@js:
url='https://www.example.com/ajax_fetch_hubs.php';
body='id=123&set='+page;
header={
  "method": "POST",
  "body": String(body)
};
ur=url+','+JSON.stringify(header);''';

      final analyzeUrl = AnalyzeUrl(
        originalUrl: originalUrl,
        baseUrl: 'https://www.example.com',
        variables: {'key': '真实历史默认游戏', 'page': 1},
        ruleAnalyzer: RuleAnalyzer(),
      );

      await analyzeUrl.init();

      expect(
        analyzeUrl.getUrl(),
        equals('https://www.example.com/ajax_fetch_hubs.php'),
      );
      expect(analyzeUrl.getMethod(), equals('POST'));
      expect(analyzeUrl.getBody(), equals('id=123&set=1'));
    });
  });
}
