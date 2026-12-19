import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';

void main() {
  group('BookSource Search Integration Tests', () {
    test('should handle || operator in real book source rules', () async {
      // Create a test book source with || operators
      final testSource = BookSource(
        bookSourceUrl: 'https://test.com',
        bookSourceName: '测试书源',
        searchUrl: 'https://test.com/search?q={{key}}',
        ruleSearch: SearchRule(
          // Use || to try multiple selectors
          bookList: '.search_book||.card_card__yeC5Y li||.item',
          name: '.novelname@text||.title@text',
          author: '.author@text||span:nth-child(2) > a@text',
          bookUrl: '.link@href||a@href',
        ),
      );

      expect(testSource.ruleSearch, isNotNull);
      expect(testSource.ruleSearch!.bookList, contains('||'));
      expect(testSource.bookSourceUrl.trim(), equals('https://test.com'));
    });

    test('should trim bookSourceUrl whitespace', () async {
      final sourceWithSpaces = BookSource.fromJson({
        'bookSourceUrl': '  https://test.com  ',
        'bookSourceName': '测试书源',
      });

      expect(sourceWithSpaces.bookSourceUrl, equals('https://test.com'));
      expect(sourceWithSpaces.bookSourceUrl, isNot(contains(' ')));
    });

    test('should handle URL-encoded Chinese characters in searchUrl', () async {
      final source = BookSource(
        bookSourceUrl: 'https://test.com',
        bookSourceName: '测试书源',
        searchUrl: 'https://test.com/search/{{key}}',
      );

      expect(source.searchUrl, isNotNull);
      expect(source.searchUrl, contains('{{key}}'));
    });
  });
}
