@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  // JS 引擎依赖 Flutter binding
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer <js> 后缀链式规则测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test(r'应支持 <js>...</js>$[*]（先执行 JS 再解析后缀）', () async {
      const mockJson = '''
{
  "search_tabs": [
    {
      "tab_type": 3,
      "data": [
        { "book_data": [{ "book_id": "1", "book_name": "A" }] },
        { "book_data": [{ "book_id": "2", "book_name": "B" }] }
      ]
    }
  ]
}
''';

      const rule = r'''<js>
let res = JSON.parse(result);
let books;
if (res.search_tabs) {
  res.search_tabs.forEach((i) => {
    if (i.tab_type == 3) books = i.data;
  });
} else {
  books = res.data;
}

let results = [];
let a = Array.isArray(books) ? books : [books];
a.forEach((w) => {
  results.push((w.book_data || [])[0] || [w][0]);
});

JSON.stringify(results);
</js>$[*]''';

      final result = await analyzer.analyze(rule, mockJson);

      expect(result, isA<List>());
      final list = result as List;
      expect(list.length, equals(2));

      expect(list[0], isA<Map>());
      expect((list[0] as Map)['book_id'], equals('1'));
      expect((list[1] as Map)['book_id'], equals('2'));
    });

    test('feeds Spring reader HTML into its source library helper', () async {
      final result = await analyzer.analyze(
        'article.reader-body@html@js:kbNovel(result)',
        '<article class="reader-body"><p>Spring chapter</p></article>',
        context: const {
          'source': {
            'bookSourceUrl': 'https://spring.example',
            'jsLib':
                'function kbNovel(html) { var result = html; '
                'return result.match(/<p>([^<]+)<\\/p>/)[1]; }',
          },
        },
      );
      expect(result, 'Spring chapter');
    });

    test(
      'reuses source library state across CSS, XPath, and JSON suffixes',
      () async {
        const library =
            'let calls = 0; '
            'function formatValue(value) { return (++calls) + ":" + value; }';
        final context = {
          'source': {
            'bookSourceUrl': 'https://suffix.example',
            'jsLib': library,
          },
        };
        expect(
          await analyzer.analyze(
            'p@text<js>formatValue(result)</js>',
            '<p>css</p>',
            context: context,
          ),
          '1:css',
        );
        expect(
          await analyzer.analyze(
            '//p/text()<js>formatValue(result)</js>',
            '<p>xpath</p>',
            context: context,
          ),
          '2:xpath',
        );
        expect(
          await analyzer.analyze(
            r'$.value<js>formatValue(result)</js>',
            '{"value":"json"}',
            context: context,
          ),
          '3:json',
        );
        expect(
          await analyzer.analyze(
            '@js:formatValue(result)',
            'second source',
            context: {
              'source': {
                'bookSourceUrl': 'https://other.example',
                'jsLib': library,
              },
            },
          ),
          '1:second source',
        );
      },
    );

    test('sequentially evaluates adjacent JS source blocks', () async {
      final result = await analyzer.analyze(
        r'''<js>result + '-A'</js><js>result + '-B'</js>''',
        'x',
      );

      expect(result, 'x-A-B');
    });
  });
}
