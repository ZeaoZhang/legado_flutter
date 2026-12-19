/// Comprehensive tests for AnalyzeByJSoup (CSS/JSoup selector analyzer)
/// Tests all CSS selector rule types used in Legado book sources

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_jsoup.dart';
import '../../fixtures/rule_test_cases.dart';

void main() {
  group('AnalyzeByJSoup - CSS Selector Tests', () {
    group('Basic CSS Selectors', () {
      for (final testCase in CssSelectorTestCases.basicSelectors) {
        test(testCase.name, () async {
          // Arrange
          final analyzer = AnalyzeByJSoup(testCase.html!);

          // Act
          final result = await analyzer.getStringList(testCase.rule);

          // Assert
          expect(
            result,
            equals(testCase.expected),
            reason: testCase.description,
          );
        });
      }

      test('should handle empty HTML gracefully', () async {
        // Arrange
        final analyzer = AnalyzeByJSoup('');

        // Act
        final result = await analyzer.getStringList('.title@text');

        // Assert
        expect(result, isEmpty);
      });

      test('should handle malformed HTML gracefully', () async {
        // Arrange
        final analyzer = AnalyzeByJSoup('<div><span>Unclosed tags');

        // Act
        final result = await analyzer.getStringList('div span@text');

        // Assert
        expect(result, contains('Unclosed tags'));
      });
    });

    group('Attribute Extraction', () {
      for (final testCase in CssSelectorTestCases.attributeExtraction) {
        test(testCase.name, () async {
          // Arrange
          final analyzer = AnalyzeByJSoup(testCase.html!);

          // Act
          final result = await analyzer.getStringList(testCase.rule);

          // Assert
          expect(
            result,
            equals(testCase.expected),
            reason: testCase.description,
          );
        });
      }

      test('should extract custom attributes', () async {
        // Arrange
        const html = '<div data-id="123" data-name="test">Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final resultId = await analyzer.getString('div@data-id');
        final resultName = await analyzer.getString('div@data-name');

        // Assert
        expect(resultId, equals('123'));
        expect(resultName, equals('test'));
      });

      test('should return empty when attribute not found', () async {
        // Arrange
        const html = '<div>Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getStringList('div@href');

        // Assert
        expect(result, isEmpty);
      });
    });

    group('Index-based Selection', () {
      for (final testCase in CssSelectorTestCases.indexSelection) {
        test(testCase.name, () async {
          // Arrange
          final analyzer = AnalyzeByJSoup(testCase.html!);

          // Act
          final result = await analyzer.getStringList(testCase.rule);

          // Assert
          expect(
            result,
            equals(testCase.expected),
            reason: testCase.description,
          );
        });
      }

      test('should handle negative index (-1 for last element)', () async {
        // Arrange
        const html = '<ul><li>First</li><li>Second</li><li>Last</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getStringList('li.-1@text');

        // Assert
        expect(result, contains('Last'));
      });

      test('should handle range selection [1:3]', () async {
        // Arrange
        const html =
            '<ul><li>0</li><li>1</li><li>2</li><li>3</li><li>4</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getStringList('li.[1:3]@text');

        // Assert
        expect(result, containsAllInOrder(['1', '2']));
      });

      test('should handle out of range index gracefully', () async {
        // Arrange
        const html = '<ul><li>Only</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getStringList('li.10@text');

        // Assert
        expect(result, isEmpty);
      });
    });

    group('Rule Chaining (&&, ||, %%)', () {
      for (final testCase in CssSelectorTestCases.ruleChaining) {
        test(testCase.name, () async {
          // Arrange
          final analyzer = AnalyzeByJSoup(testCase.html!);

          // Act
          final result = await analyzer.getStringList(testCase.rule);

          // Assert
          expect(
            result,
            equals(testCase.expected),
            reason: testCase.description,
          );
        });
      }

      test('should handle logical OR (||) and stop at first match', () async {
        // Arrange
        const html = '<div><span class="title">Title</span></div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act - title exists, so book-name should not be evaluated
        final result = await analyzer.getString('.title@text||.book-name@text');

        // Assert
        expect(result, equals('Title'));
      });

      test('should try all options with || until one succeeds', () async {
        // Arrange
        const html = '<div><span class="alternative">Alt Title</span></div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString(
          '.title@text||.book-name@text||.alternative@text',
        );

        // Assert
        expect(result, equals('Alt Title'));
      });

      test('should interleave results with %% operator', () async {
        // Arrange
        const html = '''
          <div>
            <span class="name">Name1</span>
            <span class="name">Name2</span>
            <span class="author">Author1</span>
            <span class="author">Author2</span>
          </div>
        ''';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getStringList('.name@text%%.author@text');

        // Assert - should interleave: Name1, Author1, Name2, Author2
        expect(result.length, equals(4));
        expect(result[0], contains('Name1'));
        expect(result[1], contains('Author1'));
        expect(result[2], contains('Name2'));
        expect(result[3], contains('Author2'));
      });
    });

    group('Text Replacement (##)', () {
      for (final testCase in CssSelectorTestCases.textReplacement) {
        test(testCase.name, () async {
          // Arrange
          final analyzer = AnalyzeByJSoup(testCase.html!);

          // Act
          final result = await analyzer.getStringList(testCase.rule);

          // Assert
          expect(
            result,
            equals(testCase.expected),
            reason: testCase.description,
          );
        });
      }

      test('should handle multiple ## replacement patterns', () async {
        // Arrange
        const html = '<div class="text">Prefix1: Prefix2: Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString(
          '.text@text##Prefix1: ##Prefix2: ',
        );

        // Assert
        expect(result, equals('Content'));
      });

      test('should not replace if pattern not found', () async {
        // Arrange
        const html = '<div class="text">Original Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString('.text@text##NotFound');

        // Assert
        expect(result, equals('Original Content'));
      });
    });

    group('Real-world Book Source Rules', () {
      for (final testCase in CssSelectorTestCases.realWorldRules) {
        test(testCase.name, () async {
          // Arrange
          final analyzer = AnalyzeByJSoup(testCase.html!);

          // Act
          final result = await analyzer.getStringList(testCase.rule);

          // Assert
          expect(
            result.length,
            greaterThan(0),
            reason:
                'Should find at least one match for: ${testCase.description}',
          );
        });
      }

      test(
        'should handle complex real-world selector: class.grid@tag.tr!0',
        () async {
          // Arrange
          const html = '''
          <table class="grid">
            <tr><th>书名</th><th>作者</th></tr>
            <tr><td>诡秘之主</td><td>爱潜水的乌贼</td></tr>
            <tr><td>一世之尊</td><td>爱潜水的乌贼</td></tr>
          </table>
        ''';
          final analyzer = AnalyzeByJSoup(html);

          // Act
          final result = await analyzer.getElements('class.grid@tag.tr!0');

          // Assert - should get 2 rows, excluding header
          expect(result.length, equals(2));
        },
      );

      test('should extract nested attributes: tag.td.0@tag.a@href', () async {
        // Arrange
        const html = '''
          <tr>
            <td><a href="/book/12345/">诡秘之主</a></td>
            <td><a href="/book/67890/">一世之尊</a></td>
          </tr>
        ''';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString('tag.td.0@tag.a@href');

        // Assert
        expect(result, equals('/book/12345/'));
      });

      test('should handle combined rules with && and ##', () async {
        // Arrange
        const html = '''
          <div>
            <span class="category">奇幻</span>
            <span class="status">完结</span>
            <span class="chapter">正文 第一千章 尾声</span>
          </div>
        ''';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString(
          '.category@text&&\n.status@text',
        );

        // Assert
        expect(result, contains('奇幻'));
        expect(result, contains('完结'));
      });
    });

    group('Edge Cases and Error Handling', () {
      test('should handle null or empty rule', () async {
        // Arrange
        const html = '<div>Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result1 = await analyzer.getStringList('');
        final result2 = await analyzer.getString('');

        // Assert
        expect(result1, isEmpty);
        expect(result2, isNull);
      });

      test('should handle rule with no matching elements', () async {
        // Arrange
        const html = '<div>Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getStringList('.nonexistent@text');

        // Assert
        expect(result, isEmpty);
      });

      test('should handle deeply nested selectors', () async {
        // Arrange
        const html = '''
          <div class="container">
            <div class="content">
              <ul class="list">
                <li class="item">
                  <span class="text">Deep Content</span>
                </li>
              </ul>
            </div>
          </div>
        ''';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString(
          '.container .content .list .item .text@text',
        );

        // Assert
        expect(result, equals('Deep Content'));
      });

      test('should handle @CSS: prefix (case-insensitive)', () async {
        // Arrange
        const html = '<div class="title">Test</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result1 = await analyzer.getString('@CSS:.title@text');
        final result2 = await analyzer.getString('@css:.title@text');
        final result3 = await analyzer.getString('@Css:.title@text');

        // Assert
        expect(result1, equals('Test'));
        expect(result2, equals('Test'));
        expect(result3, equals('Test'));
      });

      test('should handle whitespace in selectors', () async {
        // Arrange
        const html = '<div class="my title">Content</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString('.my.title@text');

        // Assert
        expect(result, equals('Content'));
      });

      test('should handle multiple results correctly with getString', () async {
        // Arrange
        const html = '<ul><li>A</li><li>B</li><li>C</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // Act - getString should join with newline
        final result = await analyzer.getString('li@text');

        // Assert
        expect(result, equals('A\nB\nC'));
      });

      test('should return first result with getString0', () async {
        // Arrange
        const html = '<ul><li>First</li><li>Second</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString0('li@text');

        // Assert
        expect(result, equals('First'));
      });

      test(
        'should return empty string when getString0 finds nothing',
        () async {
          // Arrange
          const html = '<div>Content</div>';
          final analyzer = AnalyzeByJSoup(html);

          // Act
          final result = await analyzer.getString0('.notfound@text');

          // Assert
          expect(result, equals(''));
        },
      );
    });

    group('Performance and Special Cases', () {
      test('should handle large HTML documents efficiently', () async {
        // Arrange - create large HTML with 1000 list items
        final htmlBuffer = StringBuffer('<ul>');
        for (int i = 0; i < 1000; i++) {
          htmlBuffer.write('<li class="item">Item $i</li>');
        }
        htmlBuffer.write('</ul>');
        final analyzer = AnalyzeByJSoup(htmlBuffer.toString());

        // Act
        final stopwatch = Stopwatch()..start();
        final result = await analyzer.getStringList('li.item@text');
        stopwatch.stop();

        // Assert
        expect(result.length, equals(1000));
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(1000),
          reason: 'Should process 1000 items in less than 1 second',
        );
      });

      test('should handle XML content with xml declaration', () async {
        // Arrange
        const xml = '<?xml version="1.0"?><root><item>Content</item></root>';
        final analyzer = AnalyzeByJSoup(xml);

        // Act
        final result = await analyzer.getString('item@text');

        // Assert
        expect(result, equals('Content'));
      });

      test('should preserve special characters in text', () async {
        // Arrange
        const html = '<div class="text">Special: &lt;&gt;&amp;&quot;</div>';
        final analyzer = AnalyzeByJSoup(html);

        // Act
        final result = await analyzer.getString('.text@text');

        // Assert
        expect(result, contains('<'));
        expect(result, contains('>'));
        expect(result, contains('&'));
      });
    });
  });

  group('AnalyzeByJSoup - Integration Tests', () {
    test('should work with real book source search rule', () async {
      // Arrange - from 新笔趣塔 book source
      const html = '''
        <table class="grid">
          <tr><th>书名</th><th>最新章节</th><th>作者</th><th>字数</th><th>分类</th><th>状态</th></tr>
          <tr>
            <td><a href="http://www.xbiquta.com/12345/">诡秘之主</a></td>
            <td><a href="/12345/1000.html">第一千章 尾声</a></td>
            <td>爱潜水的乌贼</td>
            <td>389万</td>
            <td>奇幻</td>
            <td>完结</td>
          </tr>
        </table>
      ''';
      final analyzer = AnalyzeByJSoup(html);

      // Act - apply multiple rules
      final bookList = await analyzer.getElements('class.grid@tag.tr!0');
      expect(bookList.length, equals(1));

      final firstBook = AnalyzeByJSoup(bookList.first);
      final name = await firstBook.getString('tag.td.0@tag.a@text');
      final author = await firstBook.getString('tag.td.2@text');
      final bookUrl = await firstBook.getString('tag.td.0@tag.a@href');

      // Assert
      expect(name, equals('诡秘之主'));
      expect(author, equals('爱潜水的乌贼'));
      expect(bookUrl, equals('http://www.xbiquta.com/12345/'));
    });

    test('should work with real book info rule', () async {
      // Arrange
      const html = '''
        <div id="info">
          <h1>诡秘之主</h1>
          <p>作 者：爱潜水的乌贼</p>
          <p>更新时间：2023-05-01</p>
          <p>最后更新：<a href="#">第一千章 尾声</a></p>
        </div>
        <div id="intro">
          <p>蒸汽与机械的浪潮中，谁能触及非凡？</p>
        </div>
      ''';
      final analyzer = AnalyzeByJSoup(html);

      // Act
      final name = await analyzer.getString('id.info@tag.h1@text');
      final author = await analyzer.getString('id.info@tag.p.0@text##作 者：');
      final intro = await analyzer.getString('id.intro@text');

      // Assert
      expect(name, equals('诡秘之主'));
      expect(author, equals('爱潜水的乌贼'));
      expect(intro, contains('蒸汽与机械'));
    });
  });
}
