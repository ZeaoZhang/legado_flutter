@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';

class _AllowRealHttpOverrides extends io.HttpOverrides {}

class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'X-QD style data:type carriers decode to hex and replay synchronous HTTP',
    () async {
      final previousOverrides = io.HttpOverrides.current;
      io.HttpOverrides.global = _AllowRealHttpOverrides();
      addTearDown(
        () => io.HttpOverrides.global =
            previousOverrides ?? _DefaultHttpOverrides(),
      );

      final server = await io.HttpServer.bind(
        io.InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() async => server.close(force: true));

      final base = 'http://${server.address.host}:${server.port}';
      final requestedPaths = <String>[];
      final chapterPayload = base64Encode(
        utf8.encode(
          jsonEncode({
            'bookId': '10001',
            'chapterId': '20002',
            'mid': '',
            'vip': 0,
            'time': 1234567890,
          }),
        ),
      );
      final chapterCarrier =
          'data:chapter;base64,$chapterPayload,{"type":"X-QD"}';

      server.listen((request) async {
        requestedPaths.add(request.uri.toString());
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;

        switch (request.uri.path) {
          case '/catalog':
            request.response.write(
              jsonEncode({
                'data': [
                  {
                    'N': '第一章',
                    'C': chapterCarrier,
                    'P': false,
                    'V': false,
                    'Vo': false,
                    'T': '2026-07-23',
                  },
                ],
              }),
            );
          case '/content':
            request.response.write(jsonEncode({'content': '离线免费正文'}));
          default:
            request.response.statusCode = io.HttpStatus.notFound;
        }
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '起点读书X-QD测试源',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList:
              "@js:\n"
              "bookId = java.hexDecodeToString(result);\n"
              "url = '$base/catalog?bookId=' + bookId;\n"
              "JSON.parse(java.ajax(url)).data;",
          chapterName: 'N',
          chapterUrl: 'C',
          isPay: 'P',
          isVip: 'V',
          isVolume: 'Vo',
          updateTime: 'T',
        ),
        ruleContent: ContentRule(
          content:
              '<js>\n'
              'meta = JSON.parse(java.hexDecodeToString(result));\n'
              "url = '$base/content?bookId=' + meta.bookId"
              " + '&chapterId=' + meta.chapterId;\n"
              'JSON.parse(java.ajax(url)).content;\n'
              '</js>',
        ),
      );
      final book = Book(
        bookUrl: 'data:bookId;base64,MTAwMDE=,{"type":"X-QD"}',
        tocUrl: 'data:bookId;base64,MTAwMDE=,{"type":"X-QD"}',
        origin: base,
        originName: source.bookSourceName,
        name: '测试书',
        author: '测试作者',
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final chapters = await engine.getBookChapters(source, book);

      expect(chapters, hasLength(1));
      expect(chapters.single.title, '第一章');
      expect(chapters.single.url, chapterCarrier);
      expect(chapters.single.isVip, isFalse);
      expect(chapters.single.isPay, isFalse);

      final content = await engine.getChapterContent(
        source,
        chapters.single,
        book: book,
      );

      expect(content, contains('离线免费正文'));
      expect(
        requestedPaths,
        containsAllInOrder([
          '/catalog?bookId=10001',
          '/content?bookId=10001&chapterId=20002',
        ]),
      );
    },
  );
}
