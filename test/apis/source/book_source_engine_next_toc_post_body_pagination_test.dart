@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';

/// 允许本地 HttpServer 真实收发请求（测试环境默认会拦截网络请求）
class _AllowRealHttpOverrides extends io.HttpOverrides {}

/// 恢复默认 HttpOverrides
class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BookSourceEngine - 目录分页（同URL不同POST Body）', () {
    test('nextTocUrl 返回同URL不同body时应继续翻页', () async {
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
      final endpoint = '$base/toc';

      String reqForPage(int page) {
        final options = jsonEncode({'method': 'POST', 'body': 'page=$page'});
        return '$endpoint,$options';
      }

      String pageResponse({
        required String id,
        required String title,
        String? next,
      }) {
        return jsonEncode({
          'code': 1,
          'data': [
            {'id': id, 'title': title},
          ],
          'next': next ?? '',
        });
      }

      server.listen((request) async {
        if (request.uri.path != '/toc') {
          request.response.statusCode = io.HttpStatus.notFound;
          await request.response.close();
          return;
        }

        if (request.method != 'POST') {
          request.response.statusCode = io.HttpStatus.methodNotAllowed;
          await request.response.close();
          return;
        }

        final bodyText = await utf8.decoder.bind(request).join();
        final page = Uri.splitQueryString(bodyText)['page'] ?? '1';

        final body = switch (page) {
          '1' => pageResponse(id: 'c1', title: '第一章', next: reqForPage(2)),
          '2' => pageResponse(id: 'c2', title: '第二章', next: reqForPage(3)),
          '3' => pageResponse(id: 'c3', title: '第三章'),
          _ => jsonEncode({'code': 0, 'data': [], 'next': ''}),
        };

        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        request.response.write(body);
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '测试源',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList: r'-$.data',
          chapterName: r'$.title',
          chapterUrl: '$base/chapter/{{\$.id}}',
          nextTocUrl: r'$.next',
        ),
      );

      final book = Book(
        bookUrl: '$base/book/1',
        tocUrl: reqForPage(1),
        origin: base,
        originName: '测试源',
        name: '测试书',
        author: '作者',
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final chapters = await engine.getBookChapters(source, book);

      expect(chapters, hasLength(3));
      expect(chapters.map((c) => c.title), ['第三章', '第二章', '第一章']);
      expect(chapters.map((c) => c.url), [
        '$base/chapter/c3',
        '$base/chapter/c2',
        '$base/chapter/c1',
      ]);
      expect(chapters.map((c) => c.index).toList(), [0, 1, 2]);
    });
  });
}
