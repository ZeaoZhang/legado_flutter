import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';

void main() {
  group('RssSource.effectiveRenderMode', () {
    test('auto mode defaults to WebView rendering for standard RSS feeds', () {
      const source = RssSource(
        sourceUrl: 'https://example.com/rss.xml',
        sourceName: 'Example RSS',
        ruleArticles: null,
        contentRenderMode: ContentRenderMode.auto,
      );

      expect(source.isStandardRssFeed, isTrue);
      expect(source.effectiveRenderMode, ContentRenderMode.webView);
    });

    test('auto mode keeps native rendering for custom JSON-like sources', () {
      const source = RssSource(
        sourceUrl: 'https://example.com/feed.json',
        sourceName: 'Example JSON Feed',
        ruleArticles: '\$.articles[*]',
        contentRenderMode: ContentRenderMode.auto,
      );

      expect(source.isStandardRssFeed, isFalse);
      expect(source.effectiveRenderMode, ContentRenderMode.native);
    });

    test('explicit render modes still take precedence over auto behavior', () {
      const webViewSource = RssSource(
        sourceUrl: 'https://example.com/rss.xml',
        sourceName: 'Force WebView',
        contentRenderMode: ContentRenderMode.webView,
      );
      const nativeSource = RssSource(
        sourceUrl: 'https://example.com/rss.xml',
        sourceName: 'Force Native',
        contentRenderMode: ContentRenderMode.native,
      );

      expect(webViewSource.effectiveRenderMode, ContentRenderMode.webView);
      expect(nativeSource.effectiveRenderMode, ContentRenderMode.native);
    });
  });
}
