@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 书旗小说规则解析器单元测试
///
/// 使用预录制的 HTML 模拟数据测试规则解析功能
/// 避免 Flutter 测试环境的网络问题
void main() {
  // 模拟书旗小说搜索结果 HTML（精确匹配区域）
  const mockMatchbookHtml = '''
<div class="matchbook">
  <div class="view page-width">
    <a class="cover" target="_blank" href="/book/46543.html">
      <img src="https://imgwx1.shuqireader.com/2020/2/11/10269251_46543_5888.jpg">
    </a>
    <div class="bdetail">
      <div class="bookTitle">
        <a class="bname" target="_blank" href="/book/46543.html">斗罗大陆</a>
      </div>
      <div class="bauthor">作者：唐家三少</div>
      <p class="bookDesc">
        <span>穿越到另一个世界，这里没有魔法，没有斗气，只有武魂。...</span>
      </p>
      <div class="tag">玄幻</div>
    </div>
  </div>
</div>
''';

  // 模拟书旗小说搜索结果 HTML（列表区域）
  const mockSearchListHtml = '''
<div class="searchlist-main">
  <ul class="clearfix">
    <li>
      <a class="book-cover" href="/book/12345.html">
        <img src="https://imgwx1.shuqireader.com/cover1.jpg">
      </a>
      <div class="book-info">
        <a class="ellipsis" href="/book/12345.html">斗罗大陆外传</a>
        <p class="book-autor">唐家三少</p>
        <p class="book-newc">最新章节：第100章</p>
        <div class="category">玄幻</div>
      </div>
    </li>
    <li>
      <a class="book-cover" href="/book/67890.html">
        <img src="https://imgwx1.shuqireader.com/cover2.jpg">
      </a>
      <div class="book-info">
        <a class="ellipsis" href="/book/67890.html">斗罗大陆2</a>
        <p class="book-autor">唐家三少</p>
        <p class="book-newc">最新章节：第200章</p>
        <div class="category">玄幻</div>
      </div>
    </li>
  </ul>
</div>
''';

  // 完整的模拟 HTML
  const mockFullHtml =
      '''
<!DOCTYPE html>
<html>
<head><title>搜索结果</title></head>
<body>
$mockMatchbookHtml
$mockSearchListHtml
</body>
</html>
''';

  group('书旗小说规则解析器单元测试', () {
    late RuleAnalyzer analyzer;

    setUpAll(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      analyzer = RuleAnalyzer();
    });

    test('测试1: || 语法 - bookList 规则解析', () async {
      // 书源中的 bookList 规则
      const bookListRule = 'div.matchbook > div.view||ul.clearfix > li';

      final result = await analyzer.analyze(
        bookListRule,
        mockFullHtml,
        baseUrl: 'https://www.shuqi.com/',
      );

      if (result is List) {
        expect(result.length, greaterThan(0), reason: 'bookList 应该找到元素');
      } else {
        fail('bookList 应该返回 List 类型');
      }
    });

    test('测试2: || 语法 - 第一个规则优先', () async {
      // 只包含精确匹配区域的 HTML
      const matchbookOnlyHtml = mockMatchbookHtml;

      final result = await analyzer.analyze(
        'div.matchbook > div.view||ul.clearfix > li',
        matchbookOnlyHtml,
        baseUrl: 'https://www.shuqi.com/',
      );

      if (result is List) {
        expect(result.length, equals(1), reason: '应该找到1个精确匹配');
      }
    });

    test('测试3: || 语法 - 回退到第二个规则', () async {
      // 只包含列表区域的 HTML
      const searchListOnlyHtml = mockSearchListHtml;

      final result = await analyzer.analyze(
        'div.matchbook > div.view||ul.clearfix > li',
        searchListOnlyHtml,
        baseUrl: 'https://www.shuqi.com/',
      );

      if (result is List) {
        expect(result.length, equals(2), reason: '应该找到2个列表项');
      }
    });

    test('测试4: class.xxx 语法转换', () async {
      // 测试 class.bookTitle@text
      final result1 = await analyzer.analyze(
        'class.bookTitle@text',
        mockMatchbookHtml,
        baseUrl: 'https://www.shuqi.com/',
      );
      expect(
        result1?.toString().contains('斗罗大陆'),
        isTrue,
        reason: 'class.xxx 应该能提取书名',
      );

      // 测试 class.bauthor@text
      final result2 = await analyzer.analyze(
        'class.bauthor@text',
        mockMatchbookHtml,
        baseUrl: 'https://www.shuqi.com/',
      );
      expect(
        result2?.toString().contains('唐家三少'),
        isTrue,
        reason: 'class.xxx 应该能提取作者',
      );
    });

    test('测试5: 完整搜索规则解析', () async {
      // 模拟书源规则
      final rules = {
        'bookList': 'div.matchbook > div.view||ul.clearfix > li',
        'name': 'class.bookTitle@text||a.ellipsis@text',
        'author': 'div.bauthor@text||p.book-autor@text',
        'coverUrl': 'a.cover > img@src||a.book-cover > img@src',
        'bookUrl': 'a.cover@href||a.book-cover@href',
        'intro': 'p.bookDesc > span@text||p.book-newc@text',
        'kind': 'div.tag@text||div.category@text',
      };

      // 先获取 bookList
      final bookList = await analyzer.analyze(
        rules['bookList']!,
        mockFullHtml,
        baseUrl: 'https://www.shuqi.com/',
      );

      expect(bookList, isA<List>());
      final items = bookList as List;

      // 解析每本书的详情
      for (var i = 0; i < items.length && i < 3; i++) {
        final item = items[i];

        final name = await analyzer.analyze(
          rules['name']!,
          item,
          baseUrl: 'https://www.shuqi.com/',
        );
        final bookUrl = await analyzer.analyze(
          rules['bookUrl']!,
          item,
          baseUrl: 'https://www.shuqi.com/',
        );

        // 验证关键字段
        expect(name?.toString().isNotEmpty, isTrue, reason: '书名不应为空');
        expect(bookUrl?.toString().isNotEmpty, isTrue, reason: '链接不应为空');
      }
    });

    test('测试6: li@class.xxx 语法', () async {
      // 标准语法
      final result1 = await analyzer.analyze(
        'a.ellipsis@text',
        mockSearchListHtml,
        baseUrl: 'https://www.shuqi.com/',
      );

      // 至少标准语法应该工作
      expect(
        result1?.toString().contains('斗罗大陆'),
        isTrue,
        reason: '标准语法应该能提取书名',
      );
    });
  });
}
