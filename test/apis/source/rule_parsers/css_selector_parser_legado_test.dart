import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/apis/source/rule_parsers/css_selector_parser.dart';
import 'package:legado_ios/apis/source/rule_parsers/legado_rule_executor.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  const html = '''
<div class="book">
  <p class="title" aria-label="Readable title">Title <b>inside</b> tail<script>bad()</script><style>.bad{}</style></p>
  <a class="email" data-user="reader@host.test">Email</a>
  <ul><li>one</li><li>two</li><li>three</li></ul>
</div>
''';

  group('CssSelectorParser Legado syntax', () {
    late CssSelectorParser parser;
    late dynamic root;

    setUp(() {
      parser = CssSelectorParser();
      root = html_parser.parse(html).body!;
    });

    test('accepts @CSS prefix and protects @ inside attribute values', () {
      expect(parser.executeRule(root, '@CSS:div.book@p.title@text'), [
        'Title inside tail',
      ]);
      expect(parser.executeRule(root, 'a[data-user="reader@host.test"]@text'), [
        'Email',
      ]);
    });

    test('extracts arbitrary attributes, direct text nodes, and all HTML', () {
      expect(parser.executeRule(root, 'div.book@p.title@aria-label'), [
        'Readable title',
      ]);
      expect(parser.executeRule(root, 'p.title@textNodes'), ['Title\ntail']);
      expect(parser.executeRule(root, 'p.title@html'), [
        '<p class="title" aria-label="Readable title">Title <b>inside</b> tail</p>',
      ]);
      expect(
        parser.executeRule(root, 'p.title@all').single,
        contains('<p class="title"'),
      );
      expect(
        parser.executeRule(root, 'p.title@html').single,
        isNot(contains('bad')),
      );
    });

    test('supports children, own-text matching, and range selectors', () {
      expect(parser.executeRule(root, 'div.book@children@text'), [
        'Title inside tail',
        'Email',
        'one two three',
      ]);
      expect(parser.executeRule(root, 'div.book@text.Title@text'), [
        'Title inside tail',
      ]);
      expect(parser.executeRule(root, 'li[-1]@text'), ['three']);
      expect(parser.executeRule(root, 'li[-1:0]@text'), [
        'three',
        'two',
        'one',
      ]);
      expect(parser.executeRule(root, 'li[!1]@text'), ['one', 'three']);
      expect(parser.executeRule(root, 'li.0:2@text'), ['one', 'two', 'three']);
      expect(parser.executeRule(root, 'li[0:9]@text'), ['one', 'two', 'three']);
      expect(parser.executeRule(root, 'li[-100:-90]@text'), isEmpty);
      expect(parser.executeRule(root, 'li[0:2:2]@text'), ['one', 'three']);
    });

    test(
      'applies first-success and interleave operators outside selectors',
      () {
        expect(parser.executeRule(root, 'li@text||p.title@text'), [
          'one',
          'two',
          'three',
        ]);
        expect(parser.executeRule(root, 'li@text%%p.title@text'), [
          'one',
          'Title inside tail',
          'two',
          'three',
        ]);
        expect(
          parser.executeRule(root, 'h1@text||p.title@text&&a.email@text'),
          ['Title inside tail', 'Email'],
        );
        expect(
          parser.executeRule(root, 'li@text&&p.title@text||a.email@text'),
          ['one', 'two', 'three', 'Title inside tail'],
        );
        expect(
          parser
              .selectElements(root, 'h1||p.title&&a.email')
              .map((element) => element.localName),
          ['p', 'a'],
        );
      },
    );
  });

  test(
    'Search executor delegates list and field selection to the same parser',
    () async {
      final books = await LegadoRuleExecutor()
          .executeSearchRule(html, 'https://example.test/search', {
            'bookList': '@CSS:div.book',
            'name': '@CSS:p.title@text',
            'author': '@CSS:a.email@text',
            'bookUrl': '@CSS:a.email@href',
          });

      expect(books, hasLength(1));
      expect(books.single['name'], 'Title inside tail');
      expect(books.single['author'], 'Email');
    },
  );

  test(
    'HTML executor applies regex cleanup after selector extraction',
    () async {
      const htmlWithChapter = '''
<div class="book">
  <p class="title">Chapter 123 / Chapter 456</p>
</div>
''';
      final books = await LegadoRuleExecutor().executeSearchRule(
        htmlWithChapter,
        'https://example.test/search',
        {'bookList': '.book', 'name': r'.title@text##Chapter (\d+)##$1###'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], '123');
    },
  );

  test('HTML executor keeps operators inside quoted CSS attributes', () async {
    const htmlWithOperators = '''
<div class="book">
  <a data-title="x||y" data-author="x&&y">Rule Book</a>
</div>
''';
    final books = await LegadoRuleExecutor()
        .executeSearchRule(htmlWithOperators, 'https://example.test/search', {
          'bookList': '.book',
          'name': 'a[data-title="x||y"]@text',
          'author': 'a[data-author="x&&y"]@text',
        });

    expect(books, hasLength(1));
    expect(books.single['name'], 'Rule Book');
    expect(books.single['author'], 'Rule Book');
  });

  test(
    'HTML executor keeps source context for shared-variable JS rules',
    () async {
      const htmlWithDynamicSelector =
          '<div class="book"><p class="title">动态书名</p></div>';
      final analyzer = RuleAnalyzer();
      analyzer.putVariable('titleSelector', '.title');
      final source = BookSource(
        bookSourceUrl: 'https://example.test/source',
        bookSourceName: '测试源',
      );
      final executor = LegadoRuleExecutor()
        ..setRuleAnalyzer(analyzer)
        ..setBookSource(source);

      final books = await executor.executeSearchRule(
        htmlWithDynamicSelector,
        'https://example.test/search',
        {
          'bookList': '.book',
          'name':
              '@get:{titleSelector}@text<js>result + source.bookSourceName</js>',
        },
      );

      expect(books, hasLength(1));
      expect(books.single['name'], '动态书名测试源');
    },
  );
}
