import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/apis/source/rule_parsers/css_selector_parser.dart';

void main() {
  group('CssSelectorParser Standard CSS', () {
    late CssSelectorParser parser;

    setUp(() {
      parser = CssSelectorParser();
    });

    test('Standard CSS selector .book-img-text should work', () {
      final htmlContent = '''
        <html>
          <body>
            <div class="book-img-text">
              <ul>
                <li>Book 1</li>
                <li>Book 2</li>
              </ul>
            </div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, '.book-img-text@ul@li@text');

      expect(results, isNotEmpty);
      expect(results.length, 2);
      expect(results[0], 'Book 1');
      expect(results[1], 'Book 2');
    });

    test('Standard CSS chained selector should work', () {
      final htmlContent = '''
        <html>
          <body>
            <div class="book-info-title">
              <a href="/book/1">Title 1</a>
            </div>
            <div class="book-info-title">
              <a href="/book/2">Title 2</a>
            </div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, '.book-info-title@a@text');

      expect(results, isNotEmpty);
      expect(results.length, 2);
      expect(results[0], 'Title 1');
      expect(results[1], 'Title 2');
    });

    test('Standard CSS complex selector should work', () {
      final htmlContent = '''
        <html>
          <body>
            <div class="book-mid-info">
              <a href="/book/1">Book 1</a>
              <a href="/book/2">Book 2</a>
              <a href="/book/3">Book 3</a>
            </div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      // Test with index
      final results = parser.executeRule(root, '.book-mid-info@a.0@text');

      expect(results, isNotEmpty);
      expect(results.first, 'Book 1');
    });

    test('Standard CSS with href attribute', () {
      final htmlContent = '''
        <html>
          <body>
            <div class="book-info-title">
              <a href="/book/123">Title</a>
            </div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, '.book-info-title@a@href');

      expect(results, isNotEmpty);
      expect(results.first, '/book/123');
    });

    test('Legado custom syntax class. should still work', () {
      final htmlContent = '''
        <html>
          <body>
            <div class="book-title">Title</div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, 'class.book-title@text');

      expect(results, isNotEmpty);
      expect(results.first, 'Title');
    });

    test('Legado custom syntax tag. should still work', () {
      final htmlContent = '''
        <html>
          <body>
            <div>First</div>
            <div>Second</div>
            <div>Third</div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, 'tag.div.1@text');

      expect(results, isNotEmpty);
      expect(results.first, 'Second');
    });
  });

  group('CssSelectorParser Index Access', () {
    late CssSelectorParser parser;

    setUp(() {
      parser = CssSelectorParser();
    });

    test('label.0@text should select first label element', () {
      final htmlContent = '''
        <html>
          <body>
            <div>
              <label>第一个label</label>
              <label>第二个label</label>
              <label>第三个label</label>
            </div>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, 'label.0@text');

      expect(results, isNotEmpty);
      expect(results.first, '第一个label');
    });

    test('a.1@text should select second a element', () {
      final htmlContent = '''
        <html>
          <body>
            <a>第一个链接</a>
            <a>第二个链接</a>
            <a>第三个链接</a>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, 'a.1@text');

      expect(results, isNotEmpty);
      expect(results.first, '第二个链接');
    });
  });

  group('CssSelectorParser @ownText', () {
    late CssSelectorParser parser;

    setUp(() {
      parser = CssSelectorParser();
    });

    test('p@ownText should only get direct text', () {
      final htmlContent = '''
        <html>
          <body>
            <p>第一章 <span>标题</span></p>
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final ownTextResults = parser.executeRule(root, 'p@ownText');
      expect(ownTextResults.first, '第一章');
    });
  });

  group('CssSelectorParser @data-xxx', () {
    late CssSelectorParser parser;

    setUp(() {
      parser = CssSelectorParser();
    });

    test('img@data-src should get data-src attribute', () {
      final htmlContent = '''
        <html>
          <body>
            <img data-src="https://example.com/cover.jpg" />
          </body>
        </html>
      ''';

      final document = html_parser.parse(htmlContent);
      final root = document.body!;

      final results = parser.executeRule(root, 'img@data-src');
      expect(results, isNotEmpty);
      expect(results.first, 'https://example.com/cover.jpg');
    });
  });

  group('CssSelectorParser Legacy positional compatibility', () {
    late CssSelectorParser parser;

    setUp(() {
      parser = CssSelectorParser();
    });

    test(
      'nth-child and nth-of-type apply per parent with compound selectors',
      () {
        const html = '''
        <ul>
          <li class="other">A1</li>
          <li class="chapter">A2</li>
          <li class="chapter">A3</li>
          <li class="chapter">A4</li>
        </ul>
        <ul>
          <li class="other">B1</li>
          <li class="chapter">B2</li>
          <li class="chapter">B3</li>
          <li class="chapter">B4</li>
        </ul>
      ''';
        final root = html_parser.parse(html).body!;

        expect(parser.executeRule(root, 'ul > li.chapter:nth-child(2)@text'), [
          'A2',
          'B2',
        ]);
        expect(parser.executeRule(root, 'li:nth-child(2n)@text'), [
          'A2',
          'A4',
          'B2',
          'B4',
        ]);
        expect(parser.executeRule(root, 'li:nth-of-type(2n+1)@text'), [
          'A1',
          'A3',
          'B1',
          'B3',
        ]);
        expect(parser.executeRule(root, '.chapter:nth-child(2)@text'), [
          'A2',
          'B2',
        ]);
      },
    );

    test('comma selector lists keep positional constraints branch-local', () {
      const html = '''
        <ul>
          <li class="chapter">first chapter</li>
          <li class="chapter">second chapter</li>
          <li class="next">next</li>
        </ul>
      ''';
      final root = html_parser.parse(html).body!;

      expect(
        parser.executeRule(
          root,
          'li.chapter:nth-child(2), li.next:nth-child(3)@text',
        ),
        ['second chapter', 'next'],
      );
    });

    test('ancestor pseudo remains attached to its selector compound', () {
      const html = '''
        <section><a>first</a></section>
        <section><a>second</a></section>
      ''';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, 'section:first-child a@text'), ['first']);
    });

    test('Jsoup eq/gt/lt use sibling index; first/last remain iOS aliases', () {
      const html = '<ul><li>A</li><li>B</li><li>C</li><li>D</li></ul>';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, 'li:eq(1)@text'), ['B']);
      expect(parser.executeRule(root, 'li:gt(0)@text'), ['B', 'C', 'D']);
      expect(parser.executeRule(root, 'li:lt(2)@text'), ['A', 'B']);
      expect(parser.executeRule(root, 'li:lt(2):gt(0)@text'), ['B']);
      expect(parser.executeRule(root, 'li:gt(0):lt(2)@text'), ['B']);
      expect(parser.executeRule(root, 'li:first@text'), ['A']);
      expect(parser.executeRule(root, 'li:last@text'), ['D']);
    });

    test('Jsoup positional selectors scope to parents and comma groups', () {
      const tableHtml =
          '<table><tr><td>A</td><td>B</td></tr><tr><td>C</td><td>D</td></tr></table>';
      final tableRoot = html_parser.parse(tableHtml).body!;
      expect(parser.executeRule(tableRoot, 'td:lt(1)@text'), ['A', 'C']);

      const listHtml = '<ul><li>A</li><li>B</li></ul><a>X</a>';
      final listRoot = html_parser.parse(listHtml).body!;
      expect(parser.executeRule(listRoot, 'li:eq(1), a@text'), ['B', 'X']);
      expect(parser.executeRule(listRoot, 'a, li:eq(1)@text'), ['B', 'X']);
    });

    test('html and all aggregate multiple selected outerHtml values', () {
      const html = '<p>A</p><p>B</p>';
      final root = html_parser.parse(html).body!;
      const aggregate = '<p>A</p>\n<p>B</p>';

      expect(parser.executeRule(root, 'p@html'), [aggregate]);
      expect(parser.executeRule(root, 'p@all'), [aggregate]);
    });

    test('contains and containsOwn use descendant and own text', () {
      const html =
          '<div class="with-child">目录<span>inside</span></div>'
          '<div class="own-only">目录<span>inside</span></div>'
          '<div class="case">Chapter</div>';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, 'div:contains(inside)@class'), [
        'with-child',
        'own-only',
      ]);
      expect(
        parser.executeRule(root, 'div:containsOwn(inside)@class'),
        isEmpty,
      );
      expect(parser.executeRule(root, 'div:containsOwn(目录)@class'), [
        'with-child',
        'own-only',
      ]);
      expect(parser.executeRule(root, 'div:contains(chapter)@class'), ['case']);
      expect(parser.executeRule(root, 'div:containsOwn(CHAPTER)@class'), [
        'case',
      ]);
    });

    test('direct parser supports Jsoup matches and regex attributes', () {
      const html = '''
        <a href="/book/123">Chapter 123</a>
        <a href="/book/abc">Other</a>
        <div class="own">Chapter<span> 456</span></div>
      ''';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, r'a:matches(Chapter \d+)@text'), [
        'Chapter 123',
      ]);
      expect(parser.executeRule(root, r'div:matchesOwn(Chapter)@class'), [
        'own',
      ]);
      expect(parser.executeRule(root, r'''a[href~='^/book/\d+$']@text'''), [
        'Chapter 123',
      ]);
    });

    test('nested nth-child inside not keeps the complementary matches', () {
      const html = '<ul><li>first</li><li>excluded</li><li>third</li></ul>';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, 'li:nth-child(2)@text'), ['excluded']);
      expect(parser.executeRule(root, 'li:not(:nth-child(2))@text'), [
        'first',
        'third',
      ]);
    });

    test('negative step uses Legacy step plus list length normalization', () {
      const html = '''
        <div>0</div><div>1</div><div>2</div><div>3</div><div>4</div>
      ''';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, 'tag.div[3:0:-1]@text'), ['3']);
      expect(parser.executeRule(root, 'tag.div[3:0:-5]@text'), [
        '3',
        '2',
        '1',
        '0',
      ]);
      expect(parser.executeRule(root, 'tag.div[3:0:0]@text'), ['3']);
    });

    test('fixed attribute values are deduplicated', () {
      const html = '<a href="/same">first</a><a href="/same">second</a>';
      final root = html_parser.parse(html).body!;

      expect(parser.executeRule(root, 'a@href'), ['/same']);
    });
  });
}
