import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/utils/rss_article_content_utils.dart';
import 'package:legado_ios/utils/rss_html_utils.dart';

void main() {
  group('RSS HTML helpers', () {
    test('stripRssHtmlForPreview removes tags and collapses whitespace', () {
      expect(
        stripRssHtmlForPreview('<p>项目 <strong>简介</strong></p>', maxLength: 20),
        '项目 简介',
      );
    });

    test('stripRssHtmlForPreview labels media-only descriptions', () {
      expect(
        stripRssHtmlForPreview(
          '<video src="https://cdn.example.com/a.mp4"></video>',
        ),
        '媒体内容',
      );
    });

    test('resolveRssReadableHtml prefers content over description', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        description: '<p>摘要</p>',
        content: '<p>正文</p>',
      );

      expect(resolveRssReadableHtml(article), '<p>正文</p>');
    });

    test('resolveRssReadableHtml falls back to description', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        description: '<p>摘要正文</p>',
      );

      expect(resolveRssReadableHtml(article), '<p>摘要正文</p>');
    });

    test('video in description is readable and extractable', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        description: '<video src="/media/a.mp4"></video>',
      );

      final html = resolveRssReadableHtml(article);
      final media = RssVideoExtractor().extractMedia(
        html,
        baseUrl: article.link,
      );

      expect(html, contains('<video'));
      expect(media, hasLength(1));
      expect(media.first.url, 'https://example.com/media/a.mp4');
      expect(media.first.isNativePlayable, isTrue);
    });
  });
  group('RSS WebView content detection', () {
    test('detects full playback documents with scripts as WebView content', () {
      const html = '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width">
  <script src="https://cdn.example.com/player.js"></script>
</head>
<body>
  <div id="MacPlayer"><iframe src="/player?id=1"></iframe></div>
</body>
</html>
''';

      expect(isRssWebViewPlaybackHtml(html), isTrue);
    });

    test(
      'does not classify ordinary article HTML as WebView playback content',
      () {
        const html = '<article><p>正文段落</p><img src="/cover.jpg"></article>';

        expect(isRssWebViewPlaybackHtml(html), isFalse);
      },
    );

    test(
      'detects script-backed player containers without full document wrapper',
      () {
        const html = '''
<div class="player-box"></div>
<script>var player_aaaa = {url: "https://cdn.example.com/a.m3u8"};</script>
''';

        expect(isRssWebViewPlaybackHtml(html), isTrue);
      },
    );
  });

  group('shouldUseRenderedArticleHtml', () {
    test(
      'returns true when caller prefers rendered html and article has content',
      () {
        const article = RssArticle(
          origin: 'https://example.com/rss.xml',
          link: 'https://example.com/post/1',
          title: 'demo',
          content: '<video src="https://cdn.example.com/a.mp4"></video>',
        );

        expect(
          shouldUseRenderedArticleHtml(
            preferRenderedArticleHtml: true,
            article: article,
          ),
          isTrue,
        );
      },
    );

    test(
      'returns true when caller prefers rendered html and article only has description',
      () {
        const article = RssArticle(
          origin: 'https://example.com/rss.xml',
          link: 'https://example.com/post/1',
          title: 'demo',
          description: '<p>可渲染摘要</p>',
        );

        expect(
          shouldUseRenderedArticleHtml(
            preferRenderedArticleHtml: true,
            article: article,
          ),
          isTrue,
        );
      },
    );

    test(
      'returns false when caller prefers rendered html but article lacks body and description',
      () {
        const article = RssArticle(
          origin: 'https://example.com/rss.xml',
          link: 'https://example.com/post/1',
          title: 'demo',
        );

        expect(
          shouldUseRenderedArticleHtml(
            preferRenderedArticleHtml: true,
            article: article,
          ),
          isFalse,
        );
      },
    );
  });

  group('resolveRssWebViewLoadTarget', () {
    test('returns original URL when original URL is forced', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        description: '<p>可渲染摘要</p>',
      );

      expect(
        resolveRssWebViewLoadTarget(
          preferRenderedArticleHtml: true,
          forceOriginalUrl: true,
          article: article,
        ),
        RssWebViewLoadTarget.originalUrl,
      );
    });

    test('returns inline HTML when preferred and readable HTML exists', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        description: '<p>可渲染摘要</p>',
      );

      expect(
        resolveRssWebViewLoadTarget(
          preferRenderedArticleHtml: true,
          forceOriginalUrl: false,
          article: article,
        ),
        RssWebViewLoadTarget.inlineHtml,
      );
    });

    test('returns original URL when rendered HTML is not preferred', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        description: '<p>可渲染摘要</p>',
      );

      expect(
        resolveRssWebViewLoadTarget(
          preferRenderedArticleHtml: false,
          forceOriginalUrl: false,
          article: article,
        ),
        RssWebViewLoadTarget.originalUrl,
      );
    });

    test(
      'returns inline HTML for playback documents even when rendered HTML is not preferred',
      () {
        const article = RssArticle(
          origin: 'https://example.com/rss.xml',
          link: 'https://example.com/post/1',
          title: 'demo',
          content: '''
<!DOCTYPE html>
<html>
<body>
  <div id="MacPlayer"><iframe src="/player"></iframe></div>
  <script>window.player = {url: '/video.m3u8'};</script>
</body>
</html>
''',
        );

        expect(
          resolveRssWebViewLoadTarget(
            preferRenderedArticleHtml: false,
            forceOriginalUrl: false,
            article: article,
          ),
          RssWebViewLoadTarget.inlineHtml,
        );
      },
    );

    test('forceOriginalUrl still overrides playback document detection', () {
      const article = RssArticle(
        origin: 'https://example.com/rss.xml',
        link: 'https://example.com/post/1',
        title: 'demo',
        content: '''
<!DOCTYPE html><html><body><div id="MacPlayer"></div><script></script></body></html>
''',
      );

      expect(
        resolveRssWebViewLoadTarget(
          preferRenderedArticleHtml: false,
          forceOriginalUrl: true,
          article: article,
        ),
        RssWebViewLoadTarget.originalUrl,
      );
    });
  });
}
