@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  // JS 引擎依赖 Flutter binding
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer JS Elements 兼容层', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('应支持 Elements 作为 result：sort + attr + 后续 CSS 提取', () async {
      const html = '''
<ul id="catalog">
  <li data-num="2"><a href="/c2">第二章</a></li>
  <li data-num="1"><a href="/c1">第一章</a></li>
</ul>
''';

      const rule = '''
#catalog li
@js:
result.sort((a, b) => +a.attr('data-num') - +b.attr('data-num'));
result;
''';

      final result = await analyzer.analyze(rule, html);
      expect(result, isA<List>());

      final list = result as List;
      expect(list.length, equals(2));

      expect(list[0], isA<Map>());
      final first = list[0] as Map;
      expect(first['attrs'], isA<Map>());
      expect((first['attrs'] as Map)['data-num'], equals('1'));

      final firstTitle = await analyzer.analyze('a@text', first);
      expect(firstTitle, equals('第一章'));
    });

    test('文档和嵌套元素的 select 不将 tag.foo 解释为 Legado 标签规则', () async {
      const html = '<div><tag class="foo">CSS</tag><foo>Legado</foo></div>';
      final result = await analyzer.analyze(
        r'''@js:var doc = org.jsoup.Jsoup.parse(result);
        [doc.select('tag.foo').text(),
         doc.select('div').get(0).select('tag.foo').text(),
         java.getElements('tag.foo').text()].join('|');''',
        html,
      );
      expect(result, 'CSS|CSS|Legado');
    });

    test('应支持 org.jsoup.Jsoup.parse + select + size/text', () async {
      const html = '''
<div id="catalog">
  <a href="/c1">第一章</a>
  <a href="/c2">第二章</a>
</div>
''';

      final size = await analyzer.analyze(
        r"@js:org.jsoup.Jsoup.parse(result).select('#catalog a').size();",
        html,
      );
      expect(size, equals(2));

      final text = await analyzer.analyze(
        r"@js:org.jsoup.Jsoup.parse(result).select('#catalog a').text();",
        html,
      );
      expect(text.toString(), contains('第一章'));
      expect(text.toString(), contains('第二章'));
    });
  });
}
