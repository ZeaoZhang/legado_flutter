@Tags(['js'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/providers/book_source_validation_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:sqflite/sqflite.dart';

class _LoopbackOnly extends io.HttpOverrides {
  _LoopbackOnly(this.port);

  final int port;

  @override
  io.HttpClient createHttpClient(io.SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (uri, _, _) {
        if (uri.host != '127.0.0.1' || uri.port != port) {
          throw StateError('Unexpected replay host: $uri');
        }
        return io.Socket.startConnect(uri.host, uri.port);
      };
  }
}

class _PendingBatch {
  _PendingBatch(this.onSourceCompleted, this.onProgress);

  final void Function(ValidationResult)? onSourceCompleted;
  final void Function(double)? onProgress;
  final done = Completer<List<ValidationResult>>();
}

class _ControlledValidationService extends BookSourceValidationService {
  final batches = <_PendingBatch>[];

  @override
  Future<List<ValidationResult>> validateSources(
    List<BookSource> sources, {
    ValidationConfig? config,
    int? concurrency,
    void Function(ValidationResult)? onSourceCompleted,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) {
    final batch = _PendingBatch(onSourceCompleted, onProgress);
    batches.add(batch);
    return batch.done.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late io.HttpServer server;
  late String base;
  late List<(String, String)> requests;
  final database = DatabaseService.instance;

  setUp(() async {
    db = await openDatabase(inMemoryDatabasePath);
    addTearDown(() async {
      database.clearTestDatabase();
      await db.close();
    });
    await database.recreateSchemaForTest(db);
    await database.setTestDatabase(db);
    await JsEngine.resetSharedInstance();
    addTearDown(JsEngine.resetSharedInstance);
    final cookies = CookieManager();
    await cookies.initialize();
    await cookies.clearCookiesForDomain('127.0.0.1');
    addTearDown(() => cookies.clearCookiesForDomain('127.0.0.1'));

    server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    base = 'http://127.0.0.1:${server.port}';
    requests = [];
    server.listen((request) async {
      final path = request.uri.path;
      final body = await utf8.decoder.bind(request).join();
      final response = request.response;
      final cookie = request.headers.value(io.HttpHeaders.cookieHeader);
      requests.add((request.method, path));
      response.headers.contentType = io.ContentType.html;
      switch (path) {
        case '/login':
          response.cookies.add(io.Cookie('session', 'reader')..path = '/');
          response.write('signed in');
        case '/search/1/reader':
          if (cookie != 'session=reader') {
            response.statusCode = io.HttpStatus.unauthorized;
          } else if (request.method != 'POST' ||
              body != 'query=fog' ||
              request.headers.value('X-Replay') != 'search') {
            response.statusCode = io.HttpStatus.badRequest;
          } else {
            response.headers.contentType = io.ContentType.json;
            response.write('{"items":[{"title":"Fog","route":"/books/7"}]}');
          }
        case '/books/7':
          response.write('<h1>Fog</h1><a class="toc" href="../catalog/7">Contents</a>');
        case '/direct-search':
          await response.redirect(Uri.parse('/books/7'));
          return;
        case '/partial-search':
          response.write('<li><a href="/partial-detail">Fog</a></li>');
        case '/partial-detail':
          response.write(
            '<img src="/fog.jpg"><span class="latest">First chapter</span>'
            '<li><a href="/read/1">First chapter</a></li>',
          );
        case '/broken-detail':
          response.write('<ul><li><a href="/unparsed">Fog</a></li></ul>');
        case '/catalog/7':
          response.write('<ul><li><a href="../read/1">First chapter</a></li></ul>');
        case '/read/1':
          response.write('<article>The boat left the harbor.</article>');
        case '/explore':
          response.write('<ul><li><a href="/books/7">Fog</a></li></ul>');
        case '/unparsed':
          response.write('<html><body>Page served, no matching nodes.</body></html>');
        case '/offline':
          response.statusCode = io.HttpStatus.serviceUnavailable;
        case '/needs-login':
          response.statusCode = io.HttpStatus.unauthorized;
        default:
          response.statusCode = io.HttpStatus.notFound;
      }
      await response.close();
    });
  });

  BookSource probe(String name, String path, {String? loginUrl}) => BookSource(
    bookSourceUrl: '$base#$name',
    bookSourceName: name,
    searchUrl: path,
    loginUrl: loginUrl,
    ruleSearch: SearchRule(bookList: 'li', name: 'a@text', bookUrl: 'a@href'),
  );

  test('validates the real JS POST, cookie, discovery and reading chain', () async {
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final client = HttpClient();
      await client.request(url: '$base/login', enableCookieJar: true);
      final service = BookSourceValidationService(
        engine: BookSourceEngine(httpClient: client),
      );
      final source = BookSource.fromJson({
        'bookSourceUrl': base,
        'bookSourceName': 'Fog',
        'enabledCookieJar': true,
        'variable': '{"shelf":"reader"}',
        'searchUrl':
            '<js>"/search/" + page + "/" + java.get("shelf")</js>@result,'
            '{"method":"POST","body":"query={{key}}",'
            '"headers":{"X-Replay":"search"}}',
        'ruleSearch': {
          'bookList': r'$.items[*]',
          'name': r'$.title',
          'bookUrl': r'$.route',
        },
        'exploreUrl': '[{"title":"Popular","url":"/explore"}]',
        'ruleExplore': {'bookList': 'li', 'name': 'a@text', 'bookUrl': 'a@href'},
        'ruleBookInfo': {'name': '@XPath://h1/text()', 'tocUrl': '.toc@href'},
        'ruleToc': {'chapterList': 'li', 'chapterName': 'a@text', 'chapterUrl': 'a@href'},
        'ruleContent': {'content': 'article@text'},
      });
      final result = await service.validateSource(
        source,
        config: const ValidationConfig(testKeyword: 'fog'),
      );
      expect(result.status, '验证通过：搜索有结果');
      expect(result.testResults?['content']['success'], isTrue);
      expect(requests, [
        ('GET', '/login'),
        ('POST', '/search/1/reader'),
        ('GET', '/explore'),
        ('GET', '/books/7'),
        ('GET', '/catalog/7'),
        ('GET', '/read/1'),
      ]);
    }, _LoopbackOnly(server.port));
  });

  test('single-source action does not report success for an unparsed detail', () async {
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final source = probe('broken detail', '/broken-detail').copyWith(
        ruleBookInfo: BookInfoRule(name: 'h1@text'),
      );
      await database.insertBookSource(source);
      final provider = BookSourceProvider();
      addTearDown(provider.dispose);
      await provider.loadSources();

      final result = await provider.testSource(source.bookSourceUrl);
      expect(result.outcome, ValidationOutcome.failure);
      expect(result.status, contains('详情未解析到可用信息'));
      expect(requests, containsAll([('GET', '/broken-detail'), ('GET', '/unparsed')]));
    }, _LoopbackOnly(server.port));
  });

  test('missing search rule fails but discovery can still validate reading', () async {
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final service = BookSourceValidationService(engine: BookSourceEngine());
      final source = BookSource.fromJson({
        'bookSourceUrl': base,
        'bookSourceName': 'Discovery',
        'searchUrl': '/unparsed',
        'exploreUrl': '[{"title":"Popular","url":"/explore"}]',
        'ruleExplore': {'bookList': 'li', 'name': 'a@text', 'bookUrl': 'a@href'},
        'ruleBookInfo': {'name': 'h1@text', 'tocUrl': '.toc@href'},
        'ruleToc': {'chapterList': 'li', 'chapterName': 'a@text', 'chapterUrl': 'a@href'},
      });
      final result = await service.validateSource(source);

      expect(result.outcome, ValidationOutcome.failure);
      expect(result.testResults?['search']['message'], contains('未配置搜索规则'));
      expect(result.testResults?['explore']['success'], isTrue);
      expect(result.testResults?['chapter']['success'], isTrue);
    }, _LoopbackOnly(server.port));
  });

  test('search with no list rule follows a direct detail response', () async {
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final service = BookSourceValidationService(engine: BookSourceEngine());
      for (final pattern in [null, r'/books/\d+$']) {
        final source = BookSource.fromJson({
          'bookSourceUrl': base,
          'bookSourceName': 'Direct',
          'searchUrl': '/direct-search',
          'bookUrlPattern': ?pattern,
          'ruleBookInfo': {'name': 'h1@text'},
        });
        final result = await service.validateSource(
          source,
          config: const ValidationConfig(
            testKeyword: 'Fog',
            testTypes: [ValidationType.search],
          ),
        );

        expect(result.outcome, ValidationOutcome.success, reason: result.status);
      }
      expect(requests, [
        ('GET', '/direct-search'), ('GET', '/books/7'),
        ('GET', '/direct-search'), ('GET', '/books/7'),
      ]);
    }, _LoopbackOnly(server.port));
  });

  test('detail metadata without a title still validates chapters and content', () async {
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final service = BookSourceValidationService(engine: BookSourceEngine());
      final source = probe('partial', '/partial-search').copyWith(
        ruleBookInfo: BookInfoRule(coverUrl: 'img@src', lastChapter: '.latest@text'),
        ruleToc: TocRule(chapterList: 'li', chapterName: 'a@text', chapterUrl: 'a@href'),
        ruleContent: ContentRule(content: 'article@text'),
      );
      final result = await service.validateSource(
        source,
        config: const ValidationConfig(testKeyword: 'Fog'),
      );

      expect(result.outcome, ValidationOutcome.success, reason: result.status);
      expect(result.testResults?['bookInfo']['success'], isTrue);
      expect(result.testResults?['chapter']['success'], isTrue);
      expect(result.testResults?['content']['success'], isTrue);
      expect(requests, contains(('GET', '/read/1')));
    }, _LoopbackOnly(server.port));
  });

  test('cancelled batch cannot publish results, progress or auto-disable after restart', () async {
    final service = _ControlledValidationService();
    final provider = BookSourceValidationProvider(validationService: service);
    addTearDown(provider.dispose);
    final source = probe('retry', '/unparsed');
    final sources = [source];
    await database.insertBookSource(source);
    provider.initialize(
      sources: sources,
      autoDisableOnFailure: true,
      autoDisableThreshold: 1,
    );
    final failure = ValidationResult(
      sourceUrl: source.bookSourceUrl,
      outcome: ValidationOutcome.failure,
      status: 'old failure',
      responseTime: 1,
    );

    final oldRun = provider.startValidation(sources);
    final oldBatch = service.batches.single;
    oldBatch.onSourceCompleted!(failure); // An auto-disable lookup is now pending.
    provider.cancelValidation();
    provider.initialize(sources: sources);
    final newRun = provider.startValidation(sources);
    final newBatch = service.batches.last;
    newBatch.onProgress!(0.25);

    oldBatch.onSourceCompleted!(failure);
    oldBatch.onProgress!(1);
    oldBatch.done.complete([failure]);
    await oldRun;

    expect(provider.isValidating, isTrue);
    expect(provider.progress, 0.25);
    expect(provider.completedCount, 0);
    expect(provider.failedCount, 0);
    expect(provider.allResults, isEmpty);
    expect((await database.getAllBookSources()).single.enabled, isTrue);
    expect(provider.disabledCount, 0);

    final success = ValidationResult(
      sourceUrl: source.bookSourceUrl,
      outcome: ValidationOutcome.success,
      status: 'new success',
      responseTime: 1,
    );
    newBatch.onSourceCompleted!(success);
    newBatch.onProgress!(1);
    newBatch.done.complete([success]);
    await newRun;

    expect(provider.isValidating, isFalse);
    expect(provider.progress, 1);
    expect(provider.getResult(source.bookSourceUrl)?.outcome, ValidationOutcome.success);
  });

  test('batch distinguishes unparsed 200, network errors and login', () async {
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final service = BookSourceValidationService(engine: BookSourceEngine());
      final provider = BookSourceValidationProvider(validationService: service);
      addTearDown(provider.dispose);
      final noMatch = probe('empty', '/unparsed');
      final offline = probe('offline', '/offline');
      final login = probe('login', '/needs-login', loginUrl: '$base/login');
      final sources = [noMatch, offline, login];
      provider.initialize(sources: sources, autoDisableOnFailure: true);
      await provider.startValidation(sources);

      expect(provider.getResult(noMatch.bookSourceUrl)?.outcome, ValidationOutcome.inconclusive);
      expect(provider.getResult(offline.bookSourceUrl)?.outcome, ValidationOutcome.networkError);
      expect(provider.getResult(login.bookSourceUrl)?.outcome, ValidationOutcome.needsLogin);
      expect(provider.failedCount, 1);
      provider.setFilter(ValidationFilter.failed);
      expect(provider.results.map((result) => result.sourceUrl), [offline.bookSourceUrl]);
      expect(provider.exportReport(), contains('未确定或需登录 (2)'));
    }, _LoopbackOnly(server.port));
  });
}
