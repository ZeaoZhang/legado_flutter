@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试规则解析器中的索引提取功能
void main() {
  group('RuleAnalyzer Index Parsing Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('should parse class.xxx.0 correctly', () async {
      // 这是导致错误的规则
      const testHtml = '''
        <div class="cnt">
          <div class="tit">
            <a href="/book/1">Book 1</a>
            <a href="/book/2">Book 2</a>
          </div>
        </div>
      ''';

      // 规则：class.cnt.0@class.tit.0@tag.a.0@href
      // 应该解析为：
      // 1. 选择 .cnt 元素的第0个
      // 2. 在其中选择 .tit 元素的第0个
      // 3. 在其中选择 a 元素的第0个
      // 4. 获取 href 属性

      final result = await analyzer.analyze(
        'class.cnt.0@class.tit.0@tag.a.0@href',
        testHtml,
      );

      expect(result, isNotNull);
      expect(result, equals('/book/1'));
    });

    test('should parse tag.xxx.0 correctly', () async {
      const testHtml = '''
        <div>
          <h3><a href="/link1">Link 1</a></h3>
          <h3><a href="/link2">Link 2</a></h3>
        </div>
      ''';

      // 规则：tag.h3.0@tag.a.0@text
      final result = await analyzer.analyze('tag.h3.0@tag.a.0@text', testHtml);

      expect(result, equals('Link 1'));
    });

    test('should parse id.xxx.0 correctly', () async {
      const testHtml = '''
        <div id="main">
          <span>Item 1</span>
          <span>Item 2</span>
        </div>
        <div id="main">
          <span>Item 3</span>
        </div>
      ''';

      // 规则：id.main.0@tag.span.0@text
      final result = await analyzer.analyze(
        'id.main.0@tag.span.0@text',
        testHtml,
      );

      expect(result, equals('Item 1'));
    });

    test('should parse multiple indices in chain', () async {
      const testHtml = '''
        <ol>
          <li>
            <h3><a href="/book/1">Book 1</a></h3>
            <h3><a href="/book/2">Book 2</a></h3>
          </li>
          <li>
            <h3><a href="/book/3">Book 3</a></h3>
          </li>
        </ol>
      ''';

      // 规则：tag.ol@tag.li.0@tag.h3.1@tag.a@href
      // 选择第0个li，其中的第1个h3，里面的a的href
      final result = await analyzer.analyze(
        'tag.ol@tag.li.0@tag.h3.1@tag.a@href',
        testHtml,
      );

      expect(result, equals('/book/2'));
    });

    test('should handle class without index', () async {
      const testHtml = '''
        <div class="book">
          <div class="title">Book Title</div>
        </div>
      ''';

      // 规则：class.book@class.title@text
      final result = await analyzer.analyze(
        'class.book@class.title@text',
        testHtml,
      );

      expect(result, equals('Book Title'));
    });

    test('should handle mixed selectors with indices', () async {
      const testHtml = '''
        <div class="container">
          <div class="item">
            <h3 id="title1">Title 1</h3>
            <h3 id="title2">Title 2</h3>
          </div>
          <div class="item">
            <h3 id="title3">Title 3</h3>
          </div>
        </div>
      ''';

      // 规则：class.container@class.item.0@id.title2@text
      final result = await analyzer.analyze(
        'class.container@class.item.0@id.title2@text',
        testHtml,
      );

      expect(result, equals('Title 2'));
    });

    test('should handle complex ciweimao-like structure', () async {
      const testHtml = '''
        <ol>
          <li>
            <img src="/cover1.jpg" />
            <h3><a href="/book/100">Book Title</a></h3>
            <p>小说作者：Author Name</p>
          </li>
        </ol>
      ''';

      // 测试提取书名
      final nameResult = await analyzer.analyze(
        'tag.ol@tag.li.0@tag.h3@tag.a@text',
        testHtml,
      );
      expect(nameResult, equals('Book Title'));

      // 测试提取书籍URL
      final urlResult = await analyzer.analyze(
        'tag.ol@tag.li.0@tag.h3@tag.a@href',
        testHtml,
      );
      expect(urlResult, equals('/book/100'));

      // 测试提取封面
      final coverResult = await analyzer.analyze(
        'tag.ol@tag.li.0@tag.img@src',
        testHtml,
      );
      expect(coverResult, equals('/cover1.jpg'));
    });
  });
}
