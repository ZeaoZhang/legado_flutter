import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('high-level RuleAnalyzer keeps && inside JSONPath filters', () async {
    final analyzer = RuleAnalyzer();
    final content = <String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{'active': true, 'visible': true, 'name': 'match'},
        <String, dynamic>{'active': true, 'visible': false, 'name': 'skip'},
      ],
      'fallback': 'fallback',
    };

    final result = await analyzer.analyze(
      r'$.items[?(@.active && @.visible)]&&$.fallback',
      content,
    );

    expect(result, isA<List<dynamic>>());
    final values = result as List<dynamic>;
    expect(values, hasLength(2));
    expect(values.first, containsPair('name', 'match'));
    expect(values.last, 'fallback');
  });

  test('high-level CSS splitter keeps quoted logical operators', () async {
    final analyzer = RuleAnalyzer();

    final result = await analyzer.analyze(
      'a[data-v="x||y"]@text',
      '<a data-v="x||y">matched</a><a data-v="x">wrong</a>',
    );

    expect(result, 'matched');
  });

  test('high-level CSS route applies nth-child per parent', () async {
    final analyzer = RuleAnalyzer();
    const html = '''
      <ul><li class="other">A1</li><li class="chapter">A2</li></ul>
      <ul><li class="other">B1</li><li class="chapter">B2</li></ul>
    ''';

    final result = await analyzer.analyze(
      '@CSS:ul > li.chapter:nth-child(2)@text',
      html,
    );

    expect(result, ['A2', 'B2']);
  });

  test('high-level CSS route keeps ancestor pseudo scope', () async {
    final analyzer = RuleAnalyzer();
    const html = '''
      <section><a>first</a></section>
      <section><a>second</a></section>
    ''';

    final result = await analyzer.analyze(
      '@CSS:section:first-child a@text',
      html,
    );
    final elementResult = await analyzer.analyze(
      'section:first-child a@text',
      html_parser.parse(html).documentElement!,
    );

    expect(result, 'first');
    expect(elementResult, 'first');
  });

  test('high-level :matches and nth-child pseudo classes compose', () async {
    final analyzer = RuleAnalyzer();
    const html = '<ul><li>first</li><li>chapter two</li><li>third</li></ul>';

    final result = await analyzer.analyze(
      '@CSS:li:nth-child(2):matches(chapter)@text',
      html,
    );

    expect(result, 'chapter two');
  });

  test('high-level textNodes stay grouped and html/all aggregate', () async {
    final analyzer = RuleAnalyzer();
    const html = '<p>A<b>x</b>B</p><p>C<i>y</i>D</p>';
    const combinedHtml = '<p>A<b>x</b>B</p>\n<p>C<i>y</i>D</p>';

    expect(await analyzer.analyze('p@textNodes', html), ['A\nB', 'C\nD']);
    expect(await analyzer.analyze('p@html', html), combinedHtml);
    expect(await analyzer.analyze('p@all', html), combinedHtml);
  });

  test('high-level Jsoup contains and containsOwn selectors', () async {
    final analyzer = RuleAnalyzer();
    const html = '<div>目录<span>inside</span></div><p>章节</p>';
    final body = html_parser.parse(html).body!;

    expect(
      analyzer.querySelectorAllWithJsoupExtensions(
        body,
        'div:contains(inside)',
      ),
      hasLength(1),
    );
    expect(
      analyzer.querySelectorAllWithJsoupExtensions(
        body,
        'div:containsOwn(inside)',
      ),
      isEmpty,
    );
    expect(
      analyzer.querySelectorAllWithJsoupExtensions(body, 'div:containsOwn(目录)'),
      hasLength(1),
    );
    expect(
      await analyzer.analyze('@CSS:div:contains(inside)@text', html),
      '目录inside',
    );
    expect(await analyzer.analyze('@CSS:p:containsOwn(章节)@text', html), '章节');
  });

  test('high-level Jsoup contains pseudos are case insensitive', () async {
    final analyzer = RuleAnalyzer();
    const html = '<div>Chapter</div><span>Chapter</span>';
    final body = html_parser.parse(html).body!;

    expect(
      analyzer.querySelectorAllWithJsoupExtensions(
        body,
        'div:contains(chapter)',
      ),
      hasLength(1),
    );
    expect(
      analyzer.querySelectorAllWithJsoupExtensions(
        body,
        'span:containsOwn(CHAPTER)',
      ),
      hasLength(1),
    );
    expect(
      await analyzer.analyze('@CSS:div:contains(chapter)@text', html),
      'Chapter',
    );
  });

  test(
    'high-level arbitrary CSS attributes deduplicate repeated values',
    () async {
      final analyzer = RuleAnalyzer();
      const html = '<a href="/same">first</a><a href="/same">second</a>';

      expect(await analyzer.analyze('@CSS:a@href', html), '/same');
    },
  );

  test('high-level CSS supports children and text-own selectors', () async {
    final analyzer = RuleAnalyzer();
    final childrenRoot = html_parser
        .parse(
          '<div><p>first</p><p>second</p><section><p>nested</p></section></div>',
        )
        .body!
        .querySelector('div')!;
    final textRoot = html_parser
        .parse('<div><p>目录<span>child</span></p><p><b>目录</b></p></div>')
        .body!
        .querySelector('div')!;

    expect(await analyzer.analyze('children@text', childrenRoot), [
      'first',
      'second',
      'nested',
    ]);
    final textMatches = await analyzer.analyze('text.目录@text', textRoot);
    expect(textMatches, isA<List>());
    expect(textMatches, hasLength(2));
    expect(textMatches.first.toString(), contains('目录'));
    expect(textMatches.last.toString(), contains('目录'));
  });

  test('high-level CSS delegates Jsoup sibling-index position pseudos', () async {
    final analyzer = RuleAnalyzer();
    const html = '<ul><li>A</li><li>B</li><li>C</li></ul>';

    expect(await analyzer.analyze('@CSS:li:eq(1)@text', html), 'B');
    expect(await analyzer.analyze('li:gt(0)@text', html), ['B', 'C']);
    expect(await analyzer.analyze('@CSS:li:lt(2):gt(0)@text', html), 'B');
    expect(await analyzer.analyze('li:gt(0):lt(2)@text', html), 'B');

    const tableHtml =
        '<table><tr><td>A</td><td>B</td></tr><tr><td>C</td><td>D</td></tr></table>';
    expect(await analyzer.analyze('@CSS:td:lt(1)@text', tableHtml), ['A', 'C']);

    const listHtml = '<ul><li>A</li><li>B</li></ul><a>X</a>';
    expect(await analyzer.analyze('@CSS:li:eq(1),a@text', listHtml), [
      'B',
      'X',
    ]);
    expect(await analyzer.analyze('@CSS:a,li:eq(1)@text', listHtml), [
      'B',
      'X',
    ]);
  });

  test('high-level CSS document query includes documentElement', () async {
    final analyzer = RuleAnalyzer();
    const html = '<html><body><main>root-hit</main></body></html>';

    final result = await analyzer.analyze('@CSS:html:first-child@text', html);

    expect(result, 'root-hit');
  });

  test('raw CSS positional pseudo is not dispatched as regex', () async {
    final analyzer = RuleAnalyzer();
    final root = html_parser
        .parse('<section><p>first</p><p>second</p></section>')
        .body!
        .querySelector('section')!;

    expect(analyzer.analyzeSync(':first-child@text', root), 'first');
    expect(await analyzer.analyze(':first-child@text', root), 'first');
  });

  test('raw colon in JSON content does not bypass JSON mode', () async {
    final analyzer = RuleAnalyzer();
    const json = '{"id":"42"}';

    final syncResult = analyzer.analyzeSync(':42', json);
    final asyncResult = await analyzer.analyze(':42', json);

    expect(syncResult, isNot('42'));
    expect(asyncResult, isNot('42'));
    expect(syncResult, equals(asyncResult));
  });

  test(
    'mixed logical operators use the first delimiter in source order',
    () async {
      final analyzer = RuleAnalyzer();
      const html = '<a>A</a><b>B</b><c>C</c>';

      final orFirst = await analyzer.analyze('a@text||b@text&&c@text', html);
      final andFirst = await analyzer.analyze('a@text&&b@text||c@text', html);

      expect(orFirst, 'A');
      expect(andFirst, 'A B');
    },
  );

  test('@@ is a CSS prefix, not a generic chain separator', () async {
    final analyzer = RuleAnalyzer();

    final jsonResult = await analyzer.analyze(r'@@$.title', <String, dynamic>{
      'title': 'JSON value',
    });
    final quotedResult = await analyzer.analyze(
      'a[data-v="x@@y"]@text',
      '<a data-v="x@@y">quoted</a><a data-v="x">wrong</a>',
    );

    expect(jsonResult, isEmpty);
    expect(quotedResult, 'quoted');
  });

  test(
    'high-level RuleAnalyzer dispatches explicit XPath direct text',
    () async {
      final analyzer = RuleAnalyzer();

      final result = await analyzer.analyze(
        '@XPath://div/text()',
        '<div>first<span>nested</span>last</div>',
      );

      expect(result, ['first', 'last']);
    },
  );

  test('high-level @XPath preserves named-axis traversal', () async {
    final analyzer = RuleAnalyzer();
    const html = '<ul class="items"><li id="a">A</li><li id="b">B</li></ul>';

    expect(
      await analyzer.analyze(
        '@XPath://li[@id="a"]/following-sibling::li[1]/@id',
        html,
      ),
      ['b'],
    );
    expect(
      await analyzer.analyze('@XPath://li[@id="b"]/parent::ul/@class', html),
      ['items'],
    );

    expect(
      await analyzer.analyze(
        '@XPath://span/following::text()',
        '<div>A<span>B</span>C</div>',
      ),
      ['C'],
    );

    const siblingOneHtml =
        '<div class="items"><div>1</div><div>2</div><div>3</div><div>4</div></div>';
    expect(
      await analyzer.analyze(
        "@XPath://div[text()='3']/preceding-sibling-one::div/text()",
        siblingOneHtml,
      ),
      ['2'],
    );
    expect(
      await analyzer.analyze(
        "@XPath://div[text()='3']/following-sibling-one::div/text()",
        siblingOneHtml,
      ),
      ['4'],
    );
  });

  test('high-level @XPath supports Jsoup first() predicate', () async {
    final analyzer = RuleAnalyzer();
    const html = '<ul><li>A</li><li>B</li></ul><ul><li>C</li><li>D</li></ul>';

    expect(await analyzer.analyze('@XPath://li[first()]/text()', html), [
      'A',
      'C',
    ]);
  });

  test('high-level @XPath supports count and sum scalar functions', () async {
    final analyzer = RuleAnalyzer();
    const html =
        '<ul><li>A</li><li>B</li></ul><prices><price>2</price><price>3</price></prices>';

    expect(await analyzer.analyze('@XPath:count(//li)', html), 2);
    expect(await analyzer.analyze('@XPath:sum(//price)', html), 5.0);

    const emptyAttributeHtml = '<ul><li data-x=""></li></ul>';
    expect(
      await analyzer.analyze('@XPath:count(//li/@data-x)', emptyAttributeHtml),
      1,
    );
    final emptyAttributeSum = await analyzer.analyze(
      '@XPath:sum(//li/@data-x)',
      emptyAttributeHtml,
    );
    expect(emptyAttributeSum, isNull);

    const invalidPriceHtml = '<prices><price>N/A</price></prices>';
    expect(
      await analyzer.analyze('@XPath:sum(//price)', invalidPriceHtml),
      isNull,
    );

    const xml = '<?xml version="1.0"?><Book id="7"/>';
    expect(await analyzer.analyze('@XPath:count(/Book/@id)', xml), 1);
  });

  test('high-level @XPath supports string scalar functions', () async {
    final analyzer = RuleAnalyzer();
    const html = '<a href="/book/1" id="7">Title</a>';

    expect(
      await analyzer.analyze("@XPath:concat(//a/@href,'#,',//a/@id)", html),
      '/book/1#,7',
    );
    expect(await analyzer.analyze("@XPath:contains('abc','b')", html), true);
    expect(await analyzer.analyze("@XPath:starts-with('abc','a')", html), true);
    expect(await analyzer.analyze("@XPath:not('')", html), true);
    expect(await analyzer.analyze('@XPath:not(//a)', html), false);
    expect(await analyzer.analyze('@XPath:first()', html), 1);
    expect(await analyzer.analyze('@XPath:last()', html), 1);
    expect(await analyzer.analyze('@XPath:position()', html), 1);
    expect(await analyzer.analyze('@XPath:string-length(//a/text())', html), 5);
    expect(
      await analyzer.analyze('@XPath:substring(//a/text(),2,3)', html),
      'itl',
    );
    expect(
      await analyzer.analyze("@XPath:substring('12345',2.6,1.2)", html),
      '3',
    );
    expect(
      await analyzer.analyze("@XPath:substring-before('1999/04/01','/')", html),
      '1999',
    );
    expect(
      await analyzer.analyze("@XPath:substring-after('1999/04/01','/')", html),
      '04/01',
    );
    expect(
      await analyzer.analyze(
        "@XPath:substring-before-last('1999/04/01','/')",
        html,
      ),
      '1999/04',
    );
    expect(
      await analyzer.analyze(
        "@XPath:substring-after-last('1999/04/01','/')",
        html,
      ),
      '01',
    );
    expect(
      await analyzer.analyze("@XPath:substring-ex('12345',2,4)", html),
      '34',
    );
    expect(
      await analyzer.analyze(
        "@XPath:format-date('2020/01/02','yyyy/MM/dd')",
        html,
      ),
      DateTime(2020, 1, 2),
    );

    const xml = '<?xml version="1.0"?><Book id="7"/>';
    expect(await analyzer.analyze("@XPath:concat(/Book/@id,'#')", xml), '7#');
  });

  test('high-level @XPath supports Jsoup custom node tests', () async {
    final analyzer = RuleAnalyzer();
    const html = '<div>Book <span>title</span> chapter 12.5</div>';

    expect(await analyzer.analyze('@XPath://div/num()', html), 12.5);
    expect(
      await analyzer.analyze('@XPath://p/num()', '<p>12</p><p>34</p>'),
      1234,
    );
    final allText = await analyzer.analyze('@XPath://div/allText()', html);
    expect(allText, hasLength(1));
    expect(allText.single.toString(), contains('Book'));
    expect(allText.single.toString(), contains('title'));
  });

  test('high-level XPath preserves XML tag case', () async {
    final analyzer = RuleAnalyzer();
    const xml = '<?xml version="1.0"?><Book id="7"/>';

    expect(await analyzer.analyze('@XPath://Book/@id', xml), ['7']);
    expect(await analyzer.analyze('@XPath://book/@id', xml), isEmpty);
    expect(await analyzer.analyze('@XPath:/Book/@id', xml), ['7']);
    expect(await analyzer.analyze('@XPath:/*/@id', xml), ['7']);
  });

  test('high-level @XPath preserves XML qualified names', () async {
    final analyzer = RuleAnalyzer();
    const xml =
        '<?xml version="1.0"?><feed xmlns:atom="urn:atom">'
        '<atom:entry atom:id="7"><atom:title>Title</atom:title></atom:entry>'
        '</feed>';

    expect(await analyzer.analyze('@XPath://atom:entry/@atom:id', xml), ['7']);
    expect(
      await analyzer.analyze('@XPath://atom:entry/atom:title/text()', xml),
      ['Title'],
    );
  });

  test(
    'high-level @get falls back through chapter/book/ruleData/source',
    () async {
      final analyzer = RuleAnalyzer();
      final context = <String, dynamic>{
        'bookName': 'Context book name',
        'title': 'Context chapter title',
        'chapter': <String, dynamic>{
          'shared': 'chapter',
          'chapterOnly': 'chapter value',
          'title': 'Nested chapter title',
        },
        'book': <String, dynamic>{
          'shared': 'book',
          'bookOnly': 'book value',
          'name': 'Nested book name',
        },
        'ruleData': <String, dynamic>{
          'shared': 'ruleData',
          'ruleOnly': 'rule value',
        },
        'source': <String, dynamic>{
          'variableStore': jsonEncode(<String, String>{
            'shared': 'source',
            'sourceOnly': 'source value',
          }),
        },
      };

      Future<dynamic> get(String key) =>
          analyzer.analyze('@get:{$key}', '', context: context);

      expect(await get('bookName'), 'Context book name');
      expect(await get('title'), 'Context chapter title');
      expect(await get('shared'), 'chapter');
      expect(await get('bookOnly'), 'book value');
      expect(await get('ruleOnly'), 'rule value');
      expect(await get('sourceOnly'), 'source value');
    },
  );
}
