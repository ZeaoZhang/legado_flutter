import 'dart:convert';
import 'dart:io';

import 'package:gbk_codec/gbk_codec.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_fetch_service.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:test/test.dart';

void main() {
  group('BookSourceFetchService charset handling', () {
    late HttpServer server;
    late String baseUrl;
    late HttpOverrides? originalOverrides;

    setUpAll(() {
      originalOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDownAll(() {
      HttpOverrides.global = originalOverrides;
    });

    setUp(() async {
      DomainStrategyCache.instance.clearAll();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://${server.address.address}:${server.port}';

      server.listen((request) async {
        if (request.uri.path == '/list/1/1.html') {
          const html =
              '<html><head><meta http-equiv="Content-Type" '
              'content="text/html; charset=gbk"/></head>'
              '<body><h4><a title="山海纪">山海纪</a></h4>'
              '<small>云舟 / 著</small></body></html>';
          request.response.headers.set(
            HttpHeaders.contentTypeHeader,
            'text/html',
          );
          request.response.add(
            request.uri.query == 'utf8'
                ? utf8.encode(html)
                : gbk_bytes.encode(html),
          );
          await request.response.close();
          return;
        }
        if (request.uri.path == '/sort/1_1/') {
          final html =
              '<!DOCTYPE html><html><head><meta charset="gbk" /></head>'
              '<body><div class="title">玄幻奇幻</div><div>小说测试</div></body></html>';
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.set(
            HttpHeaders.contentTypeHeader,
            'text/html',
          );
          request.response.add(gbk_bytes.encode(html));
          await request.response.close();
          return;
        }

        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });
    });

    tearDown(() async {
      DomainStrategyCache.instance.clearAll();
      await server.close(force: true);
    });

    for (final utf8Body in [false, true]) {
      test(
        utf8Body ? '有效 UTF-8 不受过期 GBK 声明影响' : '发现页仅在 HTML 声明 GBK 时保留中文书名和作者',
        () async {
          final response = await BookSourceFetchService.instance
              .fetchPageWithAntiBot(
                source: BookSource(
                  bookSourceUrl: baseUrl,
                  bookSourceName: 'HTML charset',
                  enabledCookieJar: false,
                ),
                originalUrl: '/list/1/{{page}}.html${utf8Body ? '?utf8' : ''}',
                baseUrl: baseUrl,
                variables: const {'page': 1},
                isExplore: true,
                enableCookieJar: false,
              );
          expect(response.body, contains('title="山海纪"'));
          expect(response.body, contains('云舟 / 著'));
        },
      );
    }

    test('explore request falls back to searchUrl charset', () async {
      final source = BookSource(
        bookSourceUrl: baseUrl,
        bookSourceName: 'GBK Explore Fallback',
        enabledCookieJar: false,
        searchUrl:
            '/s.php,{"charset":"gbk","method":"POST","body":"s={{key}}"}',
      );

      final response = await BookSourceFetchService.instance
          .fetchPageWithAntiBot(
            source: source,
            originalUrl: '/sort/1_{{page}}/',
            baseUrl: source.bookSourceUrl,
            variables: const {'page': 1},
            isExplore: true,
            enableCookieJar: false,
            timeout: const Duration(seconds: 3),
          );

      expect(response.isSuccess, isTrue);
      expect(response.body, contains('玄幻奇幻'));
      expect(response.body, contains('小说测试'));
    });

    test(
      'explicit url charset is forwarded through adaptive fetcher',
      () async {
        final source = BookSource(
          bookSourceUrl: baseUrl,
          bookSourceName: 'GBK Explicit Charset',
          enabledCookieJar: false,
        );

        final response = await BookSourceFetchService.instance
            .fetchPageWithAntiBot(
              source: source,
              originalUrl: '/sort/1_{{page}}/,{"charset":"gbk"}',
              baseUrl: source.bookSourceUrl,
              variables: const {'page': 1},
              isExplore: true,
              enableCookieJar: false,
              timeout: const Duration(seconds: 3),
            );

        expect(response.isSuccess, isTrue);
        expect(response.body, contains('玄幻奇幻'));
        expect(response.body, contains('小说测试'));
      },
    );
  });
}
