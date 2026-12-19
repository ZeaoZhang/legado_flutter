@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/javascript/js_lib_cache.dart';
import 'package:legado_ios/services/javascript/rule_hook_executor.dart';

/// 集成测试：验证完整的JavaScript引擎与书源处理流程
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JavaScript Engine Integration Tests', () {
    late RuleJsExecutor jsExecutor;
    late JsLibCache jsLibCache;
    late RuleHookExecutor hookExecutor;

    setUp(() {
      jsExecutor = RuleJsExecutor.instance;
      jsLibCache = JsLibCache.instance;
      hookExecutor = RuleHookExecutor();
    });

    // tearDown() async {
    //   await jsLibCache.clearAll();
    // }

    group('Complete Book Source Flow', () {
      test('should process search with JS rules', () async {
        final source = BookSource(
          bookSourceUrl: 'https://test-source.com',
          bookSourceName: 'Test Book Source',
          searchUrl: 'https://test-source.com/search?q={{key}}&page={{page}}',
          jsLib: '''
            function buildSearchUrl(keyword, pageNum) {
              return "https://test-source.com/api/search?q=" + encodeURIComponent(keyword) + "&page=" + pageNum;
            }
          ''',
        );

        // Test jsLib injection
        final context = RuleContext(source: source, key: '测试关键词', page: 1);

        final searchUrl = await jsExecutor.evaluate(
          'buildSearchUrl(key, page)',
          context,
        );

        expect(searchUrl, contains('test-source.com/api/search'));
        expect(searchUrl, contains('page=1'));
      });

      test('should process book discovery with complex rules', () async {
        final source = BookSource(
          bookSourceUrl: 'https://test-source.com',
          bookSourceName: 'Test Source',
          jsLib: '''
            function parseDiscoveryData(json) {
              var data = JSON.parse(json);
              return data.books.map(function(book) {
                return {
                  name: book.title,
                  author: book.author,
                  url: "https://test-source.com/book/" + book.id
                };
              });
            }
          ''',
        );

        final mockJson =
            '{"books":[{"id":"123","title":"测试书籍","author":"测试作者"}]}';
        final context = RuleContext(source: source, result: mockJson);

        final result = await jsExecutor.evaluate(
          'JSON.stringify(parseDiscoveryData(result))',
          context,
        );

        // Convert result to string for checking
        final resultStr = result.toString();
        expect(resultStr, contains('测试书籍'));
        expect(resultStr, contains('测试作者'));
        expect(resultStr, contains('test-source.com/book/123'));
      });
    });

    group('Rule Hooks Integration', () {
      test('should execute coverDecodeJs hook', () async {
        final source = BookSource(
          bookSourceUrl: 'https://test-source.com',
          bookSourceName: 'Test Source',
          coverDecodeJs: r'''
            function decodeCover(url) {
              return "https://cdn.example.com/" + url.replace(/^\//, '');
            }
            decodeCover(result);
          ''',
        );

        final coverUrl = '/images/cover123.jpg';
        final result = await hookExecutor.executeCoverDecode(
          source: source,
          coverUrl: coverUrl,
        );

        expect(result, equals('https://cdn.example.com/images/cover123.jpg'));
      });

      test('should execute tocFormatJs hook', () async {
        final source = BookSource(
          bookSourceUrl: 'https://test-source.com',
          bookSourceName: 'Test Source',
        );

        // Add formatJs to TocRule (simulating)
        final chapterTitle = '第001章 测试章节';

        // Simple format test without actual TocRule
        final context = RuleContext(source: source, result: chapterTitle);

        final formatted = await jsExecutor.evaluate(
          'result.replace(/第0+/, "第")',
          context,
        );

        expect(formatted, equals('第1章 测试章节'));
      });
    });

    group('JsLib Caching Integration', () {
      test('should cache jsLib across multiple operations', () async {
        final source = BookSource(
          bookSourceUrl: 'https://cached-source.com',
          bookSourceName: 'Cached Source',
          jsLib: 'function helper(x) { return x * 10; }',
        );

        // Load jsLib first time
        await jsLibCache.load(source.jsLib!);
        expect(jsLibCache.isLoaded(source.jsLib!), isTrue);

        // Use in multiple contexts
        final context1 = RuleContext(source: source);
        final result1 = await jsExecutor.evaluate('helper(5)', context1);
        expect(result1, equals(50));

        final context2 = RuleContext(source: source);
        final result2 = await jsExecutor.evaluate('helper(7)', context2);
        expect(result2, equals(70));

        // Verify caching statistics
        final stats = jsLibCache.getStatistics();
        expect(stats['memory_cache_size'], greaterThan(0));
      });

      test('should handle multiple sources with different jsLib', () async {
        final source1 = BookSource(
          bookSourceUrl: 'https://source1.com',
          bookSourceName: 'Source 1',
          jsLib: 'function calc1(x) { return x + 100; }',
        );

        final source2 = BookSource(
          bookSourceUrl: 'https://source2.com',
          bookSourceName: 'Source 2',
          jsLib: 'function calc2(x) { return x * 100; }',
        );

        final context1 = RuleContext(source: source1);
        final result1 = await jsExecutor.evaluate('calc1(5)', context1);
        expect(result1, equals(105));

        final context2 = RuleContext(source: source2);
        final result2 = await jsExecutor.evaluate('calc2(5)', context2);
        expect(result2, equals(500));

        // Both jsLibs should be cached
        expect(jsLibCache.isLoaded(source1.jsLib!), isTrue);
        expect(jsLibCache.isLoaded(source2.jsLib!), isTrue);
      });
    });

    group('Performance Integration', () {
      test('should handle rapid sequential operations', () async {
        final source = BookSource(
          bookSourceUrl: 'https://perf-source.com',
          bookSourceName: 'Performance Source',
          jsLib: 'function process(data, idx) { return data + "_" + idx; }',
        );

        final stopwatch = Stopwatch()..start();

        for (var i = 0; i < 20; i++) {
          final context = RuleContext(source: source, result: 'item');
          final result = await jsExecutor.evaluate(
            'process(result, $i)',
            context,
          );
          expect(result, equals('item_$i'));
        }

        stopwatch.stop();

        // Should complete 20 operations in reasonable time
        expect(stopwatch.elapsedMilliseconds, lessThan(5000));

        // Check performance statistics
        final stats = jsExecutor.getStatistics();
        expect(stats['totalExecutions'], greaterThanOrEqualTo(20));
      });

      test('should maintain cache efficiency under load', () async {
        final source = BookSource(
          bookSourceUrl: 'https://load-source.com',
          bookSourceName: 'Load Source',
          jsLib: 'function transform(x) { return x.toUpperCase(); }',
        );

        // First execution loads jsLib
        final context1 = RuleContext(source: source, result: 'hello');
        await jsExecutor.evaluate('transform(result)', context1);

        // Subsequent executions should use cached jsLib
        final stopwatch = Stopwatch()..start();
        for (var i = 0; i < 10; i++) {
          final context = RuleContext(source: source, result: 'test$i');
          await jsExecutor.evaluate('transform(result)', context);
        }
        stopwatch.stop();

        // Cached execution should be fast
        final avgTime = stopwatch.elapsedMilliseconds / 10;
        expect(avgTime, lessThan(100)); // Average less than 100ms per operation
      });
    });

    group('Error Handling Integration', () {
      test('should gracefully handle JS errors in hooks', () async {
        final source = BookSource(
          bookSourceUrl: 'https://error-source.com',
          bookSourceName: 'Error Source',
          coverDecodeJs: 'undefinedFunction(result)',
        );

        // Hook executor should catch error and return original value
        final result = await hookExecutor.executeCoverDecode(
          source: source,
          coverUrl: 'original-url.jpg',
        );

        expect(result, equals('original-url.jpg'));
      });

      test('should handle missing jsLib gracefully', () async {
        final source = BookSource(
          bookSourceUrl: 'https://no-jslib-source.com',
          bookSourceName: 'No JsLib Source',
          // No jsLib defined
        );

        final context = RuleContext(source: source, result: 'test');
        final result = await jsExecutor.evaluate(
          'result.toUpperCase()',
          context,
        );

        expect(result, equals('TEST'));
      });
    });

    group('Real-World Scenarios', () {
      test('should process typical search-to-content flow', () async {
        final source = BookSource(
          bookSourceUrl: 'https://example-novel.com',
          bookSourceName: 'Example Novel Site',
          jsLib: '''
            var API_BASE = "https://api.example-novel.com";

            function buildSearchUrl(keyword, page) {
              return API_BASE + "/search?q=" + encodeURIComponent(keyword) + "&page=" + page;
            }

            function parseSearchResults(html) {
              // Simplified parsing
              return {
                books: [
                  {name: "Test Book 1", author: "Author 1"},
                  {name: "Test Book 2", author: "Author 2"}
                ]
              };
            }

            function getChapterUrl(bookId, chapterId) {
              return API_BASE + "/book/" + bookId + "/chapter/" + chapterId;
            }
          ''',
        );

        // Step 1: Build search URL
        final searchContext = RuleContext(source: source, key: '玄幻', page: 1);
        final searchUrl = await jsExecutor.evaluate(
          'buildSearchUrl(key, page)',
          searchContext,
        );
        expect(searchUrl, contains('example-novel.com'));
        expect(searchUrl, contains('search?q='));

        // Step 2: Parse search results (simulated)
        final parseContext = RuleContext(source: source);
        final results = await jsExecutor.evaluate(
          'JSON.stringify(parseSearchResults("<html>...</html>"))',
          parseContext,
        );
        final resultsStr = results.toString();
        expect(resultsStr, contains('Test Book 1'));
        expect(resultsStr, contains('Author 1'));

        // Step 3: Get chapter URL
        final chapterContext = RuleContext(source: source);
        final chapterUrl = await jsExecutor.evaluate(
          'getChapterUrl("book123", "ch1")',
          chapterContext,
        );
        expect(chapterUrl, contains('book/book123/chapter/ch1'));
      });
    });
  });
}
