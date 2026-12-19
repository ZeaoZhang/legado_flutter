import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/rss/rss_content_service.dart';
import 'package:legado_ios/utils/rss_article_content_utils.dart';

void main() {
  group('shouldForceWebViewFetchForRss', () {
    test('returns true for standard RSS sources', () {
      const source = RssSource(
        sourceUrl: 'https://example.com/feed.xml',
        sourceName: 'RSS',
      );

      expect(source.effectiveRenderMode, ContentRenderMode.webView);
      expect(shouldForceWebViewFetchForRss(source), isTrue);
    });

    test('returns false for custom rule sources', () {
      const source = RssSource(
        sourceUrl: 'https://example.com/api',
        sourceName: 'Custom',
        ruleArticles: r'$.items[*]',
      );

      expect(source.effectiveRenderMode, ContentRenderMode.native);
      expect(shouldForceWebViewFetchForRss(source), isFalse);
    });
  });

  test(
    'playback HTML helper identifies Android-style ruleContent templates',
    () {
      const ruleOutput = '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <script src="https://code.jquery.com/jquery-3.6.0.min.js"></script>
</head>
<body>
  <div id="MacPlayer"><iframe src="https://player.example.com/embed/1"></iframe></div>
  <ul class="play_list"><li><a link="https://cdn.example.com/video.m3u8">自动</a></li></ul>
</body>
</html>
''';

      expect(isRssWebViewPlaybackHtml(ruleOutput), isTrue);
    },
  );
}
