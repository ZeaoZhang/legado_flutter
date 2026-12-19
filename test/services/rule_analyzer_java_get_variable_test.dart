@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试 Dart putVariable 与 JS java.get 的变量桥接
/// 这是针对 UC小说书源无法获取章节列表问题的回归测试
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer java.get variable bridge', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('java.get reads putVariable values', () async {
      // 通过 Dart API 设置变量
      analyzer.putVariable('bid', '17745');

      // 通过 JS java.get() 读取变量
      final result = await analyzer.analyze("<js>java.get('bid')</js>", '');
      expect(result.toString(), equals('17745'));
    });

    test('java.get reads @put values', () async {
      // 通过 @put 规则存储变量
      const html = '<span class="id">123456</span>';
      await analyzer.analyze('.id@text@put:{bid}', html);

      // 通过 JS java.get() 读取变量
      final result = await analyzer.analyze("<js>java.get('bid')</js>", '');
      expect(result.toString(), equals('123456'));
    });

    test('java.get returns empty string for non-existent key', () async {
      // 读取不存在的变量应返回空字符串
      final result = await analyzer.analyze(
        "<js>java.get('nonExistentKey')</js>",
        '',
      );
      expect(result.toString(), equals(''));
    });

    test('java.get reads multiple variables correctly', () async {
      // 设置多个变量
      analyzer.putVariable('bookId', '7866495');
      analyzer.putVariable('sourceId', 'uc_xiaoshuo');
      analyzer.putVariable('timestamp', '1704585600');

      // 读取并验证
      final bookIdResult = await analyzer.analyze(
        "<js>java.get('bookId')</js>",
        '',
      );
      final sourceIdResult = await analyzer.analyze(
        "<js>java.get('sourceId')</js>",
        '',
      );
      final timestampResult = await analyzer.analyze(
        "<js>java.get('timestamp')</js>",
        '',
      );

      expect(bookIdResult.toString(), equals('7866495'));
      expect(sourceIdResult.toString(), equals('uc_xiaoshuo'));
      expect(timestampResult.toString(), equals('1704585600'));
    });

    test('java.get reads variable with special characters', () async {
      // 测试包含特殊字符的变量值
      analyzer.putVariable('url', 'https://example.com/book?id=123&chapter=1');
      analyzer.putVariable('title', '斗破苍穹');

      final urlResult = await analyzer.analyze("<js>java.get('url')</js>", '');
      final titleResult = await analyzer.analyze(
        "<js>java.get('title')</js>",
        '',
      );

      expect(
        urlResult.toString(),
        equals('https://example.com/book?id=123&chapter=1'),
      );
      expect(titleResult.toString(), equals('斗破苍穹'));
    });

    test('complex JS rule using java.get to build URL', () async {
      // 模拟 UC小说书源的实际场景
      analyzer.putVariable('bid', '7866495');
      analyzer.putVariable('sign', 'abc123');

      // 模拟 init 规则中使用 java.get 构建 API URL
      const jsRule = '''<js>
        var bid = java.get('bid');
        var sign = java.get('sign');
        'https://api.example.com/book/' + bid + '?sign=' + sign;
      </js>''';

      final result = await analyzer.analyze(jsRule, '');
      expect(
        result.toString(),
        equals('https://api.example.com/book/7866495?sign=abc123'),
      );
    });
  });

  group('RuleAnalyzer variable isolation', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('clearVariables clears JS side variables', () async {
      // 设置变量
      analyzer.putVariable('bid', '12345');

      // 验证变量已设置
      var result = await analyzer.analyze("<js>java.get('bid')</js>", '');
      expect(result.toString(), equals('12345'));

      // 清空变量
      analyzer.clearVariables();

      // 验证 JS 侧也被清空
      result = await analyzer.analyze("<js>java.get('bid')</js>", '');
      expect(result.toString(), equals(''));
    });

    test('sequential executions do not pollute each other', () async {
      // 第一次执行：设置变量 A
      analyzer.putVariable('varA', 'valueA');
      var result = await analyzer.analyze("<js>java.get('varA')</js>", '');
      expect(result.toString(), equals('valueA'));

      // 清空并设置不同变量 B
      analyzer.clearVariables();
      analyzer.putVariable('varB', 'valueB');

      // 验证 varA 不再存在
      result = await analyzer.analyze("<js>java.get('varA')</js>", '');
      expect(result.toString(), equals(''));

      // 验证 varB 存在
      result = await analyzer.analyze("<js>java.get('varB')</js>", '');
      expect(result.toString(), equals('valueB'));
    });

    test('different analyzer instances are isolated', () async {
      // 第一个 analyzer 设置变量
      analyzer.putVariable('key', 'value1');

      // 第二个独立的 analyzer
      final analyzer2 = RuleAnalyzer();
      analyzer2.putVariable('key', 'value2');

      // 各自读取，应该独立
      final result1 = await analyzer.analyze("<js>java.get('key')</js>", '');
      final result2 = await analyzer2.analyze("<js>java.get('key')</js>", '');

      expect(result1.toString(), equals('value1'));
      expect(result2.toString(), equals('value2'));
    });

    test('java.put persists across JS executions', () async {
      // java.put 设置的值应能跨 JS 执行持久化（对齐 Legado Android 行为）
      await analyzer.analyze("<js>java.put('jsVar', 'jsValue')</js>", '');

      // 验证 Dart 侧已同步变量
      expect(analyzer.getVariable('jsVar'), equals('jsValue'));

      // 下一次 JS 执行时，java.get 仍能读到
      final result = await analyzer.analyze("<js>java.get('jsVar')</js>", '');
      expect(result.toString(), equals('jsValue'));

      // clearVariables 后，变量被清空
      analyzer.clearVariables();
      final cleared = await analyzer.analyze("<js>java.get('jsVar')</js>", '');
      expect(cleared.toString(), equals(''));
    });

    test('Dart putVariable persists across JS executions', () async {
      // Dart 侧 putVariable 的值可以跨 JS 执行持久化
      analyzer.putVariable('dartVar', 'dartValue');

      // 第一次 JS 执行
      var result = await analyzer.analyze("<js>java.get('dartVar')</js>", '');
      expect(result.toString(), equals('dartValue'));

      // 第二次 JS 执行，仍然可以读到
      result = await analyzer.analyze("<js>java.get('dartVar')</js>", '');
      expect(result.toString(), equals('dartValue'));
    });
  });
}
