@Tags(['js'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试RuleAnalyzer的变量作用域和隔离性
///
/// 验证三个关键架构问题：
/// 1. 变量作用域污染 - 跨书籍/跨请求的变量隔离
/// 2. @get语义兼容性 - @get:{var}后续操作的正确处理
/// 3. 变量生命周期管理 - clearVariables()的调用时机
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer Variable Scope and Isolation Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    group('问题1: 变量作用域污染测试', () {
      test('连续解析两本书时变量应该隔离', () async {
        // 模拟第一本书的解析
        const book1Html = '''
          <meta property="og:novel:book_name" content="斗破苍穹">
          <meta property="og:novel:author" content="天蚕土豆">
        ''';

        // 执行第一本书的init规则
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content", a:"[property\$=author]@content"}',
          book1Html,
        );

        // 验证第一本书的变量
        expect(analyzer.getVariable('n'), equals('斗破苍穹'));
        expect(analyzer.getVariable('a'), equals('天蚕土豆'));

        // 模拟第二本书的解析（在没有清除变量的情况下）
        const book2Html = '''
          <meta property="og:novel:book_name" content="遮天">
          <meta property="og:novel:author" content="辰东">
        ''';

        // 执行第二本书的init规则
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content", a:"[property\$=author]@content"}',
          book2Html,
        );

        // 问题：第二本书的变量会覆盖第一本书的变量
        // 但如果没有正确隔离，可能会出现混乱
        expect(analyzer.getVariable('n'), equals('遮天'));
        expect(analyzer.getVariable('a'), equals('辰东'));

        debugPrint('[SCOPE TEST] 当前实现：变量会被覆盖，但没有自动隔离机制');
      });

      test('使用clearVariables()应该能隔离不同书籍的变量', () async {
        // 第一本书
        const book1Html = '<meta property="og:novel:book_name" content="第一本书">';
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content"}',
          book1Html,
        );
        expect(analyzer.getVariable('n'), equals('第一本书'));

        // 清除变量（模拟正确的隔离策略）
        analyzer.clearVariables();

        // 第二本书
        const book2Html = '<meta property="og:novel:book_name" content="第二本书">';

        // 在第二本书中使用@get，如果没有先@put，应该返回null或原样
        await analyzer.analyze('@get:{n}', book2Html);

        // 由于已清除变量，@get:{n}应该无法获取到值
        expect(analyzer.getVariable('n'), isNull);

        debugPrint('[SCOPE TEST] clearVariables()后，变量已被正确清除');
      });

      test('模拟BookSourceEngine场景：连续getBookInfo两本书', () async {
        // 模拟场景：用户搜索"斗破苍穹"，点击第一本书查看详情
        const book1DetailHtml = '''
          <meta property="og:novel:book_name" content="斗破苍穹之无上之境">
          <meta property="og:novel:author" content="夜雨闻铃0">
        ''';

        // 第一本书的init + name规则
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content"}',
          book1DetailHtml,
        );
        final book1Name = await analyzer.analyze('@get:{n}', book1DetailHtml);
        expect(book1Name, equals('斗破苍穹之无上之境'));

        // 用户返回搜索结果，点击第二本书
        // 问题：如果没有清除变量，第二本书可能会混入第一本书的数据
        const book2DetailHtml = '''
          <meta property="og:novel:book_name" content="斗破苍穹之雷霆震碎">
          <meta property="og:novel:author" content="一贫如洗羊羊">
        ''';

        // 没有清除变量的情况下，解析第二本书
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content"}',
          book2DetailHtml,
        );
        final book2Name = await analyzer.analyze('@get:{n}', book2DetailHtml);

        // 第二本书应该是新的书名，不是第一本
        expect(book2Name, equals('斗破苍穹之雷霆震碎'));
        expect(book2Name, isNot(equals('斗破苍穹之无上之境')));

        debugPrint('[SCOPE TEST] 连续解析场景：变量被正确覆盖，但缺乏自动隔离');
      });
    });

    group('问题2: @get语义兼容性测试', () {
      test('纯@get规则应该直接返回变量值', () async {
        const html = '<div>dummy</div>';

        // 先设置变量
        analyzer.putVariable('bookName', '斗破苍穹');

        // 纯@get规则
        final result = await analyzer.analyze('@get:{bookName}', html);

        expect(result, equals('斗破苍穹'));
        debugPrint('[SEMANTIC TEST] 纯@get规则正常工作');
      });

      test('@get后接@text的组合规则（潜在问题场景）', () async {
        const html = '''
          <div class="title">
            <span>书名标题</span>
          </div>
        ''';

        // 设置变量为CSS选择器规则（而不是值）
        // 这模拟了某些书源可能存在的用法
        analyzer.putVariable('titleRule', '.title@span@text');

        // 如果书源规则是：name: @get:{titleRule}
        // 期望：应该执行.title@span@text规则，而不是把"titleRule"当作CSS选择器
        final result1 = await analyzer.analyze('@get:{titleRule}', html);

        // 当前实现：@get:{titleRule}会被替换成".title@span@text"
        // 然后这个字符串会被当作CSS规则执行吗？
        debugPrint('[SEMANTIC TEST] @get返回值: $result1');

        // 更复杂的场景：@get:{var}@text
        analyzer.putVariable('n', '斗破苍穹');

        // 如果规则是：name: @get:{n}@text
        // @get:{n}替换后变成：斗破苍穹@text
        // 这会被当作CSS选择器执行，结果会是什么？
        final result2 = await analyzer.analyze('@get:{n}@text', html);

        debugPrint('[SEMANTIC TEST] @get:{n}@text返回值: $result2');
        debugPrint('[SEMANTIC TEST] 类型: ${result2.runtimeType}');

        // 如果result2是[]或null，说明"斗破苍穹@text"被当作CSS选择器执行了
        // 这可能是问题2所指的语义差异
      });

      test('验证@put存储的是计算值还是规则字符串', () async {
        const html = '<div class="name">测试书名</div>';

        // 使用@put存储一个规则的执行结果
        await analyzer.analyze('.name@text@put:{n}', html);

        final storedValue = analyzer.getVariable('n');
        expect(storedValue, equals('测试书名'));

        // 当前实现：@put存储的是"计算值"（测试书名）
        // Android Legado可能存储的是"规则字符串"（.name@text）
        debugPrint('[SEMANTIC TEST] @put存储的是：计算值');
        debugPrint('[SEMANTIC TEST] 存储内容: $storedValue');
      });
    });

    group('问题3: 变量生命周期管理', () {
      test('同一RuleAnalyzer实例中的变量持久化（当前行为）', () async {
        const html1 = '<div class="id">12345</div>';
        await analyzer.analyze('.id@text@put:{bookId}', html1);

        const html2 = '<div class="url">/book/detail</div>';
        await analyzer.analyze('.url@text', html2);

        // 变量应该仍然存在（当前实现）
        expect(analyzer.getVariable('bookId'), equals('12345'));

        debugPrint('[LIFECYCLE TEST] 变量在多次analyze()调用间持久化');
      });

      test('clearVariables()应该清除所有变量', () async {
        analyzer.putVariable('var1', 'value1');
        analyzer.putVariable('var2', 'value2');
        analyzer.putVariable('var3', 'value3');

        expect(analyzer.getVariable('var1'), isNotNull);
        expect(analyzer.getVariable('var2'), isNotNull);
        expect(analyzer.getVariable('var3'), isNotNull);

        analyzer.clearVariables();

        expect(analyzer.getVariable('var1'), isNull);
        expect(analyzer.getVariable('var2'), isNull);
        expect(analyzer.getVariable('var3'), isNull);

        debugPrint('[LIFECYCLE TEST] clearVariables()正确清除所有变量');
      });

      test('建议的生命周期：每次高层管线调用前清除变量', () async {
        // 模拟第一次getBookInfo调用
        const book1Html = '<meta property="og:novel:book_name" content="书1">';
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content"}',
          book1Html,
        );
        expect(analyzer.getVariable('n'), equals('书1'));

        // 模拟BookSourceEngine在getBookInfo开始时调用clearVariables()
        analyzer.clearVariables();

        // 模拟第二次getBookInfo调用
        const book2Html = '<meta property="og:novel:book_name" content="书2">';
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content"}',
          book2Html,
        );
        expect(analyzer.getVariable('n'), equals('书2'));

        // 验证：第二本书的变量没有受第一本书影响
        expect(analyzer.getVariable('n'), isNot(equals('书1')));

        debugPrint('[LIFECYCLE TEST] 建议方案：每次高层调用前clearVariables()');
      });
    });

    group('综合场景测试', () {
      test('完整的书籍详情解析流程（含init + 多字段@get）', () async {
        const bookInfoHtml = '''
          <html>
            <head>
              <meta property="og:novel:book_name" content="完美世界">
              <meta property="og:novel:author" content="辰东">
              <meta property="og:novel:category" content="玄幻">
            </head>
          </html>
        ''';

        // 清除之前的变量（模拟新请求）
        analyzer.clearVariables();

        // 执行init规则
        await analyzer.analyze(
          '@put:{n:"[property\$=book_name]@content", a:"[property\$=author]@content", k:"[property\$=category]@content"}',
          bookInfoHtml,
        );

        // 验证所有变量都已存储
        expect(analyzer.getVariable('n'), equals('完美世界'));
        expect(analyzer.getVariable('a'), equals('辰东'));
        expect(analyzer.getVariable('k'), equals('玄幻'));

        // 使用@get提取字段
        final name = await analyzer.analyze('@get:{n}', bookInfoHtml);
        final author = await analyzer.analyze('@get:{a}', bookInfoHtml);
        final kind = await analyzer.analyze('@get:{k}', bookInfoHtml);

        expect(name, equals('完美世界'));
        expect(author, equals('辰东'));
        expect(kind, equals('玄幻'));

        debugPrint('[INTEGRATION TEST] 完整流程正常工作');
      });

      test('模拟多书源搜索场景（变量污染风险）', () async {
        // 书源A的搜索结果
        const sourceAHtml = '<div class="result">书源A的搜索结果</div>';
        await analyzer.analyze('.result@text@put:{searchResult}', sourceAHtml);
        expect(analyzer.getVariable('searchResult'), equals('书源A的搜索结果'));

        // 如果不清除变量，切换到书源B
        const sourceBHtml = '<div class="item">书源B的搜索结果</div>';
        // 注意：书源B使用不同的CSS选择器，但变量名相同
        await analyzer.analyze('.item@text@put:{searchResult}', sourceBHtml);

        // 验证：书源B的变量覆盖了书源A
        expect(analyzer.getVariable('searchResult'), equals('书源B的搜索结果'));

        // 但如果书源B的HTML中不包含.item元素呢？
        const sourceBHtmlEmpty = '<div>无结果</div>';
        final emptyResult = await analyzer.analyze(
          '.item@text@put:{searchResult}',
          sourceBHtmlEmpty,
        );

        debugPrint(
          '[INTEGRATION TEST] 空结果时变量状态: ${analyzer.getVariable("searchResult")}',
        );
        debugPrint('[INTEGRATION TEST] 分析结果: $emptyResult');

        // 期望：如果没找到元素，变量不应该被设置（或保持之前的值）
        // 实际可能的问题：变量可能仍是"书源B的搜索结果"
      });
    });
  });
}
