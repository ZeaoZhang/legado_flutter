@Tags(['unit', 'js'])
library;

import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';

class _AllowRealHttpOverrides extends io.HttpOverrides {}

class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BookSourceEngine 搜索 bookUrl 复合规则回退', () {
    test('bookUrl 的 href@js 失败时，应回退到前缀 href 结果', () async {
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

      final baseUrl = 'http://${server.address.host}:${server.port}';
      server.listen((request) async {
        if (request.uri.path != '/search') {
          request.response.statusCode = io.HttpStatus.notFound;
          await request.response.close();
          return;
        }

        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.html;
        request.response.write('''
<html>
  <body>
    <ul class="result-list">
      <li class="result">
        <h2><a href="/detail/1229031/">测试书</a></h2>
        <span class="author">测试作者</span>
      </li>
    </ul>
  </body>
</html>
''');
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: baseUrl,
        bookSourceName: '测试书源',
        enabledCookieJar: false,
        searchUrl: '$baseUrl/search?key={{key}}',
        ruleSearch: SearchRule(
          bookList: '.result-list li.result',
          name: 'h2@a@text',
          author: '.author@text',
          bookUrl: r'h2@a@href@js:result.match(/html\/(\d+)\//)[1]',
        ),
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final results = await engine.searchBooks(
        source,
        '测试书',
        timeout: const Duration(seconds: 10),
      );

      expect(results, hasLength(1));
      expect(results.first.name, '测试书');
      expect(results.first.author, '测试作者');
      expect(results.first.bookUrl, '$baseUrl/detail/1229031/');
    });
  });
}
