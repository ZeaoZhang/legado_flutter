@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试规则解析器中的CSS+##正则组合功能
void main() {
  group('RuleAnalyzer CSS+## Regex Combination Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('should extract text using CSS+## basic regex', () async {
      const testHtml = '''
        <div class="book-info">
          <p class="author">作者：张三</p>
          <p class="category">类别：玄幻</p>
        </div>
      ''';

      // 对齐 Legado：`规则##正则` 表示“将匹配到的内容替换为空字符串”
      // 这里用 `作者：` 作为匹配内容，等价于移除前缀
      final result = await analyzer.analyze('.author@text##作者：', testHtml);

      expect(result, isNotNull);
      expect(result, equals('张三'));
    });

    test('should extract with explicit capture group ##\$1', () async {
      const testHtml = '''
        <div class="info">
          <span>价格：￥99.00元</span>
        </div>
      ''';

      // 对齐 Legado：replacement 支持 `$1` 捕获组引用
      final result = await analyzer.analyze(
        '.info@tag.span@text##价格：￥(.+)元##\$1',
        testHtml,
      );

      expect(result, equals('99.00'));
    });

    test('should handle multiple elements with CSS+## regex', () async {
      const testHtml = '''
        <ul class="book-list">
          <li class="item">书名：斗破苍穹</li>
          <li class="item">书名：遮天</li>
          <li class="item">书名：完美世界</li>
        </ul>
      ''';

      // 规则：.item@text##书名：
      // 移除前缀，保留书名
      final result = await analyzer.analyze('.item@text##书名：', testHtml);

      expect(result, isNotNull);
      expect(result, isList);
      expect(result, equals(['斗破苍穹', '遮天', '完美世界']));
    });

    test('should extract numbers from mixed text', () async {
      const testHtml = '''
        <div class="stats">
          <span class="views">阅读量：12345次</span>
        </div>
      ''';

      // 规则：.views@text##\\D
      // 移除所有非数字字符，保留数字
      final result = await analyzer.analyze('.views@text##\\D', testHtml);

      expect(result, equals('12345'));
    });

    test('should handle href attribute with CSS+## regex', () async {
      const testHtml = '''
        <div class="links">
          <a href="/book/12345/chapter/1">第一章</a>
        </div>
      ''';

      // 对齐 Legado：通过 replacement `$1` 提取捕获组
      final result = await analyzer.analyze(
        '.links@tag.a@href##.*/book/(\\d+)/.*##\$1',
        testHtml,
      );

      expect(result, equals('12345'));
    });

    test('should return original text when regex does not match', () async {
      const testHtml = '''
        <div class="author">张三</div>
      ''';

      // HTML中没有"作者："前缀，替换不会发生，返回原文本
      final result = await analyzer.analyze('.author@text##作者：', testHtml);

      expect(result, equals('张三'));
    });

    test(
      'should not treat capture group regex as implicit \$1 extraction',
      () async {
        const testHtml = '''
        <div class="novelcontent">
          <p>第1章 比武 (第1/3页)</p>
          <p>正文第一段。</p>
          <p>返回目录</p>
          <p>下一章</p>
        </div>
      ''';

        final result = await analyzer.analyze(
          r'.novelcontent@html##（本章未完，请点击下一页继续阅读）|(下|上)一章|返回目录|加入书签|(第|)[两一二三四五六七八九十百千万(楔子)\d]+.*?\(第\d+/\d+页\)',
          testHtml,
        );

        expect(result, isA<String>());
        final text = result as String;
        expect(text.trim(), isNotEmpty);
        expect(text, contains('正文第一段'));
        expect(text, isNot(contains('返回目录')));
      },
    );

    test('should extract multiple capture groups using ##\$2', () async {
      const testHtml = '''
        <div class="datetime">更新时间：2024-01-15 14:30:00</div>
      ''';

      // 提取时间部分（第2个捕获组）
      final result = await analyzer.analyze(
        '.datetime@text##更新时间：(\\d{4}-\\d{2}-\\d{2}) (\\d{2}:\\d{2}:\\d{2})##\$2',
        testHtml,
      );

      expect(result, equals('14:30:00'));
    });

    test('should work with class selector at index', () async {
      const testHtml = '''
        <div>
          <p class="info">作者：李四</p>
          <p class="info">分类：武侠</p>
        </div>
      ''';

      // 选择第一个.info元素并移除前缀
      final result = await analyzer.analyze('class.info.0@text##作者：', testHtml);

      expect(result, equals('李四'));
    });

    test('should handle complex nested CSS+## regex', () async {
      const testHtml = '''
        <div class="book-card">
          <div class="meta">
            <span class="status">状态：连载中 (已更新100章)</span>
          </div>
        </div>
      ''';

      // 提取章节数
      final result = await analyzer.analyze(
        'class.book-card@class.meta@class.status@text##.*已更新(\\d+)章.*##\$1',
        testHtml,
      );

      expect(result, equals('100'));
    });

    test('should extract when regex matches multiple times', () async {
      const testHtml = '''
        <div class="tags">标签：#玄幻 #热血 #爽文</div>
      ''';

      // 规则：`##...##$1###` → replaceFirst 模式：返回首个匹配片段替换后的结果
      final result = await analyzer.analyze(
        '.tags@text##标签：#(.+?)\\s##\$1###',
        testHtml,
      );

      expect(result, equals('玄幻'));
    });

    test('should handle edge case with empty capture group', () async {
      const testHtml = '''
        <div class="price">价格：免费</div>
      ''';

      // 规则尝试提取数字，但内容是"免费"
      // 正则不匹配，返回原文本
      final result = await analyzer.analyze('.price@text##价格：(\\d+)', testHtml);

      expect(result, equals('价格：免费'));
    });

    test('should work with greedy vs non-greedy quantifiers', () async {
      const testHtml = '''
        <div class="desc">简介：这是一本书，很好看，真的很好看</div>
      ''';

      // replaceFirst 模式 + 非贪婪匹配：提取第一个逗号前的内容
      final result = await analyzer.analyze(
        '.desc@text##简介：(.+?)，##\$1###',
        testHtml,
      );

      expect(result, equals('这是一本书'));
    });

    test('should handle special regex characters', () async {
      const testHtml = '''
        <div class="url">访问：https://example.com/book?id=123</div>
      ''';

      // 提取URL参数
      final result = await analyzer.analyze(
        '.url@text##访问：https://[^/]+/.+\\?id=(\\d+)##\$1',
        testHtml,
      );

      expect(result, equals('123'));
    });

    test('should handle Chinese character regex', () async {
      const testHtml = '''
        <div class="location">地址：北京市朝阳区</div>
      ''';

      // 提取到"市"为止的中文
      final result = await analyzer.analyze(
        '.location@text##地址：([\\u4e00-\\u9fa5]+市).*##\$1###',
        testHtml,
      );

      expect(result, equals('北京市'));
    });
    test(r'expands Legacy $n references from previous capture lists', () {
      expect(
        analyzer.expandRegexGroupReferences(r'https://example.com/book/$2', [
          '<div>AB-42</div>',
          'AB',
          '42',
        ]),
        'https://example.com/book/42',
      );
      expect(
        analyzer.expandRegexGroupReferences('prefix\$3', ['match', 'value']),
        r'prefix$3',
      );
    });

    test(
      'Legacy allInOne Regex supports chained stages and capture groups',
      () {
        final firstMatch = analyzer.analyzeLegacyAllInOneSync(
          r':([A-Z]+)-(\d+)',
          'AB-12',
        );
        final allMatches = analyzer.analyzeLegacyAllInOneSync(
          r':([A-Z]+)-(\d+)',
          'AB-12 CD-34',
          allMatches: true,
        );
        final chained = analyzer.analyzeLegacyAllInOneSync(
          r':Chapter\s+(\d+)&&\d+',
          'Chapter 12',
        );
        final leadingWhitespace = analyzer.analyzeLegacyAllInOneSync(
          ' \n :  (AB)',
          '  AB',
        );

        expect(firstMatch, ['AB-12', 'AB', '12']);
        expect(allMatches, [
          ['AB-12', 'AB', '12'],
          ['CD-34', 'CD', '34'],
        ]);
        expect(chained, ['12']);
        expect(leadingWhitespace, ['  AB', 'AB']);
      },
    );
    test('allInOne Regex keeps multiple intermediate match boundaries', () {
      final results = analyzer.analyzeLegacyAllInOneSync(
        r':<row id="(\d+)">.*?</row>&&id="(\d+)"',
        '<row id="1">one</row><row id="2">two</row>',
        allMatches: true,
      );

      expect(results, [
        ['id="1"', '1'],
        ['id="2"', '2'],
      ]);
    });
  });
}
