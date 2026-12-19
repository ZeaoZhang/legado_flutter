@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_rule_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BookSourceRuleEngine - 空列表占位符防御', () {
    test('executeSearchRule 不应把空 List 变成 "[]"/拼成 /[] URL', () async {
      const html = '''
<!doctype html>
<html>
  <body>
    <dl>
      <dt><a href="" title="Test Book">Test Book</a></dt>
      <dd class="book_other">作者：<span>Test Author</span></dd>
    </dl>
  </body>
</html>
''';

      final ruleSearch = <String, dynamic>{
        'bookList': 'dl',
        'name': 'a@title',
        'author': '.book_other span@text',
        // 选择器不匹配 -> RuleAnalyzer 可能返回空 List；历史逻辑会 toString() 成 "[]"
        'bookUrl': 'a.missing@href',
      };

      final context = RuleExecutionContext(
        html: html,
        // 带路径的 baseUrl 用于验证历史错误拼接（/[]）
        baseUrl: 'https://www.17bxwx.com/shuku/0_0_0_1.html',
        ruleType: RuleType.search,
      );

      final result = await BookSourceRuleEngine.instance.executeSearchRule(
        ruleSearch,
        context,
      );

      expect(result.success, isTrue, reason: result.error);
      expect(result.result, isA<List>());

      final list = result.result as List;
      expect(list, isNotEmpty);

      final first = list.first as Map;
      expect(first['name'], equals('Test Book'));
      expect((first['bookUrl'] as String?) ?? '', isEmpty);
    });
  });
}
