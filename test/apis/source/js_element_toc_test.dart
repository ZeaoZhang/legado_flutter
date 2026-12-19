@Tags(['js'])
library;

import 'dart:io' as io;
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';

class _RealHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('JS 目录去重后保留锚点文字、相对链接和章节顺序', () async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = io.ContentType.html;
      request.response.write(
        '<div id="list"><dl><dd><a href="2.html">最新</a></dd><dd><a href="1.html">第一章</a></dd><dd><a href="2.html">第二章</a></dd></dl></div>',
      );
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final source = BookSource(
      bookSourceUrl: base,
      bookSourceName: 'JS TOC',
      enabledCookieJar: false,
      ruleToc: TocRule(
        chapterList:
            r'''<js>var es=java.getElements('id.list@tag.dl@tag.dd@tag.a');var out=[];var seen={};for(var i=es.size()-1;i>=0;i--){var a=es.get(i);var u=String(a.attr('href'));if(!seen[u]){seen[u]=1;out.unshift(a);}}out;</js>''',
        chapterName: '@text',
        chapterUrl: '@href',
      ),
    );
    final chapters = await io.HttpOverrides.runWithHttpOverrides(
      () => BookSourceEngine(httpClient: HttpClient()).getBookChapters(
        source,
        Book(bookUrl: '$base/book/', origin: base, name: 'Book'),
      ),
      _RealHttpOverrides(),
    );
    expect(chapters.map((c) => c.title), ['第一章', '第二章']);
    expect(chapters.map((c) => c.url), [
      '$base/book/1.html',
      '$base/book/2.html',
    ]);
  });
}
