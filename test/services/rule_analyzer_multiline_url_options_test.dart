@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer 多行 URL 选项与 class 规则兼容', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
      analyzer.clearVariables();
    });

    test('多行 url,{...} 规则不应被按换行拆分', () async {
      const rule = '''
https://example.com/api,{
  "method": "POST",
  "body": "id={{1}}&page=1"
}
''';

      final result = await analyzer.analyze(
        rule,
        '<html><body>ok</body></html>',
        baseUrl: 'https://example.com/book/1.html',
      );

      expect(result, isA<String>());
      final value = result as String;
      expect(value, contains('https://example.com/api,{'));
      expect(value, contains('"method": "POST"'));
      expect(value, contains('"body": "id=1&page=1"'));
    });

    test('漫漫漫画 tocUrl 模板应生成目录 API URL 并写入变量', () async {
      const rule = '''
https://www.manmanapp.com/works/comic-list-ajax.html,{
"method": "POST",
"body": "id={{java.put('page',1);result=baseUrl.match(/(\\d+)\\.html/)[1];java.put('id',result)}}&sort=1&page=1"}
''';

      final result = await analyzer.analyze(
        rule,
        '<html><body>ok</body></html>',
        baseUrl: 'https://www.manmanapp.com/comic-1403734.html',
      );

      expect(result, isA<String>());
      final value = result as String;
      expect(
        value,
        contains('https://www.manmanapp.com/works/comic-list-ajax.html,{'),
      );
      expect(value, contains('id=1403734&sort=1&page=1'));
      expect(analyzer.getVariable('id'), equals('1403734'));
      expect(analyzer.getVariable('page'), equals('1'));
    });

    test('class. 多类名应支持空格与 tab 混排', () async {
      const html = '''
<div class="fengtui fengtui_top cf">
  <dl>周榜1</dl>
  <dl>周榜2</dl>
</div>
''';

      final result = await analyzer.analyze(
        'class.fengtui \tfengtui_top  cf@dl||class.fengtui@dl',
        html,
        baseUrl: 'https://www.zztxt.net/paihangbang',
      );

      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });
  });
}
