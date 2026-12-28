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

    test('文档、嵌套元素和集合的 select 支持 @css: 前缀', () async {
      const html =
          '<div class="group"><a>one</a></div>'
          '<div class="group"><a>two</a></div><a>outside</a>';
      final result = await analyzer.analyze(r'''@js:
        var doc = org.jsoup.Jsoup.parse(result);
        var groups = doc.select('.group');
        [doc.select('@css:a').text(),
         groups.first().select('@css:a').text(),
         groups.select('  @CSS: a  ').text()].join('|');
      ''', html);
      expect(result, 'one two outside|one|one two');
    });

    test('保留 SVG 属性的大小写并兼容 HTML 属性的大小写查询', () async {
      const html =
          '<svg></svg><svg viewBox="0 0 16 16"></svg>'
          '<a HREF="/a" DATA-EMPTY="">link</a>';
      final result = await analyzer.analyze(r'''@js:
        var doc = org.jsoup.Jsoup.parse(result);
        var icons = doc.select('svg');
        var icon = icons.get(1);
        var links = doc.select('a');
        var link = links.first();
        [icon.attr('viewBox'), icon.hasAttr('viewBox'), icon.hasAttr('viewbox'),
         icons.attr('viewBox'), link.attr('HREF'), link.hasAttr('HREF'),
         links.attr('HREF'), link.hasAttr('DATA-EMPTY'),
         link.hasAttr('missing')].join('|');
      ''', html);
      expect(result, '0 0 16 16|true|false|0 0 16 16|/a|true|/a|true|false');
    });

    test('按 data-id 选中指定分组，保留其余分组的独立顺序', () async {
      const html = '''
        <div class="groups">
          <div data-id="1"><a href="/b">第二章</a></div>
          <div data-id="0"><a href="/a">第一章</a></div>
        </div>''';
      final result = await analyzer.analyze(r'''@js:
        var groups = java.getElement('.groups > div');
        var titles = [];
        for(var i=0;i<groups.length;i++) {
          titles.push(groups.select(`[data-id=${i}] a`).text());
        }
        titles.join('|')''', html);
      expect(result, '第一章|第二章');
    });

    for (final method in ['getElement', 'getElements']) {
      test('$method 保留单个分组和空集合的 Elements 接口', () async {
        const html =
            '<div class="groups"><div data-id="0">'
            '<a href="/a">第一章</a></div></div>';
        final result = await analyzer.analyze('''@js:
          var groups = java.$method('.groups > div');
          var empty = java.$method('.missing');
          var titles = [];
          for (var i = 0; i < groups.length; i++) {
            titles.push(groups.select('[data-id="' + i + '"] a').text());
          }
          [groups.length, groups.size(), titles.join(','), groups.text(),
           groups.attr('data-id'), groups.first() === groups[0],
           groups.first().select('[data-id="0"]').length,
           empty.length, empty.first() === null, empty.text(),
           empty.attr('data-id'), empty.select('a').length].join('|');
        ''', html);
        expect(result, '1|1|第一章|第一章|0|true|1|0|true|||0');
      });
    }

    test('集合读取第一个有属性的元素并用空格连接文本', () async {
      const html =
          '<a>  one <b>and</b><br> two </a>'
          '<a data-id="">three</a><a data-id="last" href="/a">four</a>';
      final result = await analyzer.analyze(r'''@js:
        var links = java.getElement('a');
        [links.text(), links.attr('data-id'), links.attr('HREF'),
         links.first().text()].join('|');
      ''', html);
      expect(result, 'one and two three four||/a|one and two');
    });

    test('集合 select 去除同一节点的重复匹配，但保留内容相同的节点', () async {
      const html =
          '<div class="group"><div class="group">'
          '<a>同名</a><a>同名</a></div></div>';
      final result = await analyzer.analyze(r'''@js:
        var links = java.getElement('.group').select('a');
        [links.length, links.text(), links.select('body').length].join('|');
      ''', html);
      expect(result, '2|同名 同名|0');
    });

    test('冒号规则保留首个和全部正则捕获组的不同结构', () async {
      const html = '<p>ref:12 ref:34</p>';
      final result = await analyzer.analyze(r'''@js:
        var first = java.getElement(':ref:(\\d+)');
        var all = java.getElements(':ref:(\\d+)');
        [first[0], first[1], all.length, all[0][1], all[1][1],
         java.getElement(':missing') === null,
         java.getElements(':missing').length].join('|');
      ''', html);
      expect(result, 'ref:12|12|2|12|34|true|0');
    });

    test('显式传入卷标题元素时只提取卷标题', () async {
      const html = '<h3>序卷</h3><a href="/a">第一章</a>';
      final result = await analyzer.analyze(
        r'''@js:var title=java.getElements('h3').first();
        java.getString('text',title)''',
        html,
      );
      expect(result, '序卷');
    });

    test('getElements 可以按 @@ 前缀继续执行多段选择器', () async {
      const html = '<div id="list"><div><a href="/a">第一章</a></div></div>';
      final result = await analyzer.analyze(
        r'''@js:java.getElements('@@id.list@div').select('a').attr('href')''',
        html,
      );
      expect(result, '/a');
    });

    test('同步选择器和普通目录都能排除首个置顶章节', () async {
      const html = '<div id="list"><a>置顶</a><a>一</a><a>二</a></div>';
      final result = await analyzer.analyze(
        r'''@js:java.getElements('id.list@tag.a!0').text()''',
        html,
      );
      expect(result, '一 二');
      expect(await analyzer.analyze('id.list@tag.a!0@text', html), ['一', '二']);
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
      expect(text, '第一章 第二章');
    });
  });
}
