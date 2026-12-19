/// Comprehensive tests for AnalyzeByXPath (XPath analyzer)
/// Tests XPath expression evaluation used in Legado book sources

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_xpath.dart';
import '../../fixtures/rule_test_cases.dart';

void main() {
  group('AnalyzeByXPath - Basic XPath Tests', () {
    group('Simple Element Selection', () {
      test('should select elements by tag name', () async {
        // Arrange
        const html = '''
          <html>
            <body>
              <div>Content 1</div>
              <div>Content 2</div>
            </body>
          </html>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getStringList('//div');

        // Assert
        expect(result, isNotEmpty);
        expect(result, contains('Content 1'));
        expect(result, contains('Content 2'));
      });

      test('should select element by class attribute', () async {
        // Arrange
        const html = '''
          <div class="title">Book Title</div>
          <div class="author">Author Name</div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//div[@class="title"]');

        // Assert
        expect(result, equals('Book Title'));
      });

      test('should select element by id attribute', () async {
        // Arrange
        const html = '''
          <div id="content">Main Content</div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//div[@id="content"]');

        // Assert
        expect(result, equals('Main Content'));
      });
    });

    group('Text Extraction', () {
      test('should extract text with text() function', () async {
        // Arrange
        const html = '''
          <div class="title">Book Title</div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//div[@class="title"]/text()');

        // Assert
        expect(result, equals('Book Title'));
      });

      test('should extract text from multiple elements', () async {
        // Arrange
        const html = '''
          <ul>
            <li>Item 1</li>
            <li>Item 2</li>
            <li>Item 3</li>
          </ul>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getStringList('//li/text()');

        // Assert
        expect(result.length, equals(3));
        expect(result, containsAllInOrder(['Item 1', 'Item 2', 'Item 3']));
      });

      test('should handle nested text extraction', () async {
        // Arrange
        const html = '''
          <div class="container">
            <span class="name">John</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString(
          '//div[@class="container"]/span[@class="name"]/text()',
        );

        // Assert
        expect(result, equals('John'));
      });
    });

    group('Attribute Extraction', () {
      test('should extract href attribute', () async {
        // Arrange
        const html = '<a href="http://example.com/book/123">Link</a>';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//a/@href');

        // Assert
        expect(result, equals('http://example.com/book/123'));
      });

      test('should extract src attribute from image', () async {
        // Arrange
        const html = '<img src="/images/cover.jpg" alt="Cover"/>';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//img/@src');

        // Assert
        expect(result, equals('/images/cover.jpg'));
      });

      test('should extract multiple href attributes', () async {
        // Arrange
        const html = '''
          <div>
            <a href="/page1">Link 1</a>
            <a href="/page2">Link 2</a>
            <a href="/page3">Link 3</a>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getStringList('//a/@href');

        // Assert
        expect(result.length, equals(3));
        expect(result, containsAllInOrder(['/page1', '/page2', '/page3']));
      });
    });

    group('Position and Index Selection', () {
      test('should select first element with position()=1', () async {
        // Arrange
        const html = '''
          <ul>
            <li>First</li>
            <li>Second</li>
            <li>Third</li>
          </ul>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//li[position()=1]/text()');

        // Assert
        expect(result, equals('First'));
      });

      test('should select elements with position() > 1', () async {
        // Arrange
        const html = '''
          <ul>
            <li>Header</li>
            <li>Item 1</li>
            <li>Item 2</li>
          </ul>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getStringList(
          '//li[position()>1]/text()',
        );

        // Assert
        expect(result.length, equals(2));
        expect(result, containsAllInOrder(['Item 1', 'Item 2']));
      });

      test('should select last element', () async {
        // Arrange
        const html = '''
          <ul>
            <li>First</li>
            <li>Second</li>
            <li>Last</li>
          </ul>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//li[last()]/text()');

        // Assert
        expect(result, equals('Last'));
      });
    });

    group('Absolute vs Relative Paths', () {
      test('should handle absolute XPath', () async {
        // Arrange
        const html = '''
          <html>
            <body>
              <div id="content">
                <span>Text</span>
              </div>
            </body>
          </html>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('/html/body/div/span/text()');

        // Assert
        expect(result, equals('Text'));
      });

      test('should handle relative XPath', () async {
        // Arrange
        const html = '''
          <div>
            <span>Content</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//span/text()');

        // Assert
        expect(result, equals('Content'));
      });
    });

    group('Rule Chaining (&&, ||, %%)', () {
      test('should chain rules with && operator', () async {
        // Arrange
        const html = '''
          <div>
            <span class="category">Fantasy</span>
            <span class="status">Complete</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString(
          '//span[@class="category"]/text()&&//span[@class="status"]/text()',
        );

        // Assert
        expect(result, contains('Fantasy'));
        expect(result, contains('Complete'));
      });

      test('should use first match with || operator', () async {
        // Arrange
        const html = '''
          <div>
            <span class="title">Title Text</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString(
          '//span[@class="title"]/text()||//span[@class="name"]/text()',
        );

        // Assert
        expect(result, equals('Title Text'));
      });

      test('should try alternatives with || until success', () async {
        // Arrange
        const html = '''
          <div>
            <span class="alternative">Alt Text</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString(
          '//span[@class="missing"]/text()||//span[@class="alternative"]/text()',
        );

        // Assert
        expect(result, equals('Alt Text'));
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
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getStringList(
          '//span[@class="name"]/text()%%//span[@class="author"]/text()',
        );

        // Assert
        expect(result.length, equals(4));
        expect(result[0], contains('Name1'));
        expect(result[1], contains('Author1'));
        expect(result[2], contains('Name2'));
        expect(result[3], contains('Author2'));
      });
    });

    group('Complex Selectors', () {
      test('should handle contains() function', () async {
        // Arrange
        const html = '''
          <div>
            <span class="book-title">Title</span>
            <span class="book-author">Author</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString(
          '//span[contains(@class, "book")]/text()',
        );

        // Assert
        expect(result, isNotEmpty);
      });

      test('should handle and operator in predicates', () async {
        // Arrange
        const html = '''
          <div>
            <span class="item" id="special">Special Item</span>
            <span class="item">Regular Item</span>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString(
          '//span[@class="item" and @id="special"]/text()',
        );

        // Assert
        expect(result, equals('Special Item'));
      });

      test('should select parent and child relationship', () async {
        // Arrange
        const html = '''
          <table>
            <tr>
              <td>Cell 1</td>
              <td>Cell 2</td>
            </tr>
          </table>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getStringList('//tr/td/text()');

        // Assert
        expect(result.length, equals(2));
        expect(result, containsAllInOrder(['Cell 1', 'Cell 2']));
      });
    });

    group('XML Content Handling', () {
      test('should parse XML content', () async {
        // Arrange
        const xml = '''<?xml version="1.0"?>
          <root>
            <item>Content 1</item>
            <item>Content 2</item>
          </root>
        ''';
        final analyzer = AnalyzeByXPath(xml);

        // Act
        final result = await analyzer.getStringList('//item/text()');

        // Assert
        expect(result.length, equals(2));
        expect(result, containsAllInOrder(['Content 1', 'Content 2']));
      });

      test('should handle XML attributes', () async {
        // Arrange
        const xml = '''<?xml version="1.0"?>
          <root>
            <book id="123" title="Test Book"/>
          </root>
        ''';
        final analyzer = AnalyzeByXPath(xml);

        // Act
        final resultId = await analyzer.getString('//book/@id');
        final resultTitle = await analyzer.getString('//book/@title');

        // Assert
        expect(resultId, equals('123'));
        expect(resultTitle, equals('Test Book'));
      });
    });

    group('Edge Cases and Error Handling', () {
      test('should handle empty XPath gracefully', () async {
        // Arrange
        const html = '<div>Content</div>';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('');

        // Assert
        expect(result, isNull);
      });

      test('should handle non-matching XPath', () async {
        // Arrange
        const html = '<div>Content</div>';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//span[@class="nonexistent"]');

        // Assert
        expect(result, isNull);
      });

      test('should handle malformed HTML gracefully', () async {
        // Arrange
        const html = '<div><span>Unclosed tags';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//span/text()');

        // Assert
        expect(result, equals('Unclosed tags'));
      });

      test('should return null for empty document', () async {
        // Arrange
        const html = '';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//div');

        // Assert
        expect(result, isNull);
      });

      test('should handle special characters in text', () async {
        // Arrange
        const html = '<div>Special: &lt;&gt;&amp;&quot;</div>';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final result = await analyzer.getString('//div/text()');

        // Assert
        expect(result, isNotEmpty);
        expect(result, contains('Special'));
      });
    });

    group('Real-world Book Source Tests', () {
      test('should extract book information from typical structure', () async {
        // Arrange
        const html = '''
          <div id="info">
            <h1>诡秘之主</h1>
            <p>作者：爱潜水的乌贼</p>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final title = await analyzer.getString('//div[@id="info"]/h1/text()');
        final author = await analyzer.getString('//div[@id="info"]/p/text()');

        // Assert
        expect(title, equals('诡秘之主'));
        expect(author, contains('爱潜水的乌贼'));
      });

      test('should extract chapter list', () async {
        // Arrange
        const html = '''
          <div id="list">
            <dl>
              <dt>目录</dt>
              <dd><a href="/1.html">第一章</a></dd>
              <dd><a href="/2.html">第二章</a></dd>
              <dd><a href="/3.html">第三章</a></dd>
            </dl>
          </div>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final chapters = await analyzer.getStringList('//dd/a/text()');
        final urls = await analyzer.getStringList('//dd/a/@href');

        // Assert
        expect(chapters.length, equals(3));
        expect(urls.length, equals(3));
        expect(chapters, containsAllInOrder(['第一章', '第二章', '第三章']));
        expect(urls, containsAllInOrder(['/1.html', '/2.html', '/3.html']));
      });

      test('should extract search results from table', () async {
        // Arrange
        const html = '''
          <table>
            <tr><th>书名</th><th>作者</th></tr>
            <tr>
              <td><a href="/book/1">Book 1</a></td>
              <td>Author 1</td>
            </tr>
            <tr>
              <td><a href="/book/2">Book 2</a></td>
              <td>Author 2</td>
            </tr>
          </table>
        ''';
        final analyzer = AnalyzeByXPath(html);

        // Act
        final bookNames = await analyzer.getStringList(
          '//tr[position()>1]/td[1]/a/text()',
        );
        final authors = await analyzer.getStringList(
          '//tr[position()>1]/td[2]/text()',
        );

        // Assert
        expect(bookNames.length, equals(2));
        expect(authors.length, equals(2));
        expect(bookNames, containsAllInOrder(['Book 1', 'Book 2']));
        expect(authors, containsAllInOrder(['Author 1', 'Author 2']));
      });
    });

    group('Performance Tests', () {
      test('should handle large document efficiently', () async {
        // Arrange - create large HTML with 500 list items
        final htmlBuffer = StringBuffer('<ul>');
        for (int i = 0; i < 500; i++) {
          htmlBuffer.write('<li>Item $i</li>');
        }
        htmlBuffer.write('</ul>');
        final analyzer = AnalyzeByXPath(htmlBuffer.toString());

        // Act
        final stopwatch = Stopwatch()..start();
        final result = await analyzer.getStringList('//li/text()');
        stopwatch.stop();

        // Assert
        expect(result.length, equals(500));
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(1000),
          reason: 'Should process 500 items in less than 1 second',
        );
      });
    });
  });

  group('AnalyzeByXPath - Integration Tests', () {
    for (final testCase in XPathTestCases.basicXPath) {
      test(testCase.name, () async {
        // Arrange
        final analyzer = AnalyzeByXPath(testCase.html!);

        // Act
        final result = await analyzer.getStringList(testCase.rule);

        // Assert
        expect(result, equals(testCase.expected), reason: testCase.description);
      });
    }
  });
}
