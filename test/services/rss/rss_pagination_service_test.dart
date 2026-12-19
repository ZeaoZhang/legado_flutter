@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/rss/rss_pagination_service.dart';

void main() {
  group('RssPaginationService', () {
    late RssPaginationService service;

    setUp(() {
      service = RssPaginationService();
    });

    group('resolveUrl', () {
      test('绝对 URL 应保持不变', () {
        final result = service.resolveUrl(
          'https://example.com',
          'https://other.com/path',
        );
        expect(result, 'https://other.com/path');
      });

      test('以 / 开头的相对路径', () {
        final result = service.resolveUrl(
          'https://example.com/base',
          '/api/list',
        );
        expect(result, 'https://example.com/api/list');
      });

      test('以 / 开头的相对路径 - 带端口', () {
        final result = service.resolveUrl(
          'https://example.com:8080/base',
          '/api/list',
        );
        expect(result, 'https://example.com:8080/api/list');
      });

      test('不以 / 开头的相对路径', () {
        final result = service.resolveUrl(
          'https://example.com/base',
          'api/list',
        );
        expect(result, 'https://example.com/base/api/list');
      });

      test('baseUrl 以 / 结尾时', () {
        final result = service.resolveUrl(
          'https://example.com/base/',
          'api/list',
        );
        expect(result, 'https://example.com/base/api/list');
      });
    });

    test('returns successful articles when the next response is malformed', () async {
      final outcomes = <bool>[];
      final service = RssPaginationService(
        fetcher: (url, {headers}) async {
          final first = Uri.parse(url).queryParameters['page'] == '1';
          return NetworkStrResponse.fromHtml(
            url: url,
            body: first
                ? '<rss><channel><item><title>First page</title>'
                      '<link>https://example.com/first</link></item></channel></rss>'
                : '<rss><channel>',
          );
        },
      );

      final articles = await service.fetchMultiplePages(
        source: const RssSource(
          sourceUrl: 'https://example.com/rss.xml',
          sourceName: 'Example RSS',
        ),
        urlTemplate: 'https://example.com/rss.xml?page={{page}}',
        baseUrl: 'https://example.com/rss.xml',
        sortName: 'Example',
        maxPages: 3,
        pageDelay: Duration.zero,
        onPageResult: outcomes.add,
      );

      expect(outcomes, [true, false]);
      expect(articles.map((article) => article.title), ['First page']);
    });

    test(
      'continues to page 2 when page 1 fetch completes asynchronously',
      () async {
        final requestedUrls = <String>[];
        service = RssPaginationService(
          fetcher: (url, {headers}) async {
            requestedUrls.add(url);
            await Future<void>.delayed(const Duration(milliseconds: 1));
            final page = url.endsWith('page=2') ? 2 : 1;
            return NetworkStrResponse.fromHtml(
              url: url,
              body:
                  '''
<rss version="2.0">
  <channel>
    <item>
      <title>Article $page</title>
      <link>https://example.com/article-$page</link>
      <description>Page $page</description>
    </item>
  </channel>
</rss>
''',
            );
          },
        );

        final articles = await service.fetchMultiplePages(
          source: const RssSource(
            sourceUrl: 'https://example.com/rss.xml',
            sourceName: 'Example RSS',
          ),
          urlTemplate: 'https://example.com/rss.xml?page={{page}}',
          baseUrl: 'https://example.com/rss.xml',
          sortName: 'Example',
          maxPages: 2,
          pageDelay: Duration.zero,
        );

        expect(requestedUrls, <String>[
          'https://example.com/rss.xml?page=1',
          'https://example.com/rss.xml?page=2',
        ]);
        expect(articles.map((article) => article.title), <String>[
          'Article 1',
          'Article 2',
        ]);
      },
    );
  });
}
