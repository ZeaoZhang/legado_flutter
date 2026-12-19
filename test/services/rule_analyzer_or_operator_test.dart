@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:html/parser.dart' show parse;

void main() {
  group('RuleAnalyzer OR Operator Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test(
      'should handle || operator and return first successful result',
      () async {
        // HTML with only .search_book class
        final html = '''
        <html>
          <body>
            <div class="search_book">
              <span class="name">Book Title</span>
            </div>
          </body>
        </html>
      ''';

        final document = parse(html);

        // Rule: try .wrong_class first, then .search_book
        final rule = '.wrong_class||.search_book';

        final result = await analyzer.analyze(rule, document);

        // Should find .search_book even though .wrong_class doesn't exist
        expect(result, isNotNull);
        expect(result, isList);
        expect((result as List).length, greaterThan(0));
      },
    );

    test('should handle multiple || operators', () async {
      final html = '''
        <html>
          <body>
            <div class="third_option">
              <span>Found</span>
            </div>
          </body>
        </html>
      ''';

      final document = parse(html);

      // Rule: try three options, last one exists
      final rule = '.first_option||.second_option||.third_option';

      final result = await analyzer.analyze(rule, document);

      expect(result, isNotNull);
      expect(result, isList);
      expect((result as List).length, greaterThan(0));
    });

    test('should handle || in attribute extraction', () async {
      final html = '''
        <html>
          <body>
            <div class="book">
              <span class="title">Test Book</span>
            </div>
          </body>
        </html>
      ''';

      final document = parse(html);

      // First get the book element
      final bookElements = await analyzer.analyze('.book', document);
      expect(bookElements, isList);
      expect((bookElements as List).isNotEmpty, isTrue);

      final bookElement = bookElements.first;

      // Rule: try .wrong_name first, then .title, extract text
      final rule = '.wrong_name||.title@text';

      final result = await analyzer.analyze(rule, bookElement);

      expect(result, equals('Test Book'));
    });

    test('should handle || operator with complex selectors', () async {
      final html = '''
        <html>
          <body>
            <div class="list">
              <li class="item">
                <a href="/book/1">Book 1</a>
              </li>
            </div>
          </body>
        </html>
      ''';

      final document = parse(html);

      // Rule: try multiple complex selectors
      final rule = '.container .book||.list .item';

      final result = await analyzer.analyze(rule, document);

      expect(result, isNotNull);
      expect(result, isList);
      expect((result as List).length, greaterThan(0));
    });

    test('should return null if all || options fail', () async {
      final html = '''
        <html>
          <body>
            <div class="content">Nothing</div>
          </body>
        </html>
      ''';

      final document = parse(html);

      // Rule: all non-existent classes
      final rule = '.option1||.option2||.option3';

      final result = await analyzer.analyze(rule, document);

      // All options failed, should return empty list or null
      expect(result == null || (result is List && result.isEmpty), isTrue);
    });

    test('should not split || inside regex patterns', () async {
      final html = '<div class="book">Title: Test Book</div>';
      final document = parse(html);

      // Rule with regex containing ||
      final rule = '.book@text##Title: (.*)||Description';

      final result = await analyzer.analyze(rule, document);

      // Should extract "Test Book" using the regex
      expect(result, isNotNull);
    });
  });
}
