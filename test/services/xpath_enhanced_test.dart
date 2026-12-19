import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parse;

/// EnhancedXPathParser 完整功能测试
void main() {
  const html = '''
<!DOCTYPE html>
<html>
<head><title>Test</title></head>
<body>
<div id="container" class="main">
  <div class="book" data-id="1">
    <a class="title" href="/book/1">Book One</a>
    <span class="author">Author A</span>
    <img src="/cover1.jpg" data-src="/hd/cover1.jpg"/>
    <p class="desc">Description 1</p>
  </div>
  <div class="book" data-id="2">
    <a class="title" href="/book/2">Book Two</a>
    <span class="author">Author B</span>
    <img src="/cover2.jpg" data-src="/hd/cover2.jpg"/>
    <p class="desc">Description 2</p>
  </div>
  <div class="book" data-id="3">
    <a class="title" href="/book/3">Book Three</a>
    <span class="author">Author C</span>
    <img src="/cover3.jpg"/>
    <p class="desc">Description 3</p>
  </div>
  <div class="special-item" data-id="4">
    <p class="desc">Special book description</p>
  </div>
</div>
<footer>
  <a href="/about">About</a>
  <a href="/contact">Contact</a>
</footer>
</body>
</html>
''';

  group('基础选择器', () {
    test('//tagname - 选择所有指定标签元素', () {
      final result = EnhancedXPathParser.executeXPath('//div', html);
      expect(result, isA<List>());
      expect(
        (result as List).length,
        equals(5),
      ); // container + 3 books + 1 special-item
    });

    test('//* - 通配符选择所有元素', () {
      final result = EnhancedXPathParser.executeXPath('//*', html);
      expect(result, isA<List>());
      expect((result as List).length, greaterThan(10));
    });

    test('//tagname/text() - 提取文本内容', () {
      final result = EnhancedXPathParser.executeXPath(
        '//span[@class="author"]/text()',
        html,
      );
      expect(result, equals(['Author A', 'Author B', 'Author C']));
    });

    test('//tagname/@attr - 提取属性值', () {
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="title"]/@href',
        html,
      );
      expect(result, equals(['/book/1', '/book/2', '/book/3']));
    });
  });

  group('全局属性选择 //@attr', () {
    test('//@href - 选择文档中所有href属性', () {
      final result = EnhancedXPathParser.executeXPath('//@href', html);
      expect(result, isA<List>());
      expect(
        (result as List).length,
        equals(5),
      ); // 3 book links + 2 footer links
      expect(result, contains('/book/1'));
      expect(result, contains('/about'));
    });

    test('//@class - 选择文档中所有class属性', () {
      final result = EnhancedXPathParser.executeXPath('//@class', html);
      expect(result, isA<List>());
      expect((result as List), contains('main'));
      expect(result, contains('book'));
      expect(result, contains('title'));
    });

    test('//@data-id - 选择文档中所有data-id属性', () {
      final result = EnhancedXPathParser.executeXPath('//@data-id', html);
      expect(result, equals(['1', '2', '3', '4']));
    });

    test('//@src - 选择文档中所有src属性', () {
      final result = EnhancedXPathParser.executeXPath('//@src', html);
      expect(result, equals(['/cover1.jpg', '/cover2.jpg', '/cover3.jpg']));
    });
  });

  group('属性条件', () {
    test('[@attr] - 属性存在检查', () {
      final result = EnhancedXPathParser.executeXPath('//img[@data-src]', html);
      expect(result, isA<List>());
      expect((result as List).length, equals(2)); // 只有前两个img有data-src
    });

    test('[@attr="value"] - 属性值精确匹配', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@id="container"]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });

    test("[@attr='value'] - 单引号属性值", () {
      final result = EnhancedXPathParser.executeXPath(
        "//div[@id='container']",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });
  });

  group('位置索引', () {
    test('[1] - 选择第一个元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][1]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
      final element = result[0] as dom.Element;
      expect(element.attributes['data-id'], equals('1'));
    });

    test('[2] - 选择第二个元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][2]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
      final element = result[0] as dom.Element;
      expect(element.attributes['data-id'], equals('2'));
    });

    test('[last()] - 选择最后一个元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][last()]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
      final element = result[0] as dom.Element;
      expect(element.attributes['data-id'], equals('3'));
    });

    test('[last()-1] - 选择倒数第二个元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][last()-1]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
      final element = result[0] as dom.Element;
      expect(element.attributes['data-id'], equals('2'));
    });
  });

  group('position() 函数', () {
    test('[position()>1] - 排除第一个元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][position()>1]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(2)); // 第2和第3个
    });

    test('[position()<3] - 只选前两个元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][position()<3]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });

    test('[position()>=2] - 从第二个开始', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][position()>=2]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });
  });

  group('contains() 函数', () {
    test("[contains(text(),'value')] - 文本包含", () {
      final result = EnhancedXPathParser.executeXPath(
        "//p[contains(text(),'Special')]",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });

    test("[contains(@class,'special')] - 属性包含", () {
      final result = EnhancedXPathParser.executeXPath(
        "//div[contains(@class,'special')]",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });

    test("[contains(@href,'/book')] - href属性包含", () {
      final result = EnhancedXPathParser.executeXPath(
        "//a[contains(@href,'/book')]",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(3));
    });
  });

  group('starts-with() 函数', () {
    test("[starts-with(@href,'/book')] - 属性以...开头", () {
      final result = EnhancedXPathParser.executeXPath(
        "//a[starts-with(@href,'/book')]",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(3));
    });

    test("[starts-with(@class,'auth')] - class以auth开头", () {
      final result = EnhancedXPathParser.executeXPath(
        "//span[starts-with(@class,'auth')]",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(3));
    });
  });

  group('ends-with() 函数', () {
    test("[ends-with(@src,'.jpg')] - src以.jpg结尾", () {
      final result = EnhancedXPathParser.executeXPath(
        "//img[ends-with(@src,'.jpg')]",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(3));
    });
  });

  group('not() 函数', () {
    test('[not(@data-src)] - 没有data-src属性的img', () {
      final result = EnhancedXPathParser.executeXPath(
        '//img[not(@data-src)]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1)); // 只有第三个img没有data-src
    });

    test('[not(@class="special")] - class不等于special', () {
      // 注意：not()内部使用简单条件
      final result = EnhancedXPathParser.executeXPath(
        "//div[@class][not(@class='special')]",
        html,
      );
      expect(result, isA<List>());
    });
  });

  group('text() 条件', () {
    test("[text()='value'] - 文本精确匹配", () {
      final result = EnhancedXPathParser.executeXPath(
        "//span[text()='Author A']",
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });
  });

  group('多条件组合', () {
    test('[@attr1][@attr2] - 多条件同时满足', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][@data-id="1"]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });

    test('[@attr][1] - 属性条件 + 位置索引', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="book"][1]',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });

    test('[@href and @class] - 同一元素同时具备两个属性', () {
      const predicateHtml = '''
<div>
  <a href="/good" class="download" title="rock and roll">good</a>
  <a href="/no-class" title="rock and roll">no class</a>
  <a class="download" title="rock and roll">no href</a>
</div>
''';
      final result = EnhancedXPathParser.executeXPath(
        '//a[@href and @class]',
        predicateHtml,
      );

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements, hasLength(1));
      expect((elements.single as dom.Element).text.trim(), 'good');
    });

    test('and splitter ignores operator text inside quoted values', () {
      const predicateHtml =
          '<div><a href="/one" title="rock and roll">one</a></div>';
      final result = EnhancedXPathParser.executeXPath(
        "//a[@href and @title='rock and roll']",
        predicateHtml,
      );

      expect(result, isA<List>());
      expect((result as List), hasLength(1));
    });
  });

  group('direct text nodes and unsupported predicates', () {
    test('//div/text() returns only direct child text nodes', () {
      const textHtml =
          '<div id="target">before<span>nested<b>deep</b></span>after</div>';
      final result = EnhancedXPathParser.executeXPath(
        '//div[@id="target"]/text()',
        textHtml,
      );

      expect(result, ['before', 'after']);
    });

    test('Element context returns only direct text child nodes', () {
      final root = parse(
        '<section><div id="target">before<span>nested</span>after</div></section>',
      ).body!.querySelector('section')!;
      final result = EnhancedXPathParser.executeXPath('//div/text()', root);

      expect(result, ['before', 'after']);
    });

    test('unknown predicate and not(unknown()) safely return no matches', () {
      const predicateHtml =
          '<div><a href="/one">one</a><a href="/two">two</a></div>';

      expect(
        EnhancedXPathParser.executeXPath('//a[unsupported()]', predicateHtml),
        isEmpty,
      );
      expect(
        EnhancedXPathParser.executeXPath(
          '//a[not(unsupported())]',
          predicateHtml,
        ),
        isEmpty,
      );
    });
  });

  test('Jsoup first() function selects the first candidate per parent', () {
    const html = '<ul><li>A</li><li>B</li></ul><ul><li>C</li><li>D</li></ul>';

    expect(EnhancedXPathParser.executeXPath('//li[first()]/text()', html), [
      'A',
      'C',
    ]);
    expect(EnhancedXPathParser.executeXPath('first()', html), 1);
    expect(EnhancedXPathParser.executeXPath('last()', html), 1);
    expect(EnhancedXPathParser.executeXPath('position()', html), 1);
  });

  test('count and sum return scalar XPath values', () {
    const scalarHtml =
        '<ul><li>A</li><li>B</li></ul><prices><price>2</price><price>3</price></prices>';

    expect(EnhancedXPathParser.executeXPath('count(//li)', scalarHtml), 2);
    expect(EnhancedXPathParser.executeXPath('sum(//price)', scalarHtml), 5.0);
    expect(
      EnhancedXPathParser.executeXPath('sum(//price/text())', scalarHtml),
      5.0,
    );
    expect(
      EnhancedXPathParser.executeXPath(
        'sum(//price)',
        '<prices><price>N/A</price></prices>',
      ),
      isNull,
    );

    const emptyAttributeHtml = '<ul><li data-x=""></li></ul>';
    expect(
      EnhancedXPathParser.executeXPath(
        'count(//li/@data-x)',
        emptyAttributeHtml,
      ),
      1,
    );
    expect(
      EnhancedXPathParser.executeXPath('sum(//li/@data-x)', emptyAttributeHtml),
      isNull,
    );

    const whitespaceTextHtml = '<ul><li> </li></ul>';
    expect(
      EnhancedXPathParser.executeXPath(
        'count(//li/text())',
        whitespaceTextHtml,
      ),
      1,
    );
    expect(
      EnhancedXPathParser.executeXPath('sum(//li/text())', whitespaceTextHtml),
      isNull,
    );

    const xml = '<?xml version="1.0"?><Book id="7"/>';
    expect(EnhancedXPathParser.executeXPath('count(/Book/@id)', xml), 1);
  });

  test('string XPath scalar functions preserve top-level arguments', () {
    const html = '<a href="/book/1" id="7">Title</a>';
    expect(
      EnhancedXPathParser.executeXPath("concat(//a/@href,'#,',//a/@id)", html),
      '/book/1#,7',
    );
    expect(EnhancedXPathParser.executeXPath("contains('abc','b')", html), true);
    expect(
      EnhancedXPathParser.executeXPath("starts-with('abc','a')", html),
      true,
    );
    expect(EnhancedXPathParser.executeXPath("not('')", html), true);
    expect(EnhancedXPathParser.executeXPath('not(//a)', html), false);
    expect(
      EnhancedXPathParser.executeXPath('string-length(//a/text())', html),
      5,
    );
    expect(
      EnhancedXPathParser.executeXPath('substring(//a/text(),2,3)', html),
      'itl',
    );
    expect(
      EnhancedXPathParser.executeXPath("substring('12345',2)", html),
      '2345',
    );
    expect(
      EnhancedXPathParser.executeXPath("substring('12345',2.6,1.2)", html),
      '3',
    );
    expect(
      EnhancedXPathParser.executeXPath(
        "substring-before('1999/04/01','/')",
        html,
      ),
      '1999',
    );
    expect(
      EnhancedXPathParser.executeXPath(
        "substring-after('1999/04/01','/')",
        html,
      ),
      '04/01',
    );
    expect(
      EnhancedXPathParser.executeXPath(
        "substring-before-last('1999/04/01','/')",
        html,
      ),
      '1999/04',
    );
    expect(
      EnhancedXPathParser.executeXPath(
        "substring-after-last('1999/04/01','/')",
        html,
      ),
      '01',
    );
    expect(
      EnhancedXPathParser.executeXPath("substring-ex('12345',2,4)", html),
      '34',
    );
    expect(
      EnhancedXPathParser.executeXPath("substring-ex('12345',-2,-1)", html),
      '4',
    );
    expect(
      EnhancedXPathParser.executeXPath(
        "format-date('2020/01/02','yyyy/MM/dd')",
        html,
      ),
      DateTime(2020, 1, 2),
    );
    expect(
      EnhancedXPathParser.executeXPath(
        "format-date('1999/04/01 07:55:23 pm','yyyy/MM/dd hh:mm:ss a','en')",
        html,
      ),
      DateTime(1999, 4, 1, 19, 55, 23),
    );

    const xml = '<?xml version="1.0"?><Book id="7"/>';
    expect(
      EnhancedXPathParser.executeXPath("concat(/Book/@id,'#')", xml),
      '7#',
    );
  });

  test('Jsoup custom node tests expose text, HTML, number and children', () {
    const html = '<div id="entry">Book <span>title</span> chapter 12.5</div>';
    final allText =
        EnhancedXPathParser.executeXPath('//div/allText()', html) as List;
    final innerHtml =
        EnhancedXPathParser.executeXPath('//div/html()', html) as List;
    final outerHtml =
        EnhancedXPathParser.executeXPath('//div/outerHtml()', html) as List;
    final nodes =
        EnhancedXPathParser.executeXPath('//div/node()', html) as List;

    expect(allText, hasLength(1));
    expect(allText.single, contains('Book'));
    expect(allText.single, contains('title'));
    expect(innerHtml.single, contains('<span>title</span>'));
    expect(outerHtml.single, contains('<div id="entry">'));
    expect(EnhancedXPathParser.executeXPath('//div/num()', html), 12.5);
    expect(
      EnhancedXPathParser.executeXPath('//p/num()', '<p>12</p><p>34</p>'),
      1234,
    );
    expect((nodes.first as dom.Element).localName, 'span');
    expect(nodes.last, 'Book chapter 12.5');
  });

  group('Legacy path and predicate compatibility', () {
    test('absolute path can match the documentElement root', () {
      const documentHtml =
          '<!doctype html><html><body><div id="target">A<span>nested</span></div></body></html>';

      expect(
        EnhancedXPathParser.executeXPath('/html/body/div/text()', documentHtml),
        ['A'],
      );
      final documentRoot =
          EnhancedXPathParser.executeXPath('//html', documentHtml) as List;
      expect(documentRoot, hasLength(1));
      expect((documentRoot.single as dom.Element).localName, 'html');
    });

    test('absolute wildcard is anchored to the documentElement', () {
      const documentHtml = '<html><body><div>nested</div></body></html>';
      final result =
          EnhancedXPathParser.executeXPath('/*', documentHtml) as List;

      expect(result, hasLength(1));
      expect((result.single as dom.Element).localName, 'html');
    });

    test('XML XPath preserves qualified element and attribute names', () {
      const prefixedXml =
          '<?xml version="1.0"?><feed xmlns:atom="urn:atom">'
          '<atom:entry atom:id="7"><atom:title>Title</atom:title></atom:entry>'
          '</feed>';

      expect(
        EnhancedXPathParser.executeXPath('//atom:entry/@atom:id', prefixedXml),
        ['7'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          '//atom:entry/atom:title/text()',
          prefixedXml,
        ),
        ['Title'],
      );
      expect(EnhancedXPathParser.executeXPath('//entry', prefixedXml), isEmpty);

      const defaultNamespaceXml =
          '<?xml version="1.0"?><feed xmlns="urn:atom"><entry id="8"/></feed>';
      expect(
        EnhancedXPathParser.executeXPath('//entry/@id', defaultNamespaceXml),
        ['8'],
      );
    });

    test('dot-relative path starts from an Element context', () {
      final section = parse(
        '<section><a>A<span>nested</span></a></section>',
      ).body!.querySelector('section')!;

      expect(EnhancedXPathParser.executeXPath('./a/text()', section), ['A']);
    });

    test('dot-relative and dot-descendant axes stay distinct', () {
      final section = parse(
        '<section><div><a>A</a></div></section>',
      ).body!.querySelector('section')!;

      expect(EnhancedXPathParser.executeXPath('./a', section), isEmpty);
      expect(EnhancedXPathParser.executeXPath('.//a/text()', section), ['A']);
    });

    test('Element descendant axes exclude the context node itself', () {
      final outer = parse(
        '<div id="outer"><div id="child">child</div></div>',
      ).body!.querySelector('#outer')!;

      final dotDescendants =
          EnhancedXPathParser.executeXPath('.//div', outer) as List;
      final slashDescendants =
          EnhancedXPathParser.executeXPath('//div', outer) as List;

      expect(dotDescendants.map((element) => (element as dom.Element).id), [
        'child',
      ]);
      expect(slashDescendants.map((element) => (element as dom.Element).id), [
        'child',
      ]);
    });

    test('named axes select parent, ancestor and self nodes', () {
      const axisHtml =
          '<ul class="items"><li id="a">A</li><li id="b">B</li></ul>';

      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='b']/parent::ul/@class",
          axisHtml,
        ),
        ['items'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='a']/ancestor::ul/@class",
          axisHtml,
        ),
        ['items'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='a']/ancestor-or-self::ul/@class",
          axisHtml,
        ),
        ['items'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='a']/self::li/attribute::id",
          axisHtml,
        ),
        ['a'],
      );
    });

    test('named sibling axes apply predicates in axis order', () {
      const axisHtml =
          '<ul><li id="a">A</li><li id="b">B</li><li id="c">C</li></ul>';

      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='a']/following-sibling::li[1]/@id",
          axisHtml,
        ),
        ['b'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='c']/preceding-sibling::li[1]/@id",
          axisHtml,
        ),
        ['b'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='a']/following::li[1]/@id",
          axisHtml,
        ),
        ['b'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//li[@id='c']/preceding::li[1]/@id",
          axisHtml,
        ),
        ['b'],
      );

      const siblingOneHtml =
          '<div class="items"><div>1</div><div>2</div><div>3</div><div>4</div></div>';
      expect(
        EnhancedXPathParser.executeXPath(
          "//div[text()='3']/preceding-sibling-one::div/text()",
          siblingOneHtml,
        ),
        ['2'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          "//div[text()='3']/following-sibling-one::div/text()",
          siblingOneHtml,
        ),
        ['4'],
      );
    });

    test('named text axes return direct and document-order text nodes', () {
      const textAxisHtml = '<div>A<span>B</span>C</div>';

      expect(
        EnhancedXPathParser.executeXPath(
          '//span/following::text()',
          textAxisHtml,
        ),
        ['C'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          '//span/preceding::text()',
          textAxisHtml,
        ),
        ['A'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          '//span/following::text()[1]',
          textAxisHtml,
        ),
        ['C'],
      );
      expect(
        EnhancedXPathParser.executeXPath('//div/child::text()', textAxisHtml),
        ['A', 'C'],
      );
      expect(
        EnhancedXPathParser.executeXPath(
          '//div/descendant::text()',
          textAxisHtml,
        ),
        ['A', 'B', 'C'],
      );
    });

    test('position and last predicates combine with attribute predicates', () {
      const listHtml = '''
        <ul>
          <li class="other">one</li>
          <li class="chapter">two</li>
          <li class="chapter">three</li>
        </ul>
      ''';

      final afterFirst =
          EnhancedXPathParser.executeXPath(
                "//li[position()>1 and @class='chapter']",
                listHtml,
              )
              as List;
      final lastChapter =
          EnhancedXPathParser.executeXPath(
                "//li[last() and @class='chapter']",
                listHtml,
              )
              as List;

      expect(afterFirst.map((element) => (element as dom.Element).text), [
        'two',
        'three',
      ]);
      expect(lastChapter.map((element) => (element as dom.Element).text), [
        'three',
      ]);
    });

    test('or and not-equal attribute predicates match alternatives', () {
      const linksHtml = '''
        <div>
          <a class="book" href="/one">one</a>
          <a class="story" href="/two">two</a>
          <a class="ad" href="">ad</a>
        </div>
      ''';

      final alternatives =
          EnhancedXPathParser.executeXPath(
                "//a[@class='book' or @class='story']",
                linksHtml,
              )
              as List;
      final nonEmptyHrefs =
          EnhancedXPathParser.executeXPath("//a[@href!='']", linksHtml) as List;

      expect(alternatives, hasLength(2));
      expect(nonEmptyHrefs, hasLength(2));
    });

    test(
      'text predicates use direct nodes in single and combined conditions',
      () {
        const textHtml =
            '<div id="target">before<span>nested</span>after</div>';

        expect(
          EnhancedXPathParser.executeXPath("//div[text()='before']", textHtml),
          hasLength(1),
        );
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[contains(text(),'nested')]",
            textHtml,
          ),
          isEmpty,
        );
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[contains(text(),'before')]",
            textHtml,
          ),
          hasLength(1),
        );
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[contains(text(),'after')]",
            textHtml,
          ),
          isEmpty,
        );
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[text()='before' and @id='target']",
            textHtml,
          ),
          hasLength(1),
        );
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[contains(text(),'nested') and @id='target']",
            textHtml,
          ),
          isEmpty,
        );

        const whitespaceHtml =
            '<div id="spaced"> before<span>nested</span>after</div>';
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[contains(text(),' before')]",
            whitespaceHtml,
          ),
          hasLength(1),
        );
        expect(
          EnhancedXPathParser.executeXPath(
            "//div[contains(text(),'after') and @id='spaced']",
            whitespaceHtml,
          ),
          isEmpty,
        );
      },
    );
  });

  group('多级路径', () {
    test('//parent/child - 直接子元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@id="container"]/div',
        html,
      );
      expect(result, isA<List>());
      expect(
        (result as List).length,
        equals(4),
      ); // 3 book divs + 1 special-item
    });

    test('//parent//descendant - 后代元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@id="container"]//a',
        html,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(3)); // 3 title links
    });

    test('复杂多级路径', () {
      final result = EnhancedXPathParser.executeXPath(
        '//div[@id="container"]/div[@class="book"]/a[@class="title"]/text()',
        html,
      );
      expect(result, equals(['Book One', 'Book Two', 'Book Three']));
    });
  });

  group('黑岩网站书源测试（回归测试）', () {
    const heiyanHtml = '''
<!DOCTYPE html>
<html>
<body>
<table>
  <tbody id="resultDiv">
    <tr class="even">
      <td class="index">1</td>
      <td class="name">
        <a class="title" href="/book/159689">灵魂交易所</a>
      </td>
      <td class="author">
        <a class="author" href="/people/23309959">最爱吃锅包肉</a>
      </td>
    </tr>
    <tr>
      <td class="index">2</td>
      <td class="name">
        <a class="title" href="/book/157047">女儿喜欢后爸</a>
      </td>
      <td class="author">
        <a class="author" href="/people/23685672">毛绒绒的小发卡</a>
      </td>
    </tr>
  </tbody>
</table>
</body>
</html>
''';

    test('bookList: //*[@id="resultDiv"]/tr', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@id="resultDiv"]/tr',
        heiyanHtml,
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });

    test('name: //*[@class="title"]/text()', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@class="title"]/text()',
        heiyanHtml,
      );
      expect(result, equals(['灵魂交易所', '女儿喜欢后爸']));
    });

    test('author: //a[@class="author"]/text()', () {
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="author"]/text()',
        heiyanHtml,
      );
      expect(result, equals(['最爱吃锅包肉', '毛绒绒的小发卡']));
    });

    test('bookUrl: //*[@class="title"]/@href', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@class="title"]/@href',
        heiyanHtml,
      );
      expect(result, equals(['/book/159689', '/book/157047']));
    });

    // 在单个 tr 元素上下文中测试（模拟规则引擎对每个书籍元素执行子规则）
    test('单元素上下文中执行 //a[@class="author"]/text()', () {
      const trHtml = '''
<tr class="even">
  <td class="index">1</td>
  <td class="name">
    <a class="title" href="/book/159689">灵魂交易所</a>
  </td>
  <td class="author">
    <a class="author" href="/people/23309959">最爱吃锅包肉</a>
  </td>
</tr>
''';
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="author"]/text()',
        trHtml,
      );
      expect(result, equals(['最爱吃锅包肉']));
    });
  });

  group('wenku8 书源 //@aid 测试', () {
    const wenku8Xml = '''
<data name="Title" aid="12345">Book Title</data>
''';

    test('//@aid - 全局属性选择', () {
      final result = EnhancedXPathParser.executeXPath('//@aid', wenku8Xml);
      expect(result, equals(['12345']));
    });

    test("//data[@name='Title']/@aid - 指定元素的属性", () {
      final result = EnhancedXPathParser.executeXPath(
        "//data[@name='Title']/@aid",
        wenku8Xml,
      );
      expect(result, equals(['12345']));
    });
  });

  group('边界情况', () {
    test('空内容应返回空列表', () {
      final result = EnhancedXPathParser.executeXPath('//div', '');
      expect(result, isA<List>());
      expect((result as List).isEmpty, isTrue);
    });

    test('不存在的元素应返回空列表', () {
      final result = EnhancedXPathParser.executeXPath('//nonexistent', html);
      expect(result, isA<List>());
      expect((result as List).isEmpty, isTrue);
    });

    test('无效的XPath应返回空列表而不是异常', () {
      final result = EnhancedXPathParser.executeXPath('///invalid[[[', html);
      expect(result, isA<List>());
    });
  });
}
