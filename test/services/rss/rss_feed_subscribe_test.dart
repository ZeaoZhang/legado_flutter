/// RSS Feed 直接订阅功能测试
///
/// 测试 RssImportPreviewService 对标准 RSS/Atom feed URL 的自动检测与解析
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/import/rss_import_preview_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:dio/dio.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

@GenerateMocks([DatabaseService])
import 'rss_feed_subscribe_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDatabaseService;
  late Dio dio;
  late DioAdapter dioAdapter;
  late RssImportPreviewService service;

  setUp(() {
    mockDatabaseService = MockDatabaseService();
    dio = Dio();
    dioAdapter = DioAdapter(dio: dio);
    service = RssImportPreviewService(
      databaseService: mockDatabaseService,
      dio: dio,
    );

    // 模拟数据库返回空列表（无已存在源）
    when(mockDatabaseService.getAllRssSources()).thenAnswer((_) async => []);
  });

  group('RSS 2.0 Feed 订阅', () {
    test('应该能解析标准 RSS 2.0 feed 并创建 RssSource', () async {
      const feedUrl = 'https://example.com/feed';
      const rss2Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
<channel>
  <title>科学空间|Scientific Spaces</title>
  <link>https://kexue.fm/</link>
  <description>渴望成为一个小飞侠</description>
  <language>zh-CN</language>
  <item>
    <title>测试文章</title>
    <link>https://example.com/post/1</link>
    <description>这是一篇测试文章</description>
  </item>
</channel>
</rss>''';

      // 使用 Headers 来模拟纯文本响应
      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          rss2Xml,
          headers: {
            Headers.contentTypeHeader: ['application/rss+xml; charset=utf-8'],
          },
        ),
      );

      final previewItems = await service.parseAndPreview(feedUrl);

      expect(previewItems, isNotEmpty);
      expect(previewItems.length, 1);

      final source = previewItems.first.source;
      expect(source.sourceUrl, feedUrl);
      expect(source.sourceName, '科学空间|Scientific Spaces');
      expect(source.sourceComment, '渴望成为一个小飞侠');
      expect(source.sourceGroup, 'RSS订阅');
      expect(source.enabled, true);
      expect(source.singleUrl, false);
    });

    test('应该能提取 RSS 2.0 的图片', () async {
      const feedUrl = 'https://example.com/feed';
      const rss2XmlWithImage = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
<channel>
  <title>带图片的订阅源</title>
  <link>https://example.com/</link>
  <description>这是一个带图片的订阅源</description>
  <image>
    <url>https://example.com/logo.png</url>
    <title>Logo</title>
    <link>https://example.com/</link>
  </image>
</channel>
</rss>''';

      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          rss2XmlWithImage,
          headers: {
            Headers.contentTypeHeader: ['application/rss+xml'],
          },
        ),
      );

      final previewItems = await service.parseAndPreview(feedUrl);

      expect(previewItems, isNotEmpty);
      final source = previewItems.first.source;
      expect(source.sourceIcon, 'https://example.com/logo.png');
    });
  });

  group('Atom Feed 订阅', () {
    test('应该能解析标准 Atom feed 并创建 RssSource', () async {
      const feedUrl = 'https://example.com/atom';
      const atomXml = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Atom 订阅源示例</title>
  <subtitle>这是 Atom 格式的订阅源</subtitle>
  <link href="https://example.com/" rel="alternate"/>
  <link href="https://example.com/atom" rel="self"/>
  <icon>https://example.com/favicon.ico</icon>
  <entry>
    <title>测试条目</title>
    <link href="https://example.com/entry/1"/>
    <summary>测试摘要</summary>
  </entry>
</feed>''';

      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          atomXml,
          headers: {
            Headers.contentTypeHeader: ['application/atom+xml'],
          },
        ),
      );

      final previewItems = await service.parseAndPreview(feedUrl);

      expect(previewItems, isNotEmpty);
      expect(previewItems.length, 1);

      final source = previewItems.first.source;
      expect(source.sourceUrl, feedUrl);
      expect(source.sourceName, 'Atom 订阅源示例');
      expect(source.sourceComment, '这是 Atom 格式的订阅源');
      expect(source.sourceIcon, 'https://example.com/favicon.ico');
      expect(source.sourceGroup, 'RSS订阅');
    });
  });

  group('RSS 1.0 (RDF) Feed 订阅', () {
    test('应该能解析 RSS 1.0 feed 并创建 RssSource', () async {
      const feedUrl = 'https://example.com/rdf';
      const rss1Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
         xmlns="http://purl.org/rss/1.0/">
  <channel>
    <title>RDF 格式订阅源</title>
    <link>https://example.com/</link>
    <description>这是 RDF 格式的订阅源</description>
  </channel>
  <item>
    <title>RDF 条目</title>
    <link>https://example.com/item/1</link>
    <description>RDF 条目描述</description>
  </item>
</rdf:RDF>''';

      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          rss1Xml,
          headers: {
            Headers.contentTypeHeader: ['application/rdf+xml'],
          },
        ),
      );

      final previewItems = await service.parseAndPreview(feedUrl);

      expect(previewItems, isNotEmpty);
      expect(previewItems.length, 1);

      final source = previewItems.first.source;
      expect(source.sourceUrl, feedUrl);
      expect(source.sourceName, 'RDF 格式订阅源');
      expect(source.sourceComment, '这是 RDF 格式的订阅源');
    });
  });

  group('错误处理', () {
    test('如果既不是 JSON 也不是 RSS，应该抛出 ImportPreviewError', () async {
      const url = 'https://example.com/unknown';
      const htmlContent = '''<!DOCTYPE html>
<html><body>This is not RSS</body></html>''';

      dioAdapter.onGet(
        url,
        (server) => server.reply(
          200,
          htmlContent,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        ),
      );

      expect(
        () => service.parseAndPreview(url),
        throwsA(isA<ImportPreviewError>()),
      );
    });
  });

  group('安全检查', () {
    test('应该拒绝包含 DOCTYPE 声明的 XML', () async {
      const feedUrl = 'https://example.com/malicious';
      const maliciousXml = '''<?xml version="1.0"?>
<!DOCTYPE foo [
  <!ENTITY xxe SYSTEM "file:///etc/passwd">
]>
<rss version="2.0">
<channel>
  <title>Malicious Feed</title>
</channel>
</rss>''';

      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          maliciousXml,
          headers: {
            Headers.contentTypeHeader: ['application/rss+xml'],
          },
        ),
      );

      // 应该抛出 ImportPreviewError，因为包含 DOCTYPE
      expect(
        () => service.parseAndPreview(feedUrl),
        throwsA(isA<ImportPreviewError>()),
      );
    });

    test('应该忽略不安全的图标 URL scheme', () async {
      const feedUrl = 'https://example.com/feed';
      const xmlWithJsIcon = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
<channel>
  <title>测试源</title>
  <link>https://example.com/</link>
  <image>
    <url>javascript:alert(1)</url>
  </image>
</channel>
</rss>''';

      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          xmlWithJsIcon,
          headers: {
            Headers.contentTypeHeader: ['application/rss+xml'],
          },
        ),
      );

      final previewItems = await service.parseAndPreview(feedUrl);
      expect(previewItems, isNotEmpty);
      // 不安全的 URL 应该被清空
      expect(previewItems.first.source.sourceIcon, '');
    });
  });

  group('无 XML 声明的 feed', () {
    test('应该能解析没有 XML 声明的 RSS feed', () async {
      const feedUrl = 'https://example.com/feed';
      // 注意：没有 <?xml?> 声明
      const rssWithoutDeclaration = '''<rss version="2.0">
<channel>
  <title>无声明的 RSS</title>
  <description>这是没有 XML 声明的 RSS</description>
</channel>
</rss>''';

      dioAdapter.onGet(
        feedUrl,
        (server) => server.reply(
          200,
          rssWithoutDeclaration,
          headers: {
            Headers.contentTypeHeader: ['application/rss+xml'],
          },
        ),
      );

      final previewItems = await service.parseAndPreview(feedUrl);
      expect(previewItems, isNotEmpty);
      expect(previewItems.first.source.sourceName, '无声明的 RSS');
    });
  });
}
