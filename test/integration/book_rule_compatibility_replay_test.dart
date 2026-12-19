@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/providers/book_search_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('社区书源：使用原始全本同人规则解析历史搜索响应', () async {
    final rules =
        jsonDecode(
              await io.File(
                'test/fixtures/book_sources/booksource_18.json',
              ).readAsString(),
            )
            as List;
    final original = rules.cast<Map<String, dynamic>>().singleWhere(
      (source) => source['bookSourceName'] == '全本同人',
    );
    final fixture = await io.File(
      'test/integration/booksource_18/fixtures/qbtr/search.html',
    ).readAsString();
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    addTearDown(JsEngine.resetSharedInstance);
    server.listen((request) async {
      request.response.headers.contentType = io.ContentType.html;
      request.response.write(fixture);
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    await io.HttpOverrides.runWithHttpOverrides(() async {
      final source = BookSource.fromJson({
        'bookSourceUrl': base,
        'bookSourceName': original['bookSourceName'],
        'enabledCookieJar': false,
        'searchUrl': '$base/search?q={{key}}',
        'ruleSearch': original['ruleSearch'],
      });
      final results = await BookSourceEngine().searchBooks(source, '斗破苍穹');
      expect(results.first.name, '从斗破苍穹模拟到大主宰');
      expect(results.first.bookUrl, '$base/tongren/8595.html');
      expect(results.first.author, contains('千影残光'));
      expect(results.first.latestChapterTitle, '2024-11-26');
      expect(results[1].bookUrl, '$base/tongren/4451.html');
    }, _LoopbackOnly(server.port));
  });

  test('旧书源把登录后的搜索结果用于详情、分页目录和分页正文', () async {
    final db = await openDatabase(inMemoryDatabasePath);
    final database = DatabaseService.instance;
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

    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final requests = <(String, String, String, String?, String?)>[];

    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final path = request.uri.path;
      final cookie = request.headers.value(io.HttpHeaders.cookieHeader);
      requests.add((
        request.method,
        path,
        body,
        cookie,
        request.headers.value('X-Replay'),
      ));
      final response = request.response;
      response.headers.contentType = io.ContentType(
        'text',
        'html',
        charset: 'utf-8',
      );
      if (path == '/login') {
        response.cookies.add(io.Cookie('replay_session', 'reader')..path = '/');
        response.write('signed in');
      } else if (cookie != 'replay_session=reader') {
        response.statusCode = io.HttpStatus.unauthorized;
      } else {
        switch (path) {
          case '/find/2/reader':
            response.headers.contentType = io.ContentType.json;
            response.write('''
{"items":[{"title":"雾港 [连载]","author":"林舟","route":"/books/7"}]}
''');
          case '/dates':
            response.headers.contentType = io.ContentType.json;
            response.write(
              jsonEncode({
                'items': [
                  for (final (index, value) in [
                    '2026-02-30',
                    '2025-01-01T08:00:00+08:00',
                    '2026年1月2日 9:30',
                    1672531200,
                    1704067200000,
                    '刚刚',
                  ].indexed)
                    {
                      'title': '雾港版本$index',
                      'author': '林舟',
                      'route': '/v/$index',
                      'date': value,
                    },
                ],
              }),
            );
          case '/books/7':
            response.write('''
<html><body><h1>雾港</h1><span class="author">林舟</span>
<time>2024-02-29 13:00</time>
<a class="toc" href="/catalog/7">目录</a></body></html>
''');
          case '/pinned':
            final descending = request.uri.queryParameters['desc'] == '1';
            final order = descending ? [3, 4, 4, 3, 2, 1] : [4, 3, 1, 2, 3, 4];
            for (final n in order) {
              response.write('<li><a href="/read/$n">第$n章</a></li>');
            }
          case '/catalog/7':
            response.write('''
<html><body><ul><li><a href="/read/1">启航</a></li></ul>
<a class="next" href="/catalog/7-more">下一页</a></body></html>
''');
          case '/catalog/7-more':
            response.write('''
<html><body><ul><li><a href="/read/2">回港</a></li></ul></body></html>
''');
          case '/read/1':
            response.write('''
<html><body><div class="copy">雾从海上来。[页脚]</div>
<a class="next" href="/read/1-more">继续</a></body></html>
''');
          case '/read/1-more':
            response.write('''
<html><body><div class="copy">船灯亮了。[页脚]</div>
<a class="next" href="/read/2">下一章</a></body></html>
''');
          default:
            response.statusCode = io.HttpStatus.notFound;
        }
      }
      await response.close();
    });

    await io.HttpOverrides.runWithHttpOverrides(() async {
      final source = BookSource.fromJson({
        'bookSourceUrl': base,
        'bookSourceName': '雾港离线书源',
        'enabledCookieJar': true,
        'header': '{"X-Replay":"source"}',
        'searchUrl':
            '<js>"/find/" + page + "/" + java.get("shelf")</js>@result,'
            '{"method":"POST","body":"query={{key}}",'
            '"headers":{"X-Replay":"search"}}',
        'ruleSearch': {
          'bookList': r'$.items[*]',
          'name': r'$.title##\s*\[连载\]$',
          'author': r'$.author',
          'bookUrl': r'$.route',
        },
        'ruleBookInfo': {
          'name': '@XPath://h1/text()',
          'author': '.author@text',
          'tocUrl': '.toc@href',
        },
        'ruleToc': {
          'chapterList': 'li',
          'chapterName': 'a@text',
          'chapterUrl': 'a@href',
          'nextTocUrl': '.next@href',
        },
        'ruleContent': {
          'content': r'.copy@text##\[页脚\]',
          'nextContentUrl': '.next@href',
        },
      });
      final client = HttpClient();
      await client.request(url: '$base/login', enableCookieJar: true);
      final engine = BookSourceEngine(httpClient: client);
      final matches = await engine.searchBooks(
        source,
        'fog coast',
        page: 2,
        requestContext: BookSourceRequestContext.create(
          bookSourceUrl: source.bookSourceUrl,
          requestType: 'search',
          variableStoreJson: '{"shelf":"reader"}',
        ),
      );
      final match = matches.single;
      expect(
        (match.name, match.author, match.bookUrl),
        ('雾港', '林舟', '$base/books/7'),
      );

      final book = await engine.getBookInfo(source, match.bookUrl);
      expect(
        (book.name, book.author, book.tocUrl),
        ('雾港', '林舟', '$base/catalog/7'),
      );
      final chapters = await engine.getBookChapters(source, book);
      expect(chapters.map((chapter) => (chapter.title, chapter.url)), [
        ('启航', '$base/read/1'),
        ('回港', '$base/read/2'),
      ]);
      final content = await engine.getChapterContent(
        source,
        chapters.first,
        book: book,
        nextChapterUrl: chapters.last.url,
      );
      expect(content.split(RegExp(r'\s+')).where((part) => part.isNotEmpty), [
        '雾从海上来。',
        '船灯亮了。',
      ]);
      expect(requests.map((request) => request.$2), [
        '/login',
        '/find/2/reader',
        '/books/7',
        '/catalog/7',
        '/catalog/7-more',
        '/read/1',
        '/read/1-more',
      ]);
      final search = requests[1];
      expect(search.$1, 'POST');
      expect(Uri.splitQueryString(search.$3), {'query': 'fog coast'});
      expect(search.$5, 'search');
      expect(
        requests.skip(1).map((request) => request.$4),
        everyElement('replay_session=reader'),
      );
      expect(match.latestChapterTime, isNull);

      for (final descending in [false, true]) {
        final pinned = await engine.getBookChapters(
          source,
          Book(
            bookUrl: '$base/books/7',
            origin: base,
            tocUrl: '$base/pinned?desc=${descending ? 1 : 0}',
            name: '雾港',
          ),
        );
        expect(pinned.map((chapter) => chapter.index), [0, 1, 2, 3]);
        expect(pinned.map((chapter) => chapter.url), [
          for (final n in descending ? [4, 3, 2, 1] : [1, 2, 3, 4])
            '$base/read/$n',
        ]);
      }

      // Drive the actual source rule through persistence, search and sorting.
      SharedPreferences.setMockInitialValues({});
      final sources = BookSourceRepository(databaseService: database);
      await sources.insertOrUpdateBookSource(
        source.copyWith(
          searchUrl: '$base/dates',
          ruleSearch: SearchRule.fromJson({
            ...source.ruleSearch!.toJson(),
            'updateTime': r'$.date',
          }),
        ),
      );
      final provider = BookSearchProvider(
        bookSourceService: BookSourceService(sources, bookSourceEngine: engine),
        bookSourceRepository: sources,
        bookRepository: BookRepository(databaseService: database),
        searchRepository: SearchRepository(databaseService: database),
      );
      addTearDown(provider.dispose);
      await provider.searchBooksWithOptions(
        '雾港',
        options: const BookSearchOptions.all(),
      );
      provider.sortResults(SortType.byLatest);
      expect(provider.searchResults.map((book) => book.latestChapterTime), [
        DateTime(2026, 1, 2, 9, 30).millisecondsSinceEpoch,
        DateTime.utc(2025).millisecondsSinceEpoch,
        1704067200000,
        1672531200000,
        null,
        null,
      ]);
      expect(provider.searchResults.first.bookUrl, '$base/v/2');

      final direct = await engine.searchBooks(
        source.copyWith(
          searchUrl: '$base/books/7',
          bookUrlPattern: r'/books/7$',
          ruleBookInfo: BookInfoRule.fromJson({
            ...source.ruleBookInfo!.toJson(),
            'updateTime': 'time@text',
          }),
        ),
        '雾港',
      );
      expect(
        direct.single.latestChapterTime,
        DateTime(2024, 2, 29, 13).millisecondsSinceEpoch,
      );
    }, _LoopbackOnly(server.port));
  });
}
