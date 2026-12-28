import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';

class _Loopback extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<BookChapter>> parse(
    String body,
    TocRule rule, {
    io.ContentType? contentType,
  }) async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = contentType ?? io.ContentType.html;
      request.response.write(body);
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    return io.HttpOverrides.runWithHttpOverrides(
      () => BookSourceEngine(httpClient: HttpClient()).getBookChapters(
        BookSource(
          bookSourceUrl: base,
          bookSourceName: 'TOC title filters',
          enabledCookieJar: false,
          ruleToc: rule,
        ),
        Book(bookUrl: '$base/book', origin: base, name: 'Fixture'),
      ),
      _Loopback(),
    );
  }

  const html = '''
<div class="toc">
  <p><a href="/next" title="Navigation">Next page</a></p>
  <p><a href="/a" title="Opening"></a></p>
  <p><a href="/b"></a></p>
</div>''';

  const htmlRules = {
    'CSS tag suffix': "@css:a@text<js>''</js>",
    'CSS element filter':
        "@css:a<js>result.text() === 'Next page' ? '' : result.text()</js>",
    'XPath tag suffix': "//a/text()<js>''</js>",
    '@js suffix': "a@text@js:''",
    'regex replacement': 'a@text##^Next page\$',
  };

  for (final entry in htmlRules.entries) {
    test(
      '${entry.key} skips erased titles but falls back for missing titles',
      () async {
        final chapters = await parse(
          html,
          TocRule(
            chapterList: '.toc p',
            chapterName: entry.value,
            chapterUrl: 'a@href',
          ),
        );
        expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b']);
        expect(chapters.map((c) => c.title), ['Opening', '第2章']);
      },
      tags: entry.key == 'regex replacement' ? null : ['js'],
    );
  }

  test(
    'CSS element text keeps visible titles and falls back for empty anchors',
    () async {
      final chapters = await parse(
        html,
        TocRule(
          chapterList: '.toc p',
          chapterName: '@css:a<js>result.text()</js>',
          chapterUrl: 'a@href',
        ),
      );
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/next', '/a', '/b']);
      expect(chapters.map((c) => c.title), ['Next page', 'Opening', '第3章']);
    },
    tags: ['js'],
  );

  test(
    'JSONPath tag suffix distinguishes erased, blank, and absent titles',
    () async {
      final chapters = await parse(
        '''{"items":[
          {"text":"Next page","title":"Navigation","href":"/next"},
          {"text":"","title":"Opening","href":"/a"},
          {"href":"/b"},
          {"text":"Ending","href":"/c"}
        ]}''',
        TocRule(
          chapterList: r'$.items[*]',
          chapterName: r"$.text<js>result === 'Next page' ? '' : result</js>",
          chapterUrl: r'$.href',
        ),
        contentType: io.ContentType.json,
      );
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b', '/c']);
      expect(chapters.map((c) => c.title), ['Opening', '第2章', 'Ending']);
    },
    tags: ['js'],
  );
}
