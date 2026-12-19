@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';

class _AllowRealHttpOverrides extends io.HttpOverrides {}

class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('详情 downloadUrls 解析为 transient 绝对 URL 列表', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));

    server.listen((request) async {
      if (request.method != 'GET' || request.uri.path != '/book/1') {
        request.response.statusCode = io.HttpStatus.notFound;
        await request.response.close();
        return;
      }

      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.json;
      request.response.write(
        '{"book":{"name":"测试书","author":"作者"},'
        '"files":["/files/book.epub",'
        '"https://cdn.example/book.pdf","/files/book.epub"]}',
      );
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    final source = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '测试源',
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(
        name: r'$.book.name',
        author: r'$.book.author',
        downloadUrls: r'$.files[*]',
      ),
    );

    final book = await BookSourceEngine(
      httpClient: HttpClient(),
    ).getBookInfo(source, '$baseUrl/book/1');
    final expected = [
      '$baseUrl/files/book.epub',
      'https://cdn.example/book.pdf',
    ];

    expect(book.downloadUrls, expected);
    expect(book.copyWith(name: '副本').downloadUrls, expected);
    expect(book.toJson().containsKey('downloadUrls'), isFalse);
  });

  test('downloadUrls 可以读取 source 并两阶段执行 java.ajax', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    final requestedPaths = <String>[];

    server.listen((request) async {
      requestedPaths.add(request.uri.path);
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.json;
      if (request.uri.path == '/book/1') {
        request.response.write('{"name":"测试书","author":"作者"}');
      } else if (request.uri.path == '/files') {
        request.response.write('{"urls":["/downloads/one.epub"]}');
      } else {
        request.response.statusCode = io.HttpStatus.notFound;
      }
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    final source = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '测试源',
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(
        name: r'$.name',
        author: r'$.author',
        downloadUrls: r'''@js:
JSON.parse(java.ajax(source.bookSourceUrl + '/files')).urls''',
      ),
    );

    final book = await BookSourceEngine(
      httpClient: HttpClient(),
    ).getBookInfo(source, '$baseUrl/book/1');

    expect(book.downloadUrls, ['$baseUrl/downloads/one.epub']);
    expect(requestedPaths, contains('/files'));
  });

  test('文件型书源必须解析到下载链接，文本书源不受影响', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.json;
      request.response.write('{"name":"文件书","files":[]}');
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    final engine = BookSourceEngine(httpClient: HttpClient());
    final fileSourceWithEmptyRule = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: 'WebFile',
      bookSourceType: BookType.file,
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(name: r'$.name', downloadUrls: r'$.files[*]'),
    );
    await expectLater(
      engine.getBookInfo(fileSourceWithEmptyRule, '$baseUrl/book'),
      throwsA(
        isA<BookSourceParseException>().having(
          (exception) => exception.phase,
          'phase',
          'bookInfo',
        ),
      ),
    );

    final fileSourceWithoutRule = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: 'WebFile',
      bookSourceType: BookType.file,
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(name: r'$.name'),
    );
    await expectLater(
      engine.getBookInfo(fileSourceWithoutRule, '$baseUrl/book'),
      throwsA(isA<BookSourceParseException>()),
    );

    final legacyFileSource = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '旧版文件源',
      bookSourceType: BookType.legacyFile,
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(name: r'$.name'),
    );
    await expectLater(
      engine.getBookInfo(legacyFileSource, '$baseUrl/book'),
      throwsA(isA<BookSourceParseException>()),
    );

    final textSource = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '文本源',
      bookSourceType: BookType.text,
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(name: r'$.name', downloadUrls: r'$.files[*]'),
    );
    final textBook = await engine.getBookInfo(textSource, '$baseUrl/book');
    expect(textBook.downloadUrls, isNull);
  });

  test(
    'source-aware WebFile download keeps source headers and response bytes',
    () async {
      final previousOverrides = io.HttpOverrides.current;
      io.HttpOverrides.global = _AllowRealHttpOverrides();
      addTearDown(
        () => io.HttpOverrides.global =
            previousOverrides ?? _DefaultHttpOverrides(),
      );

      final bytes = [0, 1, 2, 255];
      final server = await io.HttpServer.bind(
        io.InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() async => server.close(force: true));
      server.listen((request) async {
        if (request.headers.value('x-file-token') != 'allowed') {
          request.response.statusCode = io.HttpStatus.forbidden;
        } else {
          request.response.statusCode = io.HttpStatus.ok;
          request.response.headers.set(
            'content-disposition',
            'attachment; filename="source-book.epub"',
          );
          request.response.add(bytes);
        }
        await request.response.close();
      });

      final baseUrl = 'http://${server.address.host}:${server.port}';
      final source = BookSource(
        bookSourceUrl: baseUrl,
        bookSourceName: '需要认证的文件源',
        header: '{"X-File-Token":"allowed"}',
        enabledCookieJar: false,
      );
      final sourceService = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: BookSourceEngine(httpClient: HttpClient()),
      );
      final result = await sourceService.downloadWebFile(
        source,
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: source.bookSourceUrl,
          name: '源文件',
          type: BookType.file,
        ),
        '$baseUrl/files/source-book.epub',
      );

      expect(result.bytes, bytes);
      expect(result.contentDisposition, contains('source-book.epub'));
    },
  );

  test('HTTP 200 HTML login response is rejected as a WebFile', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.html;
      request.response.write('<html><body>login required</body></html>');
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    final source = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '登录后才可下载',
      enabledCookieJar: false,
    );
    await expectLater(
      BookSourceEngine(httpClient: HttpClient()).downloadWebFile(
        source,
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: baseUrl,
          name: '登录书',
          type: BookType.file,
        ),
        '$baseUrl/files/book.epub',
      ),
      throwsA(
        isA<BookSourceParseException>().having(
          (exception) => exception.phase,
          'phase',
          'download',
        ),
      ),
    );
  });

  test('mislabeled HTTP 200 login HTML is rejected as a WebFile', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.binary;
      request.response.write(
        '<div class="login"><script>login()</script></div>',
      );
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    await expectLater(
      BookSourceEngine(httpClient: HttpClient()).downloadWebFile(
        BookSource(
          bookSourceUrl: baseUrl,
          bookSourceName: '错误标记文件源',
          enabledCookieJar: false,
        ),
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: baseUrl,
          name: '登录书',
          type: BookType.file,
        ),
        '$baseUrl/files/book.epub',
      ),
      throwsA(
        isA<BookSourceParseException>().having(
          (exception) => exception.phase,
          'phase',
          'download',
        ),
      ),
    );
  });

  test('application/problem+json response is rejected as a WebFile', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.set('content-type', 'application/problem+json');
      request.response.write('{"title":"login required"}');
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    await expectLater(
      BookSourceEngine(httpClient: HttpClient()).downloadWebFile(
        BookSource(
          bookSourceUrl: baseUrl,
          bookSourceName: 'JSON 登录源',
          enabledCookieJar: false,
        ),
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: baseUrl,
          name: '登录书',
          type: BookType.file,
        ),
        '$baseUrl/files/book.epub',
      ),
      throwsA(
        isA<BookSourceParseException>().having(
          (exception) => exception.phase,
          'phase',
          'download',
        ),
      ),
    );
  });

  test(
    'JSON MIME attachments require an explicit filename disposition',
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
      server.listen((request) async {
        request.response.statusCode = io.HttpStatus.ok;
        if (request.uri.path == '/attachment') {
          request.response.headers.set(
            'content-type',
            'application/problem+json',
          );
          request.response.headers.set(
            'content-disposition',
            'attachment; filename="export.json"',
          );
          request.response.write('{"export":true}');
        } else if (request.uri.path == '/html-attachment') {
          request.response.headers.contentType = io.ContentType.html;
          request.response.headers.set(
            'content-disposition',
            'attachment; filename="export.html"',
          );
          request.response.write('<html><body>export</body></html>');
        } else {
          request.response.headers.contentType = io.ContentType.binary;
          request.response.write('{"error":"login required"}');
        }
        await request.response.close();
      });

      final baseUrl = 'http://${server.address.host}:${server.port}';
      final source = BookSource(
        bookSourceUrl: baseUrl,
        bookSourceName: '通用附件源',
        enabledCookieJar: false,
      );
      final engine = BookSourceEngine(httpClient: HttpClient());
      final attached = await engine.downloadWebFile(
        source,
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: baseUrl,
          name: '附件书',
          type: BookType.file,
        ),
        '$baseUrl/attachment',
      );
      expect(attached.bytes, utf8.encode('{"export":true}'));
      expect(attached.contentDisposition, contains('export.json'));

      final htmlAttachment = await engine.downloadWebFile(
        source,
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: baseUrl,
          name: 'HTML 附件',
          type: BookType.file,
        ),
        '$baseUrl/html-attachment',
      );
      expect(
        htmlAttachment.bytes,
        utf8.encode('<html><body>export</body></html>'),
      );
      expect(htmlAttachment.contentDisposition, contains('export.html'));

      await expectLater(
        engine.downloadWebFile(
          source,
          Book(
            bookUrl: '$baseUrl/book/1',
            origin: baseUrl,
            name: '错误响应',
            type: BookType.file,
          ),
          '$baseUrl/error',
        ),
        throwsA(isA<BookSourceParseException>()),
      );
    },
  );

  test(
    'image bytes preserve source and per-image headers without attachment',
    () async {
      final previousOverrides = io.HttpOverrides.current;
      io.HttpOverrides.global = _AllowRealHttpOverrides();
      addTearDown(
        () => io.HttpOverrides.global =
            previousOverrides ?? _DefaultHttpOverrides(),
      );

      final imageBytes = [0xff, 0xd8, 0xff, 0x00];
      final server = await io.HttpServer.bind(
        io.InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() async => server.close(force: true));
      server.listen((request) async {
        final authorized = request.headers.value('x-source-key') == 'allowed';
        final hasReferer =
            request.headers.value('x-image-referer') ==
            'https://reader.example/book';
        if (!authorized || !hasReferer) {
          request.response.statusCode = io.HttpStatus.forbidden;
        } else {
          request.response.statusCode = io.HttpStatus.ok;
          request.response.headers.contentType = io.ContentType(
            'image',
            'jpeg',
          );
          request.response.add(imageBytes);
        }
        await request.response.close();
      });

      final baseUrl = 'http://${server.address.host}:${server.port}';
      final source = BookSource(
        bookSourceUrl: baseUrl,
        bookSourceName: '图片源',
        header: '{"X-Source-Key":"allowed"}',
        enabledCookieJar: false,
      );
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: BookSourceEngine(httpClient: HttpClient()),
      );
      final bytes = await service.downloadImageBytes(
        source,
        Book(bookUrl: '$baseUrl/book/1', origin: baseUrl, name: '图片书'),
        '$baseUrl/image.jpg',
        extraHeaders: const {'X-Image-Referer': 'https://reader.example/book'},
      );

      expect(bytes, imageBytes);
    },
  );

  test('cancelled WebFile request does not reach the server', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    var requestCount = 0;
    server.listen((request) async {
      requestCount++;
      request.response.statusCode = io.HttpStatus.ok;
      request.response.add([1, 2, 3]);
      await request.response.close();
    });

    final baseUrl = 'http://${server.address.host}:${server.port}';
    final source = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '可取消文件源',
      enabledCookieJar: false,
    );
    final cancelToken = CancelToken()..cancel('cancel before download');
    final sourceService = BookSourceService(
      BookSourceRepository(),
      bookSourceEngine: BookSourceEngine(httpClient: HttpClient()),
    );

    await expectLater(
      sourceService.downloadWebFile(
        source,
        Book(
          bookUrl: '$baseUrl/book/1',
          origin: baseUrl,
          name: '文件书',
          type: BookType.file,
        ),
        '$baseUrl/file.epub',
        cancelToken: cancelToken,
      ),
      throwsA(anything),
    );
    expect(requestCount, 0);
  });
}
