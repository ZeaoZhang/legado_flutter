@Tags(['js'])
library;

/// BookSourceEngine nextTocUrl 列表处理测试
///
/// 回归目标：当 nextTocUrl 规则返回 `List<String>`（或包含多个结果）时，
/// 引擎应逐页抓取并合并章节列表，而不是把多个 URL 拼成一个错误请求。

import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';

/// 允许真实 HTTP 请求的 HttpOverrides
///
/// TestWidgetsFlutterBinding 会拦截所有 HTTP 并返回 400，这会影响本地 HttpServer 的测试。
class _AllowRealHttpOverrides extends io.HttpOverrides {}

/// 默认 HttpOverrides（等价于未设置 override 的行为）
class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BookSourceEngine - nextTocUrl 返回列表', () {
    test('应按列表逐页抓取并合并章节', () async {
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
      final page1 = '$base/toc?page=1';

      const html1 = '''
<!doctype html>
<html><body>
  <select>
    <option value="/toc?page=1">1</option>
    <option value="/toc?page=2">2</option>
    <option value="/toc?page=3">3</option>
  </select>
  <a href="/c1" title="更新时间1">第一章</a>
</body></html>
''';

      const html2 =
          '<html><body><a href="/c2" title="更新时间2">第二章</a></body></html>';
      const html3 =
          '<html><body><a href="/c3" title="更新时间3">第三章</a></body></html>';

      server.listen((request) async {
        if (request.method != 'GET') {
          request.response.statusCode = io.HttpStatus.methodNotAllowed;
          await request.response.close();
          return;
        }

        if (request.uri.path != '/toc') {
          request.response.statusCode = io.HttpStatus.notFound;
          await request.response.close();
          return;
        }

        final page = request.uri.queryParameters['page'];
        final body = switch (page) {
          '1' => html1,
          '2' => html2,
          '3' => html3,
          _ => null,
        };

        if (body == null) {
          request.response.statusCode = io.HttpStatus.notFound;
          await request.response.close();
          return;
        }

        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.html;
        request.response.write(body);
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '测试源',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList: '-a',
          chapterName: 'text',
          chapterUrl: 'href',
          updateTime: 'title',
          nextTocUrl: 'option@value',
        ),
      );

      final book = Book(
        bookUrl: '$base/book/1',
        tocUrl: page1,
        origin: base,
        originName: '测试源',
        name: '测试书',
        author: '作者',
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final chapters = await engine.getBookChapters(source, book);

      expect(chapters, hasLength(3));
      expect(chapters.map((c) => c.title), ['第三章', '第二章', '第一章']);
      expect(chapters.map((c) => c.url), ['$base/c3', '$base/c2', '$base/c1']);
      expect(chapters.map((c) => c.tag), ['更新时间3', '更新时间2', '更新时间1']);
      expect(chapters.map((c) => c.index), [0, 1, 2]);
    });
  });
}
