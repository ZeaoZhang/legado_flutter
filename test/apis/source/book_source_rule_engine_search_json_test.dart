@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/apis/source/book_source_rule_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'HTML discovery resolves helper functions from its own source',
    () async {
      final engine = BookSourceRuleEngine.instance;
      for (final prefix in ['春色', '另一个书源', '春色']) {
        final result = await engine.executeExploreRule(
          {
            'bookList': 'article',
            'name': 'h2@text@js:kbChips(result)',
            'bookUrl': 'a@href',
          },
          RuleExecutionContext(
            html: '<article><h2>书名</h2><a href="/book/1">详情</a></article>',
            baseUrl: 'https://example.invalid',
            ruleType: RuleType.explore,
            source: BookSource(
              bookSourceUrl: 'https://example.invalid',
              bookSourceName: prefix,
              jsLib: 'function kbChips(value) { return "$prefix:" + value; }',
            ),
          ),
        );
        expect(result.success, isTrue, reason: result.error);
        final book = (result.result as List).single;
        expect(book['name'], '$prefix:书名');
        expect(book['bookUrl'], 'https://example.invalid/book/1');
      }
    },
  );

  group('BookSourceRuleEngine - search(JSON) 结果类型兼容', () {
    test('executeSearchRule 对 JSON 响应应返回 List<Map>', () async {
      const jsonResponse = '''
{"request_id":"x","msg":"success","code":200,"data":[{"novelName":"野性乡村","authorName":"金刀客","novelId":"bql6Wk","cover":"http://api.basusan.com/537/537396.jpg","createdAt":"2020-09-12 19:44","categoryNames":[{"className":"都市"}]}]}
''';

      final ruleSearch = <String, dynamic>{
        'bookList': r'$.data[*]',
        'name': r'$.novelName',
        'author': r'$.authorName',
        'bookUrl': r'http://api.basusan.com/novel/{{$.novelId}}?isSearch=1',
        'coverUrl': r'$.cover',
        'kind': r'$..className&&$.createdAt',
      };

      final context = RuleExecutionContext(
        html: jsonResponse,
        baseUrl: 'http://api.basusan.com',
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
      expect(first['name'], equals('野性乡村'));
      expect(first['author'], equals('金刀客'));
      expect(first['kind'], equals('都市,2020-09-12 19:44'));
      expect(first['bookUrl'], isNotEmpty);
    });
    test('JSON search and explore routes accept @Json prefixes', () async {
      const jsonResponse = '{"rows":[{"name":"A","author":"Writer"}]}';
      final engine = BookSourceRuleEngine.instance;
      final searchResult = await engine.executeSearchRule(
        <String, dynamic>{
          'bookList': r'@Json:$.rows[*]',
          'name': r'@json:$.name',
          'author': r'@JSON:$.author',
        },
        RuleExecutionContext(
          html: jsonResponse,
          baseUrl: 'https://example.com/search',
          ruleType: RuleType.search,
        ),
      );
      final exploreResult = await engine.executeExploreRule(
        <String, dynamic>{
          'bookList': r'@Json:$.rows[*]',
          'name': r'@JSON:$.name',
          'author': r'@json:$.author',
        },
        RuleExecutionContext(
          html: jsonResponse,
          baseUrl: 'https://example.com/explore',
          ruleType: RuleType.explore,
        ),
      );

      expect(searchResult.success, isTrue, reason: searchResult.error);
      expect((searchResult.result as List).single['name'], 'A');
      expect(exploreResult.success, isTrue, reason: exploreResult.error);
      expect((exploreResult.result as List).single['author'], 'Writer');
    });
    test(
      'JSON routes honor bookList order prefixes and @Json templates',
      () async {
        const jsonResponse =
            '{"rows":[{"id":"1","name":"A"},{"id":"2","name":"B"}]}';
        final engine = BookSourceRuleEngine.instance;
        final search = await engine.executeSearchRule(
          <String, dynamic>{
            'bookList': r'+@Json:$.rows[*]',
            'name': r'@Json:$.name',
            'bookUrl': r'https://example.com/book/{{@Json:$.id}}',
          },
          RuleExecutionContext(
            html: jsonResponse,
            baseUrl: 'https://example.com/search',
            ruleType: RuleType.search,
          ),
        );
        final explore = await engine.executeExploreRule(
          <String, dynamic>{
            'bookList': r'-@Json:$.rows[*]',
            'name': r'@Json:$.name',
            'bookUrl': r'https://example.com/book/{{@Json:$.id}}',
          },
          RuleExecutionContext(
            html: jsonResponse,
            baseUrl: 'https://example.com/explore',
            ruleType: RuleType.explore,
          ),
        );

        expect(search.success, isTrue, reason: search.error);
        final searchBooks = search.result as List;
        expect(searchBooks.map((book) => book['name']), ['A', 'B']);
        expect(searchBooks.map((book) => book['bookUrl']), [
          'https://example.com/book/1',
          'https://example.com/book/2',
        ]);
        expect(explore.success, isTrue, reason: explore.error);
        final exploreBooks = explore.result as List;
        expect(exploreBooks.map((book) => book['name']), ['B', 'A']);
        expect(exploreBooks.map((book) => book['bookUrl']), [
          'https://example.com/book/2',
          'https://example.com/book/1',
        ]);
      },
    );
  });

  group('BookSourceRuleEngine - JSON JavaScript templates', () {
    test('Search and Explore templates receive the current source', () async {
      const jsonResponse = '{"rows":[{"id":7,"name":"A"}]}';
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: 'Source',
      );
      final engine = BookSourceRuleEngine.instance;
      final search = await engine.executeSearchRule(
        <String, dynamic>{
          'bookList': r'@Json:$.rows[*]',
          'name': r'$.name',
          'bookUrl': r'{{source.bookSourceUrl + "/book/" + book.id}}',
        },
        RuleExecutionContext(
          html: jsonResponse,
          baseUrl: 'https://source.example/search',
          ruleType: RuleType.search,
          source: source,
        ),
      );
      final explore = await engine.executeExploreRule(
        <String, dynamic>{
          'bookList': r'@Json:$.rows[*]',
          'name': r'$.name',
          'bookUrl': r'{{source.bookSourceUrl + "/book/" + book.id}}',
        },
        RuleExecutionContext(
          html: jsonResponse,
          baseUrl: 'https://source.example/explore',
          ruleType: RuleType.explore,
          source: source,
        ),
      );

      expect(search.success, isTrue, reason: search.error);
      expect(
        (search.result as List).single['bookUrl'],
        'https://source.example/book/7',
      );
      expect(explore.success, isTrue, reason: explore.error);
      expect(
        (explore.result as List).single['bookUrl'],
        'https://source.example/book/7',
      );
    });
  });

  group('BookSourceRuleEngine - HTML CSS pseudo route', () {
    test('search HTML uses ancestor positional pseudo scope', () async {
      const html = '''
        <section><a href="/first">first</a></section>
        <section><a href="/second">second</a></section>
      ''';
      final result = await BookSourceRuleEngine.instance.executeSearchRule(
        <String, dynamic>{
          'bookList': 'section:first-child',
          'name': 'a@text',
          'bookUrl': 'a@href',
        },
        RuleExecutionContext(
          html: html,
          baseUrl: 'https://example.com/search',
          ruleType: RuleType.search,
        ),
      );

      expect(result.success, isTrue, reason: result.error);
      final books = result.result as List;
      expect(books, hasLength(1));
      expect(books.single['name'], 'first');
      expect(books.single['bookUrl'], 'https://example.com/first');
    });
    test('search HTML supports Jsoup contains pseudo extension', () async {
      const html = '''
        <section><a href="/first">目录<span>章节</span></a></section>
        <section><a href="/second">其他</a></section>
      ''';
      final result = await BookSourceRuleEngine.instance.executeSearchRule(
        <String, dynamic>{
          'bookList': 'section:contains(章节)',
          'name': 'a@text',
          'bookUrl': 'a@href',
        },
        RuleExecutionContext(
          html: html,
          baseUrl: 'https://example.com/search',
          ruleType: RuleType.search,
        ),
      );

      expect(result.success, isTrue, reason: result.error);
      final books = result.result as List;
      expect(books, hasLength(1));
      expect(books.single['name'].toString(), contains('目录'));
      expect(books.single['name'].toString(), contains('章节'));
      expect(books.single['bookUrl'], 'https://example.com/first');
    });
  });

  group('BookSourceRuleEngine - HTML Legacy Regex route', () {
    test('Search and Explore consume Regex capture rows and \$n fields', () async {
      const html = '''
        <div class="book" data-id="1" data-author="Writer A"><span class="name">Alpha</span></div>
        <div class="book" data-id="2" data-author="Writer B"><span class="name">Beta</span></div>
      ''';
      final engine = BookSourceRuleEngine.instance;
      final search = await engine.executeSearchRule(
        <String, dynamic>{
          'bookList':
              r'  :<div class="book" data-id="(\d+)" data-author="([^"]+)">.*?</div>',
          'name': '.name@text',
          'author': r'$2',
          'bookUrl': r'https://example.com/book/$1',
        },
        RuleExecutionContext(
          html: html,
          baseUrl: 'https://example.com/search',
          ruleType: RuleType.search,
        ),
      );
      final explore = await engine.executeExploreRule(
        <String, dynamic>{
          'bookList':
              r'  :<div class="book" data-id="(\d+)" data-author="([^"]+)">.*?</div>',
          'name': '.name@text',
          'author': r'$2',
          'bookUrl': r'https://example.com/book/$1',
        },
        RuleExecutionContext(
          html: html,
          baseUrl: 'https://example.com/explore',
          ruleType: RuleType.explore,
        ),
      );

      expect(search.success, isTrue, reason: search.error);
      final searchBooks = search.result as List;
      expect(searchBooks.map((book) => book['name']), ['Alpha', 'Beta']);
      expect(searchBooks.map((book) => book['author']), [
        'Writer A',
        'Writer B',
      ]);
      expect(searchBooks.map((book) => book['bookUrl']), [
        'https://example.com/book/1',
        'https://example.com/book/2',
      ]);
      expect(explore.success, isTrue, reason: explore.error);
      final exploreBooks = explore.result as List;
      expect(exploreBooks.map((book) => book['name']), ['Alpha', 'Beta']);
      expect(exploreBooks.map((book) => book['author']), [
        'Writer A',
        'Writer B',
      ]);
      expect(exploreBooks.map((book) => book['bookUrl']), [
        'https://example.com/book/1',
        'https://example.com/book/2',
      ]);
    });
  });
}
