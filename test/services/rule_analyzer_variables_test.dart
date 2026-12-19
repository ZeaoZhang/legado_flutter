@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试规则解析器中的@put/@get变量系统
void main() {
  // 初始化Flutter绑定（JS引擎需要）
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer @put/@get Variable System Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('should store variable with @put', () async {
      const testHtml = '''
        <div class="book">
          <span class="id">12345</span>
        </div>
      ''';

      // 使用@put存储变量
      await analyzer.analyze('.id@text@put:{bookId}', testHtml);

      // 通过公共API验证变量已存储
      expect(analyzer.getVariable('bookId'), equals('12345'));
    });

    test('should store multiple variables separately', () async {
      const testHtml = '''
        <div class="info">
          <span class="book-id">98765</span>
          <span class="chapter">100</span>
        </div>
      ''';

      // 存储多个变量
      await analyzer.analyze('.book-id@text@put:{bookId}', testHtml);
      await analyzer.analyze('.chapter@text@put:{chapterNum}', testHtml);

      // 验证两个变量都存储了
      expect(analyzer.getVariable('bookId'), equals('98765'));
      expect(analyzer.getVariable('chapterNum'), equals('100'));
    });

    test('should use putVariable API to store variable', () async {
      analyzer.putVariable('title', '斗破苍穹');
      analyzer.putVariable('author', '天蚕土豆');

      expect(analyzer.getVariable('title'), equals('斗破苍穹'));
      expect(analyzer.getVariable('author'), equals('天蚕土豆'));
    });

    test('should clear all variables', () async {
      analyzer.putVariable('var1', 'value1');
      analyzer.putVariable('var2', 'value2');
      analyzer.putVariable('var3', 'value3');

      expect(analyzer.getVariable('var1'), equals('value1'));
      expect(analyzer.getVariable('var2'), equals('value2'));

      // 清除所有变量
      analyzer.clearVariables();

      expect(analyzer.getVariable('var1'), isNull);
      expect(analyzer.getVariable('var2'), isNull);
      expect(analyzer.getVariable('var3'), isNull);
    });

    test('should return null for non-existent variable', () async {
      expect(analyzer.getVariable('nonExistentVar'), isNull);
    });

    test('should persist variables across multiple rule executions', () async {
      const testHtml1 = '<div class="id">99999</div>';
      const testHtml2 = '<div class="url">/book/detail</div>';

      // 第一次规则执行：存储变量
      await analyzer.analyze('.id@text@put:{bookId}', testHtml1);

      // 第二次规则执行：使用不同的HTML
      await analyzer.analyze('.url@text', testHtml2);

      // 变量应该仍然存在
      expect(analyzer.getVariable('bookId'), equals('99999'));
    });

    test('should work with CSS+## regex and @put together', () async {
      const testHtml = '''
        <div class="price-info">价格：￥99.50元</div>
      ''';

      // 使用CSS+##提取价格并存储
      await analyzer.analyze('.price-info@text##￥(.+)元@put:{price}', testHtml);

      expect(analyzer.getVariable('price'), equals('99.50'));
    });

    test('should work with CSS+<js> and @put together', () async {
      const testHtml = '''
        <div class="discount">8折</div>
      ''';

      // 使用CSS+<js>处理并存储
      await analyzer.analyze(
        '.discount@text<js>parseInt(result) * 10</js>@put:{discountPercent}',
        testHtml,
      );

      expect(analyzer.getVariable('discountPercent'), equals('80'));
    });

    test('should store variable when @put is used with CSS selector', () async {
      const testHtml = '''
        <div class="chapter-item">
          <a href="/chapter/123">第一章</a>
        </div>
      ''';

      // 提取章节ID并存储
      await analyzer.analyze(
        '.chapter-item@tag.a@href##/chapter/(\\d+)@put:{chapterId}',
        testHtml,
      );

      expect(analyzer.getVariable('chapterId'), equals('123'));
    });

    test('should store multiple variables from complex HTML', () async {
      const testHtml = '''
        <div class="book-card">
          <span class="book-id">888</span>
          <span class="book-name">遮天</span>
          <span class="author-id">999</span>
        </div>
      ''';

      // 提取多个变量
      await analyzer.analyze('.book-id@text@put:{bookId}', testHtml);
      await analyzer.analyze('.book-name@text@put:{bookName}', testHtml);
      await analyzer.analyze('.author-id@text@put:{authorId}', testHtml);

      // 验证所有变量
      expect(analyzer.getVariable('bookId'), equals('888'));
      expect(analyzer.getVariable('bookName'), equals('遮天'));
      expect(analyzer.getVariable('authorId'), equals('999'));
    });

    test('should not store variable when @put rule extracts nothing', () async {
      const testHtml = '<div class="empty"></div>';

      final result = await analyzer.analyze(
        '.non-existent@text@put:{someVar}',
        testHtml,
      );

      // CSS选择器找不到元素，应该返回[]
      expect(result, equals([]));
      // 变量不应该被设置
      expect(analyzer.getVariable('someVar'), isNull);
    });

    test('should handle variable with empty value', () async {
      // 设置一个空字符串变量
      analyzer.putVariable('emptyVar', '');

      expect(analyzer.getVariable('emptyVar'), equals(''));
    });

    test('should overwrite variable with same key', () async {
      const testHtml1 = '<div class="id">111</div>';
      const testHtml2 = '<div class="id">222</div>';

      // 第一次设置
      await analyzer.analyze('.id@text@put:{bookId}', testHtml1);
      expect(analyzer.getVariable('bookId'), equals('111'));

      // 第二次设置，应该覆盖
      await analyzer.analyze('.id@text@put:{bookId}', testHtml2);
      expect(analyzer.getVariable('bookId'), equals('222'));
    });
  });
}
