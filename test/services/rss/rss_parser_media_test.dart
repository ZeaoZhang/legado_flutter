import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/utils/rss_article_content_utils.dart';

void main() {
  group('RssParser 默认解析媒体地址', () {
    test('会将文章链接与媒体资源补全为绝对地址', () async {
      const xmlBody = '''
        <rss version="2.0">
          <channel>
            <title>Demo</title>
            <item>
              <title>视频文章</title>
              <link>/post/1</link>
              <description><![CDATA[<p>desc</p>]]></description>
              <enclosure url="/media/video.mp4" type="video/mp4" />
            </item>
          </channel>
        </rss>
      ''';

      final source = RssSource(
        sourceUrl: 'https://rss.example.com/feed.xml',
        sourceName: 'Demo RSS',
      );

      final result = await RssParser.parse(
        source: source,
        sortName: '默认分组',
        sortUrl: source.sourceUrl,
        responseUrl: source.sourceUrl,
        body: xmlBody,
      );

      expect(result.articles.length, 1);
      final article = result.articles.first;
      expect(article.link, 'https://rss.example.com/post/1');
      expect(
        resolveRssReadableHtml(article),
        contains('https://rss.example.com/media/video.mp4'),
      );
    });

    test('支持 Atom link rel=enclosure 并根据后缀推断视频类型', () async {
      const xmlBody = '''
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Atom Demo</title>
          <entry>
            <title>Atom 视频文章</title>
            <link rel="alternate" href="/post/2"/>
            <link rel="enclosure" href="/media/atom-video.m3u8"/>
            <summary>hello</summary>
          </entry>
        </feed>
      ''';

      final source = RssSource(
        sourceUrl: 'https://atom.example.com/feed.xml',
        sourceName: 'Atom Demo',
      );

      final result = await RssParser.parse(
        source: source,
        sortName: '默认分组',
        sortUrl: source.sourceUrl,
        responseUrl: source.sourceUrl,
        body: xmlBody,
      );

      expect(result.articles.length, 1);
      final article = result.articles.first;
      expect(article.link, 'https://atom.example.com/post/2');
      expect(
        resolveRssReadableHtml(article),
        contains('https://atom.example.com/media/atom-video.m3u8'),
      );
      expect(resolveRssReadableHtml(article), contains('<video'));
    });

    test('支持 media:player 嵌入播放器地址', () async {
      const xmlBody = '''
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
          <channel>
            <title>Demo</title>
            <item>
              <title>播放器文章</title>
              <link>/post/3</link>
              <media:player url="/embed/player?id=123" />
            </item>
          </channel>
        </rss>
      ''';

      final source = RssSource(
        sourceUrl: 'https://media.example.com/rss.xml',
        sourceName: 'Media RSS',
      );

      final result = await RssParser.parse(
        source: source,
        sortName: '默认分组',
        sortUrl: source.sourceUrl,
        responseUrl: source.sourceUrl,
        body: xmlBody,
      );

      expect(result.articles.length, 1);
      final article = result.articles.first;
      expect(
        resolveRssReadableHtml(article),
        contains('https://media.example.com/embed/player?id=123'),
      );
      expect(resolveRssReadableHtml(article), contains('<iframe'));
    });
    test('保留 Atom 原文链接和摘要；媒体链接不当作原文', () async {
      const source = RssSource(
        sourceUrl: 'https://feeds.example.com/collection/index.xml',
        sourceName: 'Media test',
      );
      final result = await RssParser.parse(
        source: source,
        sortName: '默认分组',
        sortUrl: source.sourceUrl,
        responseUrl: source.sourceUrl,
        body: """
          <feed xmlns="http://www.w3.org/2005/Atom">
            <title>Media</title>
            <entry><title>One</title>
              <link rel="enclosure" href="https://cdn.example.com/download/123?a=1&amp;b=2" type="video/mp4" />
              <link rel="self" href="/entry/one" />
              <link rel="alternate" href="/watch/one" />
              <summary>订阅源提供的摘要</summary>
            </entry>
          </feed>""",
      );
      final article = result.articles.single;
      expect(article.link, 'https://feeds.example.com/watch/one');
      expect(article.content, isNull);
      expect(article.description, contains('订阅源提供的摘要'));
      expect(article.description, contains('a=1&amp;b=2'));
      final media = RssVideoExtractor().extractMedia(
        resolveRssReadableHtml(article),
      );
      expect(media.single.url, 'https://cdn.example.com/download/123?a=1&b=2');
      expect(media.single.isNativePlayable, isTrue);
    });

    test('支持 Media RSS 命名空间别名与嵌套缩略图，不误把视频和附件当图片', () async {
      const source = RssSource(
        sourceUrl: 'https://example.com/feed.xml',
        sourceName: 'Media test',
      );
      final result = await RssParser.parse(
        source: source,
        sortName: '默认分组',
        sortUrl: source.sourceUrl,
        responseUrl: source.sourceUrl,
        body: """
          <rss xmlns:mr="http://search.yahoo.com/mrss/"><channel>
            <item><title>Video</title><link>/v1</link>
              <enclosure url="/guide.pdf" type="application/pdf" />
              <enclosure url="file:///etc/local.mp4" type="video/mp4" />
              <mr:group>
                <mr:content url="/low.mp4" medium="video" />
                <mr:content url="/high.mp4" type="video/mp4" isDefault="true" />
                <mr:thumbnail url="/cover.jpg" />
                <mr:description>发布者摘要 &lt;文本&gt;</mr:description>
              </mr:group></item>
            <item><title>No image</title><link>/v2</link>
              <mr:content url="/only.mp4" medium="video" />
            </item>
            <item><title>PDF</title><link>/doc</link>
              <enclosure url="/book.pdf" type="application/pdf" />
            </item>
          </channel></rss>""",
      );
      final first = result.articles.first;
      expect(first.image, 'https://example.com/cover.jpg');
      expect(first.content, isNull);
      expect(first.description, contains('摘要 &lt;文本&gt;'));
      final media = RssVideoExtractor().extractMedia(
        resolveRssReadableHtml(first),
      );
      expect(media.single.url, 'https://example.com/high.mp4');
      expect(result.articles[1].image, isNull);
      expect(result.articles.last.content, isNull);
    });
  });
}
