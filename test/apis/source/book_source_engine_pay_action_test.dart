import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/reading/pay_action_result.dart';

class _AllowRealHttpOverrides extends io.HttpOverrides {}

class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final book = Book(
    bookUrl: 'https://source.example/book/1',
    origin: 'https://source.example',
    name: '付费书',
  );
  final chapter = BookChapter(
    bookUrl: book.bookUrl,
    url: 'https://source.example/chapter/3',
    title: '付费章节',
    index: 2,
    isPay: true,
  );

  test('payAction receives book, chapter and chapter baseUrl', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '付费规则源',
      ruleContent: ContentRule(
        payAction: 'book.name + "|" + chapter.title + "|" + baseUrl',
      ),
    );
    final engine = BookSourceEngine();

    final result = await engine.executePayAction(source, book, chapter);

    expect(result, '付费书|付费章节|https://source.example/chapter/3');
  });

  test(
    'absolute URL payAction rules are returned without JS wrapping',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '直接付费 URL 源',
        ruleContent: ContentRule(payAction: 'https://pay.example/episode/3'),
      );

      final result = await BookSourceEngine().executePayAction(
        source,
        book,
        chapter,
      );

      expect(result, 'https://pay.example/episode/3');
    },
  );

  test(
    'BookSourceService classifies a pay URL returned by JavaScript',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '付费规则源',
        ruleContent: ContentRule(
          payAction: "@js:'https://pay.example/chapter/3'",
        ),
      );
      final service = BookSourceService(
        BookSourceRepository(),
        bookSourceEngine: BookSourceEngine(),
      );

      final result = await service.executePayAction(source, book, chapter);

      expect(result.kind, PayActionResultKind.openUrl);
      expect(result.url, 'https://pay.example/chapter/3');
    },
  );

  test('return inside a URL string does not trigger IIFE wrapping', () async {
    const payUrl = 'https://pay.example/return/chapter/3';
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: 'return URL 源',
      ruleContent: ContentRule(payAction: "@js:'$payUrl'"),
    );

    final result = await BookSourceEngine().executePayAction(
      source,
      book,
      chapter,
    );

    expect(result, payUrl);
  });

  test(
    'return inside a regex literal does not trigger IIFE wrapping',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: 'regex return 源',
        ruleContent: ContentRule(payAction: "@js:/return/.test('return')"),
      );

      final result = await BookSourceEngine().executePayAction(
        source,
        book,
        chapter,
      );

      expect(result, isTrue);
    },
  );

  test('regex literal after division does not trigger IIFE wrapping', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '除法 RHS regex 源',
      ruleContent: ContentRule(payAction: "@js:1 / /return/.test('return')"),
    );

    final result = await BookSourceEngine().executePayAction(
      source,
      book,
      chapter,
    );

    expect(result, isA<num>());
    expect((result as num).toDouble(), 1);
  });

  test(
    'object property named return remains a JavaScript expression',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '对象 return 属性源',
        ruleContent: ContentRule(payAction: '@js:({return:true})'),
      );

      final result = await BookSourceEngine().executePayAction(
        source,
        book,
        chapter,
      );

      expect(result, isA<Map>());
      expect(result, containsPair('return', true));
    },
  );

  test(
    'object method return does not trigger top-level IIFE wrapping',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '对象 method 源',
        ruleContent: ContentRule(
          payAction: '@js:const h={unlock(){return true;}}; h.unlock();',
        ),
      );

      final result = await BookSourceEngine().executePayAction(
        source,
        book,
        chapter,
      );

      expect(result, isTrue);
    },
  );

  test('class method return does not trigger top-level IIFE wrapping', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: 'class method 源',
      ruleContent: ContentRule(
        payAction:
            '@js:class Unlocker{unlock(){return true;}} new Unlocker().unlock();',
      ),
    );

    final result = await BookSourceEngine().executePayAction(
      source,
      book,
      chapter,
    );

    expect(result, isTrue);
  });

  test(
    'bare relative payAction paths resolve against the chapter URL',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '裸相对付费路径源',
        ruleContent: ContentRule(payAction: '../pay/3'),
      );

      final result = await BookSourceEngine().executePayAction(
        source,
        book,
        chapter,
      );

      expect(result, 'https://source.example/pay/3');
    },
  );

  test(
    'bare relative query payAction resolves against the chapter URL',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '裸相对 query 源',
        ruleContent: ContentRule(payAction: 'pay?episode=3'),
      );

      final result = await BookSourceEngine().executePayAction(
        source,
        book,
        chapter,
      );

      expect(result, 'https://source.example/chapter/pay?episode=3');
    },
  );

  test('BookSourceService resolves a relative JS pay URL', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '相对付费 URL 源',
      ruleContent: ContentRule(payAction: "@js:'pay?episode=3'"),
    );
    final service = BookSourceService(
      BookSourceRepository(),
      bookSourceEngine: BookSourceEngine(),
    );

    final result = await service.executePayAction(source, book, chapter);

    expect(result.kind, PayActionResultKind.openUrl);
    expect(result.url, 'https://source.example/chapter/pay?episode=3');
  });

  test('payAction java.ajax completes through two-phase replay', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    final requestedPaths = <String>[];
    final baseUrl = 'http://${server.address.host}:${server.port}';
    server.listen((request) async {
      requestedPaths.add(request.uri.path);
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.json;
      if (request.uri.path == '/unlock') {
        request.response.write('{"url":"$baseUrl/pay/chapter/3"}');
      } else {
        request.response.statusCode = io.HttpStatus.notFound;
      }
      await request.response.close();
    });

    final source = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: 'AJAX 付费源',
      enabledCookieJar: false,
      ruleContent: ContentRule(
        payAction:
            "@js:JSON.parse(java.ajax(source.bookSourceUrl + '/unlock')).url",
      ),
    );
    final service = BookSourceService(
      BookSourceRepository(),
      bookSourceEngine: BookSourceEngine(httpClient: HttpClient()),
    );

    final result = await service.executePayAction(
      source,
      Book(bookUrl: '$baseUrl/book/1', origin: baseUrl, name: 'AJAX 付费书'),
      BookChapter(
        bookUrl: '$baseUrl/book/1',
        url: '$baseUrl/chapter/3',
        title: '付费章节',
        index: 2,
      ),
    );

    expect(requestedPaths, ['/unlock']);
    expect(result.kind, PayActionResultKind.openUrl);
    expect(result.url, '$baseUrl/pay/chapter/3');
  });

  test('nested function return keeps the final payAction expression', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '付费规则源',
      ruleContent: ContentRule(
        payAction: 'function unlock() { return true; } unlock();',
      ),
    );

    final result = await BookSourceEngine().executePayAction(
      source,
      book,
      chapter,
    );

    expect(result, isTrue);
  });

  test(
    'concurrent payAction requests keep requestContext variables isolated',
    () async {
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '并发付费规则源',
        ruleContent: ContentRule(payAction: "@js:java.get('token')"),
      );
      final engine = BookSourceEngine();
      final firstContext = BookSourceRequestContext.create(
        variableStoreJson: '{"token":"first"}',
        bookSourceUrl: source.bookSourceUrl,
        requestType: 'payAction',
      );
      final secondContext = BookSourceRequestContext.create(
        variableStoreJson: '{"token":"second"}',
        bookSourceUrl: source.bookSourceUrl,
        requestType: 'payAction',
      );

      final results = await Future.wait(<Future<dynamic>>[
        engine.withRequestContext(firstContext, () async {
          await Future<void>.delayed(Duration.zero);
          return engine.executePayAction(
            source,
            book,
            chapter,
            requestContext: firstContext,
          );
        }),
        engine.withRequestContext(secondContext, () async {
          await Future<void>.delayed(Duration.zero);
          return engine.executePayAction(
            source,
            book,
            chapter,
            requestContext: secondContext,
          );
        }),
      ]);

      expect(results, ['first', 'second']);
    },
  );

  test('concurrent getBookInfo rules isolate @get request variables', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    final baseUrl = 'http://${server.address.host}:${server.port}';
    server.listen((request) async {
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.json;
      request.response.write('{"name":"ignored","author":"ignored"}');
      await request.response.close();
    });

    final engine = BookSourceEngine(httpClient: HttpClient());
    final service = BookSourceService(
      BookSourceRepository(),
      bookSourceEngine: engine,
    );
    BookSource makeSource(String token) => BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '并发 @get 源',
      enabledCookieJar: false,
      variableStore: '{"token":"$token"}',
      ruleBookInfo: BookInfoRule(name: '@get:{token}', author: '@get:{token}'),
    );

    final books = await Future.wait<Book?>([
      service.getBookInfo(makeSource('first'), '$baseUrl/book'),
      service.getBookInfo(makeSource('second'), '$baseUrl/book'),
    ]);

    expect(books.map((value) => value?.name), ['first', 'second']);
    expect(books.map((value) => value?.author), ['first', 'second']);
  });

  test('concurrent getBookInfo rules isolate @get request variables', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(
      () => io.HttpOverrides.global =
          previousOverrides ?? _DefaultHttpOverrides(),
    );

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    final baseUrl = 'http://${server.address.host}:${server.port}';
    server.listen((request) async {
      request.response.statusCode = io.HttpStatus.ok;
      request.response.headers.contentType = io.ContentType.json;
      request.response.write('{"name":"ignored","author":"ignored"}');
      await request.response.close();
    });

    final service = BookSourceService(
      BookSourceRepository(),
      bookSourceEngine: BookSourceEngine(),
    );
    BookSource makeSource(String token) => BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: '并发 @get 源',
      enabledCookieJar: false,
      variableStore: '{"token":"$token"}',
      ruleBookInfo: BookInfoRule(name: '@get:{token}', author: '@get:{token}'),
    );

    final books = await Future.wait<Book?>([
      service.getBookInfo(makeSource('first'), '$baseUrl/book'),
      service.getBookInfo(makeSource('second'), '$baseUrl/book'),
    ]);

    expect(books.map((value) => value?.name), ['first', 'second']);
    expect(books.map((value) => value?.author), ['first', 'second']);
  });

  test('truthy payAction result requests TOC/content refresh', () async {
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '付费规则源',
      ruleContent: ContentRule(payAction: 'return true;'),
    );
    final service = BookSourceService(
      BookSourceRepository(),
      bookSourceEngine: BookSourceEngine(),
    );

    final result = await service.executePayAction(source, book, chapter);

    expect(result.kind, PayActionResultKind.refreshChapterList);
  });
}
