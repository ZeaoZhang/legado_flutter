import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/utils/rss_article_content_utils.dart';

void main() {
  group('RssVideoExtractor', () {
    test('提取 video/source 并补全相对路径', () {
      const html = '''
        <article>
          <video controls>
            <source src="/media/demo.m3u8" type="application/x-mpegurl">
          </video>
        </article>
      ''';

      final extractor = RssVideoExtractor();
      final videos = extractor.extractVideos(
        html,
        baseUrl: 'https://example.com/post/1',
      );

      expect(videos.length, 1);
      expect(videos.first.type, VideoSourceType.direct);
      expect(videos.first.url, 'https://example.com/media/demo.m3u8');
    });

    test('识别 iframe 平台视频类型', () {
      const html = '''
        <div>
          <iframe src="https://www.youtube.com/embed/abc123"></iframe>
          <iframe src="https://player.vimeo.com/video/456"></iframe>
        </div>
      ''';

      final extractor = RssVideoExtractor();
      final videos = extractor.extractVideos(html);

      expect(videos.length, 2);
      expect(videos[0].type, VideoSourceType.youtube);
      expect(videos[1].type, VideoSourceType.vimeo);
    });

    test(
      'recognizes the official Bilibili player without treating it as media',
      () {
        final player = Uri.parse(
          'https://player.bilibili.com/player.html?bvid=BV1sr786BEFe&p=2&t=6&autoplay=1',
        );
        final media = RssVideoExtractor()
            .extractMedia(
              '<video src="$player"></video>',
              articleUrl: player.toString(),
            )
            .single;
        expect(media.sourceType, VideoSourceType.bilibili);
        expect(media.isNativePlayable, isFalse);
        expect(
          rssBilibiliWatchPage(player).toString(),
          'https://www.bilibili.com/video/BV1sr786BEFe?p=2&t=6',
        );
        final specificPart = player.replace(
          queryParameters: {...player.queryParameters, 'cid': '112358'},
        );
        expect(rssBilibiliWatchPage(specificPart), specificPart);
        final invalid = Uri.parse(
          'https://player.bilibili.com.evil.example/player.html?bvid=BV1sr786BEFe',
        );
        expect(isRssBilibiliVideoPage(invalid), isFalse);
        expect(rssBilibiliWatchPage(invalid), invalid);
      },
    );

    test('仅把可信视频平台的具体播放页识别为视频入口', () {
      final extractor = RssVideoExtractor();
      for (final (url, kind) in [
        ('https://www.youtube.com/watch?v=real_123', VideoSourceType.youtube),
        ('https://www.bilibili.com/video/BV1xy', VideoSourceType.bilibili),
      ]) {
        final media = extractor.extractMedia('', articleUrl: url).single;
        expect(media.sourceType, kind);
        expect(media.isNativePlayable, isFalse);
      }
      for (final invalid in [
        'https://www.youtube.com/@channel',
        'https://youtube.com.example.org/watch?v=x',
        'https://redirect.test/?q=https://www.youtube.com/watch?v=x',
        'https://user:pass@www.youtube.com/watch?v=x',
        'javascript:alert(1)',
      ]) {
        expect(extractor.extractMedia('', articleUrl: invalid), isEmpty);
      }
      expect(
        extractor.extractMedia("""
        <iframe src="https://example.org/?target=www.youtube.com"></iframe>
        <video src="file:///tmp/a.mp4"></video>
        <video src="javascript:alert(1)"></video>
        <audio src="data:audio/mp3,xxx"></audio>
      """),
        isEmpty,
      );
    });

    test('从链接兜底提取直接视频并去重', () {
      const html = '''
        <section>
          <a href="/v/trailer.mp4">观看视频</a>
          <video src="https://cdn.example.com/v/trailer.mp4"></video>
          <a href="https://cdn.example.com/v/trailer.mp4?from=rss">备用</a>
        </section>
      ''';

      final extractor = RssVideoExtractor();
      final videos = extractor.extractVideos(
        html,
        baseUrl: 'https://cdn.example.com/article',
      );

      // 同一个 URL 只保留一条，不同查询参数视为不同资源
      expect(videos.length, 2);
      expect(
        videos.every((video) => video.type == VideoSourceType.direct),
        true,
      );
      expect(
        videos.map((video) => video.url),
        contains('https://cdn.example.com/v/trailer.mp4'),
      );
      expect(
        videos.map((video) => video.url),
        contains('https://cdn.example.com/v/trailer.mp4?from=rss'),
      );
    });

    test('识别 data 属性中的视频地址和嵌入地址', () {
      const html = '''
        <section>
          <div data-video="/stream/master.m3u8"></div>
          <button data-play-url="https://www.youtube.com/embed/demo"></button>
        </section>
      ''';

      final extractor = RssVideoExtractor();
      final videos = extractor.extractVideos(
        html,
        baseUrl: 'https://example.com/article/1',
      );

      expect(videos.length, 2);
      expect(videos[0].type, VideoSourceType.direct);
      expect(videos[0].url, 'https://example.com/stream/master.m3u8');
      expect(videos[1].type, VideoSourceType.youtube);
      expect(videos[1].url, 'https://www.youtube.com/embed/demo');
    });

    test('识别脚本中的 m3u8 和平台嵌入地址', () {
      const html = '''
        <article>
          <script>
            window.player = {"url":"https://cdn.example.com/live/index.m3u8"};
            var backup = "https://player.vimeo.com/video/456";
          </script>
        </article>
      ''';

      final extractor = RssVideoExtractor();
      final videos = extractor.extractVideos(html);

      expect(videos.length, 2);
      expect(videos[0].type, VideoSourceType.direct);
      expect(videos[0].url, 'https://cdn.example.com/live/index.m3u8');
      expect(videos[1].type, VideoSourceType.vimeo);
      expect(videos[1].url, 'https://player.vimeo.com/video/456');
    });

    test('当页面同时包含 iframe 和直链时保留直链候选', () {
      const html = '''
        <article>
          <iframe src="https://www.youtube.com/embed/demo"></iframe>
          <a href="https://cdn.example.com/final/video.mp4">播放</a>
        </article>
      ''';

      final extractor = RssVideoExtractor();
      final videos = extractor.extractVideos(html);

      expect(videos.length, 2);
      expect(
        videos.any((video) => video.type == VideoSourceType.direct),
        isTrue,
      );
      expect(
        videos.any(
          (video) => video.url == 'https://cdn.example.com/final/video.mp4',
        ),
        isTrue,
      );
    });

    test('提取带查询参数的 m3u8 source 为原生可播放视频', () {
      const html = '''
        <video>
          <source src="/watch/stream.m3u8?token=abc" type="application/vnd.apple.mpegurl">
        </video>
      ''';

      final extractor = RssVideoExtractor();
      final media = extractor.extractMedia(
        html,
        baseUrl: 'https://media.example.com/article/1',
      );

      expect(media.first.kind, RssMediaKind.video);
      expect(media.first.sourceType, VideoSourceType.direct);
      expect(media.first.isNativePlayable, isTrue);
      expect(
        media.first.url,
        'https://media.example.com/watch/stream.m3u8?token=abc',
      );
    });

    test(
      'classifies Android-style playback templates for WebView while keeping direct media candidates',
      () {
        const html = '''
<!DOCTYPE html>
<html>
<body>
  <div id="MacPlayer"><iframe src="https://player.example.com/embed?id=1"></iframe></div>
  <script>var player_aaaa = {url: "https://cdn.example.com/index.m3u8"};</script>
</body>
</html>
''';

        final extractor = RssVideoExtractor();
        final media = extractor.extractMedia(html);

        expect(isRssWebViewPlaybackHtml(html), isTrue);
        expect(
          media.any((item) => item.url == 'https://cdn.example.com/index.m3u8'),
          isTrue,
        );
        expect(media.any((item) => item.isNativePlayable), isTrue);
      },
    );
  });
}
