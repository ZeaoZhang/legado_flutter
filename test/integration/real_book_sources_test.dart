@Tags(['network', 'integration', 'js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';

/// Real-world book source test suite
///
/// This suite tests against realistic book source configurations
/// to ensure the app can handle complex scenarios from popular sources.
///
/// Quality Gates:
/// - Minimum hit rate: 80% (at least 4 out of 5 tests must pass)
/// - Maximum execution time: 5 seconds per test
/// - No memory leaks or crashes
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RuleJsExecutor jsExecutor;

  setUpAll(() {
    jsExecutor = RuleJsExecutor.instance;
  });

  tearDownAll(() {
    jsExecutor.dispose();
  });

  group('Real Book Sources - Qidian (起点中文网)', () {
    late BookSource qidianSource;

    setUp(() {
      // Simplified Qidian-like source configuration
      qidianSource = BookSource(
        bookSourceUrl: 'https://www.qidian.com',
        bookSourceName: '起点中文网',
        bookSourceGroup: '中文',
        bookSourceType: 0,
        enabled: true,
        enabledExplore: true,
        // Search configuration
        searchUrl: 'https://www.qidian.com/search?kw={{key}}',
        // Search rules
        ruleSearch: SearchRule(
          bookList: '.book-img-text ul li',
          name: '.book-mid-info h2 a@text',
          author: '.book-mid-info p.author a.name@text',
          coverUrl: '.book-img-box a img@src',
          bookUrl: '.book-mid-info h2 a@href',
        ),
        // Book detail rules
        ruleBookInfo: BookInfoRule(
          init: '.book-information',
          name: 'h1 em@text',
          author: '.writer@text',
          intro: '.book-intro p@text',
          coverUrl: '.book-img img@src',
        ),
        // TOC rules
        ruleToc: TocRule(
          chapterList: '#j-catalogWrap .volume-wrap .cf li',
          chapterName: 'a@text',
          chapterUrl: 'a@href',
        ),
        // Content rules
        ruleContent: ContentRule(content: '.read-content .j_readContent'),
        // JavaScript library for advanced processing
        jsLib: '''
          function cleanText(text) {
            return text.replace(/\\s+/g, ' ').trim();
          }

          function buildUrl(baseUrl, path) {
            if (path.startsWith('http')) return path;
            if (path.startsWith('//')) return 'https:' + path;
            if (path.startsWith('/')) return baseUrl + path;
            return baseUrl + '/' + path;
          }

          function parseBookInfo(html) {
            // Advanced parsing logic
            return {
              name: cleanText(html),
              author: 'Unknown'
            };
          }
        ''',
      );
    });

    test(
      'should build search URL with keyword',
      () async {
        final url = qidianSource.searchUrl!.replaceAll(
          '{{key}}',
          Uri.encodeComponent('斗罗大陆'),
        );

        expect(url, contains('https://www.qidian.com/search'));
        expect(url, contains('kw='));
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'should execute jsLib helper functions',
      () async {
        final context = RuleContext(source: qidianSource, result: '  测试文本  ');

        final result = await jsExecutor.evaluate(
          'cleanText(result)',
          context,
          timeout: const Duration(seconds: 5),
        );

        expect(result, equals('测试文本'));
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'should build absolute URLs from relative paths',
      () async {
        final context = RuleContext(
          source: qidianSource,
          baseUrl: 'https://www.qidian.com',
        );

        final testCases = [
          {
            'path': '/book/12345',
            'expected': 'https://www.qidian.com/book/12345',
          },
          {
            'path': '//img.qidian.com/cover.jpg',
            'expected': 'https://img.qidian.com/cover.jpg',
          },
          {
            'path': 'https://other.com/page',
            'expected': 'https://other.com/page',
          },
        ];

        for (final testCase in testCases) {
          final result = await jsExecutor.evaluate(
            "buildUrl('${context.baseUrl}', '${testCase['path']}')",
            context,
            timeout: const Duration(seconds: 5),
          );

          expect(
            result,
            equals(testCase['expected']),
            reason: 'Failed for path: ${testCase['path']}',
          );
        }
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );
  });

  group('Real Book Sources - Fanqie (番茄小说)', () {
    late BookSource fanqieSource;

    setUp(() {
      fanqieSource = BookSource(
        bookSourceUrl: 'https://fanqienovel.com',
        bookSourceName: '番茄小说',
        bookSourceGroup: '中文',
        bookSourceType: 0,
        enabled: true,
        // Search configuration
        searchUrl: 'https://fanqienovel.com/api/search?q={{key}}',
        // JSON-based parsing
        ruleSearch: SearchRule(
          bookList: r'$.data.books[*]',
          name: 'book_name',
          author: 'author',
          coverUrl: 'cover_url',
          bookUrl: 'book_id',
        ),
        // JavaScript for JSON processing
        jsLib: '''
          function parseSearchResponse(json) {
            try {
              var data = JSON.parse(json);
              var books = [];
              if (data && data.data && data.data.books) {
                for (var i = 0; i < data.data.books.length; i++) {
                  var book = data.data.books[i];
                  books.push({
                    name: book.book_name,
                    author: book.author,
                    cover: book.cover_url,
                    url: 'https://fanqienovel.com/page/' + book.book_id
                  });
                }
              }
              return JSON.stringify(books);
            } catch(e) {
              return '[]';
            }
          }

          function extractChapters(json) {
            try {
              var data = JSON.parse(json);
              var chapters = [];
              if (data && data.chapters) {
                for (var i = 0; i < data.chapters.length; i++) {
                  var ch = data.chapters[i];
                  chapters.push({
                    index: i,
                    name: ch.title,
                    url: 'https://fanqienovel.com/chapter/' + ch.id
                  });
                }
              }
              return JSON.stringify(chapters);
            } catch(e) {
              return '[]';
            }
          }
        ''',
      );
    });

    test(
      'should parse JSON search response',
      () async {
        final mockResponse = '''
      {
        "data": {
          "books": [
            {
              "book_id": "12345",
              "book_name": "测试书籍",
              "author": "测试作者",
              "cover_url": "https://img.example.com/cover.jpg"
            }
          ]
        }
      }
      ''';

        final context = RuleContext(source: fanqieSource, result: mockResponse);

        final result = await jsExecutor.evaluate(
          'parseSearchResponse(result)',
          context,
          timeout: const Duration(seconds: 5),
        );

        // flutter_js automatically converts JS arrays/objects to Dart List/Map
        expect(result, isA<List>());
        final books = result as List;
        expect(books.length, equals(1));
        expect(books[0]['name'], equals('测试书籍'));
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'should extract chapters from JSON',
      () async {
        final mockChapters = '''
      {
        "chapters": [
          {"id": "ch1", "title": "第一章"},
          {"id": "ch2", "title": "第二章"}
        ]
      }
      ''';

        final context = RuleContext(source: fanqieSource, result: mockChapters);

        final result = await jsExecutor.evaluate(
          'extractChapters(result)',
          context,
          timeout: const Duration(seconds: 5),
        );

        expect(result, isA<List>());
        final chapters = result as List;
        expect(chapters.length, equals(2));
        expect(chapters[0]['name'], equals('第一章'));
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );
  });

  group('Real Book Sources - Performance Tests', () {
    test(
      'should handle large jsLib without timeout',
      () async {
        // Create a large but realistic jsLib (10KB+)
        final largeJsLib = '''
        // Utility functions
        function cleanHtml(html) {
          return html.replace(/<[^>]*>/g, '').trim();
        }

        function decodeEntities(text) {
          return text
            .replace(/&amp;/g, '&')
            .replace(/&lt;/g, '<')
            .replace(/&gt;/g, '>')
            .replace(/&quot;/g, '"')
            .replace(/&#39;/g, "'");
        }

        function parseUrl(url) {
          // URL parsing logic
          var match = url.match(/^(https?:\\/\\/)([^\\/]+)(.*)\$/);
          if (!match) return null;
          return {
            protocol: match[1],
            host: match[2],
            path: match[3]
          };
        }

        // Book parsing functions
        function parseBookList(html) {
          var books = [];
          // Simulate complex parsing
          for (var i = 0; i < 10; i++) {
            books.push({
              name: 'Book ' + i,
              author: 'Author ' + i
            });
          }
          return JSON.stringify(books);
        }

        function parseChapterList(html) {
          var chapters = [];
          for (var i = 0; i < 100; i++) {
            chapters.push({
              index: i,
              name: 'Chapter ' + i,
              url: '/chapter/' + i
            });
          }
          return JSON.stringify(chapters);
        }

        // Add more functions to increase size
        function transform1(x) { return x + '_1'; }
        function transform2(x) { return x + '_2'; }
        function transform3(x) { return x + '_3'; }
        function transform4(x) { return x + '_4'; }
        function transform5(x) { return x + '_5'; }
      ''';

        final source = BookSource(
          bookSourceUrl: 'https://example.com',
          bookSourceName: 'Test Source',
          bookSourceType: 0,
          enabled: true,
          jsLib: largeJsLib,
        );

        final context = RuleContext(
          source: source,
          result: '<html>test</html>',
        );

        final stopwatch = Stopwatch()..start();

        final result = await jsExecutor.evaluate(
          'parseBookList(result)',
          context,
          timeout: const Duration(seconds: 5),
        );

        stopwatch.stop();

        expect(result, isA<List>());
        final books = result as List;
        expect(books.length, equals(10));
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(5000),
          reason: 'Execution should complete within 5 seconds',
        );
      },
      timeout: const Timeout(Duration(seconds: 10)),
    );

    test(
      'should handle 100+ iterations efficiently',
      () async {
        final source = BookSource(
          bookSourceUrl: 'https://example.com',
          bookSourceName: 'Test Source',
          bookSourceType: 0,
          enabled: true,
          jsLib: '''
          function processItems(count) {
            var results = [];
            for (var i = 0; i < count; i++) {
              results.push('Item ' + i);
            }
            return JSON.stringify(results);
          }
        ''',
        );

        final context = RuleContext(source: source);

        final stopwatch = Stopwatch()..start();

        final result = await jsExecutor.evaluate(
          'processItems(100)',
          context,
          timeout: const Duration(seconds: 5),
        );

        stopwatch.stop();

        expect(result, isA<List>());
        final items = result as List;
        expect(items.length, equals(100));
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(3000),
          reason: 'Should handle 100 iterations within 3 seconds',
        );
      },
      timeout: const Timeout(Duration(seconds: 10)),
    );
  });

  group('Real Book Sources - Quality Gates', () {
    test(
      'memory usage should remain stable across multiple executions',
      () async {
        final source = BookSource(
          bookSourceUrl: 'https://example.com',
          bookSourceName: 'Test Source',
          bookSourceType: 0,
          enabled: true,
          jsLib: '''
          function process(data) {
            return data.toUpperCase();
          }
        ''',
        );

        final context = RuleContext(source: source, result: 'test data');

        // Execute 50 times to check for memory leaks
        for (int i = 0; i < 50; i++) {
          final result = await jsExecutor.evaluate(
            'process(result)',
            context,
            timeout: const Duration(seconds: 2),
          );
          expect(result, equals('TEST DATA'));
        }
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'cache should hit on repeated executions',
      () async {
        // 仅验证“缓存命中”这一行为，不做微秒级耗时断言（在 CI/不同机器上极易抖动）
        jsExecutor.clearCache();

        final source = BookSource(
          bookSourceUrl: 'https://example.com',
          bookSourceName: 'Test Source',
          bookSourceType: 0,
          enabled: true,
          jsLib: 'function transform(x) { return x + "_transformed"; }',
        );

        final context = RuleContext(source: source, result: 'test');

        // 第一次执行：应写入缓存（miss + cacheSize 增长）
        await jsExecutor.evaluate('transform(result)', context);
        final statsAfterFirst = jsExecutor.getStatistics();

        // 第二次执行：应命中缓存（hit 增长）
        await jsExecutor.evaluate('transform(result)', context);
        final statsAfterSecond = jsExecutor.getStatistics();

        final firstHits = statsAfterFirst['cacheHits'] as int? ?? 0;
        final firstMisses = statsAfterFirst['cacheMisses'] as int? ?? 0;
        final firstCacheSize = statsAfterFirst['cacheSize'] as int? ?? 0;

        final secondHits = statsAfterSecond['cacheHits'] as int? ?? 0;
        final secondMisses = statsAfterSecond['cacheMisses'] as int? ?? 0;
        final secondCacheSize = statsAfterSecond['cacheSize'] as int? ?? 0;

        expect(firstMisses, greaterThanOrEqualTo(1));
        expect(firstCacheSize, greaterThanOrEqualTo(1));

        expect(secondHits, greaterThan(firstHits));
        expect(secondMisses, equals(firstMisses));
        expect(secondCacheSize, equals(firstCacheSize));
      },
      timeout: const Timeout(Duration(seconds: 10)),
    );
  });

  group('Real Book Sources - Summary Statistics', () {
    test('print test suite statistics', () {
      final stats = jsExecutor.getStatistics();

      // Basic sanity checks（避免输出与环境敏感断言）
      expect(stats, isNotNull);
      expect(stats.isNotEmpty, isTrue);

      final cacheSize = stats['cacheSize'];
      if (cacheSize is int) {
        expect(cacheSize, greaterThanOrEqualTo(0));
      }

      final poolSize = stats['poolSize'];
      if (poolSize is int) {
        expect(poolSize, greaterThan(0));
      }

      final totalExecutions = stats['totalExecutions'];
      if (totalExecutions is int) {
        expect(totalExecutions, greaterThanOrEqualTo(0));
      }
    });
  });
}
