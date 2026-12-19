@Tags(['unit', 'js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 允许真实 HTTP 请求（用于本地 HttpServer 测试）
class _AllowRealHttpOverrides extends io.HttpOverrides {}

/// 默认 HttpOverrides（用于恢复）
class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BookSourceEngine - bookId 回退与参数校验', () {
    test('bookUrl 含未替换模板时，应回退 kind 数字并成功获取目录', () async {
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
      String? requestedBookId;

      server.listen((request) async {
        if (request.uri.path != '/qbread/api/book/all-chapter') {
          request.response.statusCode = io.HttpStatus.notFound;
          await request.response.close();
          return;
        }

        requestedBookId = request.uri.queryParameters['bookId'];
        final isNumeric =
            requestedBookId != null &&
            RegExp(r'^\d+$').hasMatch(requestedBookId!);

        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        if (isNumeric) {
          request.response.write(
            jsonEncode({
              'ret': 0,
              'rows': [
                {'serialID': 1, 'serialName': '第一章'},
              ],
            }),
          );
        } else {
          request.response.write(
            jsonEncode({
              'ret': 422,
              'code': 422,
              'message': 'Validation Failed, code: 422',
              'data': {
                'code': 'invalid_param',
                'errors': [
                  {
                    'message': 'should match /\\d+/',
                    'code': 'invalid',
                    'field': 'bookId',
                  },
                ],
              },
            }),
          );
        }
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '测试书源',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList: r'$..rows[*]',
          chapterName: r'$.serialName',
          chapterUrl: r'$.serialID',
        ),
      );

      final analyzer = RuleAnalyzer();
      final engine = BookSourceEngine(
        httpClient: HttpClient(),
        ruleAnalyzer: analyzer,
      );

      final brokenBookUrl =
          '$base/qbread/api/book/all-chapter?bookId=\${url}`,{headers:["referer:$base"]})}}';
      final book = Book(
        bookUrl: brokenBookUrl,
        tocUrl: '$base/qbread/api/book/all-chapter?bookId=',
        origin: base,
        originName: '测试书源',
        name: '测试书',
        author: '测试作者',
        kind: '1151747895',
      );

      final chapters = await engine.getBookChapters(source, book);

      expect(chapters, hasLength(1));
      expect(chapters.first.title, '第一章');
      expect(requestedBookId, '1151747895');
      expect(analyzer.getVariable('bookId'), '1151747895');
    });

    test('无有效数字 ID 时，应在目录阶段抛出参数非法业务错误', () async {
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
      server.listen((request) async {
        if (request.uri.path != '/qbread/api/book/all-chapter') {
          request.response.statusCode = io.HttpStatus.notFound;
          await request.response.close();
          return;
        }
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        request.response.write(
          jsonEncode({
            'ret': 422,
            'code': 422,
            'message': 'Validation Failed, code: 422',
            'data': {
              'code': 'invalid_param',
              'errors': [
                {
                  'message': 'should match /\\d+/',
                  'code': 'invalid',
                  'field': 'bookId',
                },
              ],
            },
          }),
        );
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '测试书源',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList: r'$..rows[*]',
          chapterName: r'$.serialName',
          chapterUrl: r'$.serialID',
        ),
      );
      final engine = BookSourceEngine(httpClient: HttpClient());

      final book = Book(
        bookUrl:
            '$base/qbread/api/book/all-chapter?bookId=\${url}`,{headers:["referer:$base"]})}}',
        tocUrl: '$base/qbread/api/book/all-chapter?bookId=',
        origin: base,
        originName: '测试书源',
        name: '测试书',
        author: '测试作者',
        kind: '分类_玄幻', // 不包含可提取数字
      );

      await expectLater(
        () async => engine.getBookChapters(source, book),
        throwsA(
          isA<BookSourceNetworkException>().having(
            (e) => e.message,
            'message',
            allOf(contains('Validation Failed'), contains('bookId')),
          ),
        ),
      );
    });
  });
}
