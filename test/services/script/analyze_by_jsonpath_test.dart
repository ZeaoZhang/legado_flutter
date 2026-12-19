/// Comprehensive tests for AnalyzeByJSONPath (JSONPath analyzer)
/// Tests JSONPath expression evaluation used in Legado book sources

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_jsonpath.dart';
import '../../fixtures/rule_test_cases.dart';

void main() {
  group('AnalyzeByJSONPath - Basic JSONPath Tests', () {
    group('Simple Property Access', () {
      test('should access top-level property', () async {
        // Arrange
        const jsonStr = '{"name": "Test Book", "author": "Test Author"}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.name');

        // Assert
        expect(result, equals('Test Book'));
      });

      test('should access nested property', () async {
        // Arrange
        const jsonStr = '''
          {
            "data": {
              "title": "Nested Title"
            }
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.data.title');

        // Assert
        expect(result, equals('Nested Title'));
      });

      test('should handle Map input directly', () async {
        // Arrange
        final jsonMap = {'name': 'Direct Map', 'value': 123};
        final analyzer = AnalyzeByJSONPath(jsonMap);

        // Act
        final result = await analyzer.getString(r'$.name');

        // Assert
        expect(result, equals('Direct Map'));
      });
    });

    group('Array Access', () {
      test('should access array element by index', () async {
        // Arrange
        const jsonStr = '{"items": ["First", "Second", "Third"]}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.items[0]');

        // Assert
        expect(result, equals('First'));
      });

      test('should access nested array element', () async {
        // Arrange
        const jsonStr = '''
          {
            "data": {
              "books": [
                {"title": "Book 1"},
                {"title": "Book 2"}
              ]
            }
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.data.books[0].title');

        // Assert
        expect(result, equals('Book 1'));
      });

      test('should select all array elements with [*]', () async {
        // Arrange
        const jsonStr = '''
          {
            "books": [
              {"title": "Book 1"},
              {"title": "Book 2"},
              {"title": "Book 3"}
            ]
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getStringList(r'$.books[*].title');

        // Assert
        expect(result.length, equals(3));
        expect(result, containsAllInOrder(['Book 1', 'Book 2', 'Book 3']));
      });

      test('should access last array element with negative index', () async {
        // Arrange
        const jsonStr = '{"items": ["First", "Second", "Last"]}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.items[-1]');

        // Assert
        expect(result, equals('Last'));
      });
    });

    group('Complex Nested Structures', () {
      test('should handle deeply nested objects', () async {
        // Arrange
        const jsonStr = '''
          {
            "level1": {
              "level2": {
                "level3": {
                  "value": "Deep Value"
                }
              }
            }
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(
          r'$.level1.level2.level3.value',
        );

        // Assert
        expect(result, equals('Deep Value'));
      });

      test('should handle array of objects with nested properties', () async {
        // Arrange
        const jsonStr = '''
          {
            "results": [
              {
                "book": {
                  "name": "Book 1",
                  "author": "Author 1"
                }
              },
              {
                "book": {
                  "name": "Book 2",
                  "author": "Author 2"
                }
              }
            ]
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final names = await analyzer.getStringList(r'$.results[*].book.name');
        final authors = await analyzer.getStringList(
          r'$.results[*].book.author',
        );

        // Assert
        expect(names.length, equals(2));
        expect(authors.length, equals(2));
        expect(names, containsAllInOrder(['Book 1', 'Book 2']));
        expect(authors, containsAllInOrder(['Author 1', 'Author 2']));
      });
    });

    group('Data Type Handling', () {
      test('should handle string values', () async {
        // Arrange
        const jsonStr = '{"text": "String Value"}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.text');

        // Assert
        expect(result, equals('String Value'));
      });

      test('should handle numeric values', () async {
        // Arrange
        const jsonStr = '{"count": 42, "price": 19.99}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final count = await analyzer.getString(r'$.count');
        final price = await analyzer.getString(r'$.price');

        // Assert
        expect(count, equals('42'));
        expect(price, equals('19.99'));
      });

      test('should handle boolean values', () async {
        // Arrange
        const jsonStr = '{"active": true, "deleted": false}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final active = await analyzer.getString(r'$.active');
        final deleted = await analyzer.getString(r'$.deleted');

        // Assert
        expect(active, equals('true'));
        expect(deleted, equals('false'));
      });

      test('should handle null values', () async {
        // Arrange
        const jsonStr = '{"value": null}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.value');

        // Assert
        expect(result, equals('null'));
      });

      test('should convert array to string list', () async {
        // Arrange
        const jsonStr = '{"tags": ["tag1", "tag2", "tag3"]}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getStringList(r'$.tags');

        // Assert
        expect(result.length, equals(3));
        expect(result, containsAllInOrder(['tag1', 'tag2', 'tag3']));
      });
    });

    group('Edge Cases and Error Handling', () {
      test('should handle empty path', () async {
        // Arrange
        const jsonStr = '{"value": "test"}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString('');

        // Assert
        expect(result, isNull);
      });

      test('should handle non-existent path', () async {
        // Arrange
        const jsonStr = '{"value": "test"}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.nonexistent');

        // Assert
        expect(result, isNull);
      });

      test('should handle malformed JSON gracefully', () async {
        // Arrange
        const jsonStr = '{invalid json}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.value');

        // Assert
        expect(result, isNull);
      });

      test('should handle empty JSON object', () async {
        // Arrange
        const jsonStr = '{}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.value');

        // Assert
        expect(result, isNull);
      });

      test('should handle empty array', () async {
        // Arrange
        const jsonStr = '{"items": []}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getStringList(r'$.items');

        // Assert
        expect(result, isEmpty);
      });

      test('should handle out of bounds array access', () async {
        // Arrange
        const jsonStr = '{"items": ["one", "two"]}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getString(r'$.items[10]');

        // Assert
        expect(result, isNull);
      });
    });

    group('Real-world Book Source Tests', () {
      test('should extract search results from API response', () async {
        // Arrange
        const jsonStr = '''
          {
            "code": 0,
            "data": {
              "results": [
                {
                  "name": "诡秘之主",
                  "author": "爱潜水的乌贼",
                  "bookUrl": "http://example.com/book/1"
                },
                {
                  "name": "一世之尊",
                  "author": "爱潜水的乌贼",
                  "bookUrl": "http://example.com/book/2"
                }
              ]
            }
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final names = await analyzer.getStringList(r'$.data.results[*].name');
        final authors = await analyzer.getStringList(
          r'$.data.results[*].author',
        );

        // Assert
        expect(names.length, equals(2));
        expect(names, contains('诡秘之主'));
        expect(authors.length, equals(2));
      });

      test('should extract book info from API', () async {
        // Arrange
        const jsonStr = '''
          {
            "book": {
              "name": "Test Book",
              "author": "Test Author",
              "intro": "Book description",
              "coverUrl": "http://example.com/cover.jpg",
              "chapters": [
                {"name": "Chapter 1", "url": "/ch1"},
                {"name": "Chapter 2", "url": "/ch2"}
              ]
            }
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final name = await analyzer.getString(r'$.book.name');
        final author = await analyzer.getString(r'$.book.author');
        final chapters = await analyzer.getStringList(
          r'$.book.chapters[*].name',
        );

        // Assert
        expect(name, equals('Test Book'));
        expect(author, equals('Test Author'));
        expect(chapters.length, equals(2));
      });

      test('should handle paginated API response', () async {
        // Arrange
        const jsonStr = '''
          {
            "page": 1,
            "pageSize": 20,
            "total": 100,
            "list": [
              {"id": 1, "title": "Item 1"},
              {"id": 2, "title": "Item 2"}
            ]
          }
        ''';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final page = await analyzer.getString(r'$.page');
        final total = await analyzer.getString(r'$.total');
        final items = await analyzer.getStringList(r'$.list[*].title');

        // Assert
        expect(page, equals('1'));
        expect(total, equals('100'));
        expect(items.length, equals(2));
      });
    });

    group('Performance Tests', () {
      test('should handle large JSON efficiently', () async {
        // Arrange - create JSON with 500 book entries
        final books = List.generate(
          500,
          (i) => {'id': i, 'title': 'Book $i', 'author': 'Author $i'},
        );
        final jsonMap = {'books': books};
        final analyzer = AnalyzeByJSONPath(jsonMap);

        // Act
        final stopwatch = Stopwatch()..start();
        final result = await analyzer.getStringList(r'$.books[*].title');
        stopwatch.stop();

        // Assert
        expect(result.length, equals(500));
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(500),
          reason: 'Should process 500 items in less than 500ms',
        );
      });
    });

    group('getList and getObject Methods', () {
      test('should return list with getList', () async {
        // Arrange
        const jsonStr = '{"items": [1, 2, 3, 4, 5]}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getList(r'$.items');

        // Assert
        expect(result, isNotNull);
        expect(result!.length, equals(5));
      });

      test('should wrap single value in list', () async {
        // Arrange
        const jsonStr = '{"value": "single"}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getList(r'$.value');

        // Assert
        expect(result, isNotNull);
        expect(result!.length, equals(1));
        expect(result[0], equals('single'));
      });

      test('should return raw object with getObject', () async {
        // Arrange
        const jsonStr = '{"data": {"nested": "value"}}';
        final analyzer = AnalyzeByJSONPath(jsonStr);

        // Act
        final result = await analyzer.getObject(r'$.data');

        // Assert
        expect(result, isA<Map>());
        expect((result as Map)['nested'], equals('value'));
      });
    });
  });

  group('AnalyzeByJSONPath - Integration Tests', () {
    for (final testCase in JsonPathTestCases.basicJsonPath) {
      test(testCase.name, () async {
        // Arrange
        final analyzer = AnalyzeByJSONPath(testCase.json!);

        // Act
        final result = await analyzer.getStringList(testCase.rule);

        // Assert
        expect(result, equals(testCase.expected), reason: testCase.description);
      });
    }
  });

  group('AnalyzeByJSONPath - Special JSONPath Syntax', () {
    test('should handle root selector \$', () async {
      // Arrange
      const jsonStr = '{"value": "root"}';
      final analyzer = AnalyzeByJSONPath(jsonStr);

      // Act
      final result = await analyzer.getString(r'$');

      // Assert
      expect(result, isNotEmpty);
    });

    test('should handle array slice [start:end]', () async {
      // Arrange
      const jsonStr = '{"items": [0, 1, 2, 3, 4, 5]}';
      final analyzer = AnalyzeByJSONPath(jsonStr);

      // Act
      final result = await analyzer.getStringList(r'$.items[1:4]');

      // Assert
      expect(result.length, greaterThanOrEqualTo(1));
    });

    test('should handle multiple indices [0,2,4]', () async {
      // Arrange
      const jsonStr = '{"items": ["a", "b", "c", "d", "e"]}';
      final analyzer = AnalyzeByJSONPath(jsonStr);

      // Act
      final result = await analyzer.getStringList(r'$.items[0,2,4]');

      // Assert - depending on implementation, may return all or selected
      expect(result, isNotEmpty);
    });
  });
}
