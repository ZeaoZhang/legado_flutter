@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';

class _RealHttpOverrides extends io.HttpOverrides {}

Map<String, dynamic> _page(
  List<Map<String, String>> chapters, [
  Object? next,
]) => {'data': chapters, 'next': ?next};

Map<String, String> _chapter(int number, {String? url}) => {
  'title': 'Chapter $number',
  'id': '$number',
  'url': url ?? '/chapter/$number',
};

Future<List<BookChapter>> _loadToc(
  Future<void> Function(int page, io.HttpResponse response) respond, {
  String chapterName = r'$.title',
  int? maxPages,
}) async {
  final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
  addTearDown(() async => server.close(force: true));
  server.listen((request) async {
    final page = int.parse(request.uri.pathSegments.last);
    await respond(page, request.response);
  });
  final base = 'http://${server.address.host}:${server.port}';
  final source = BookSource(
    bookSourceUrl: base,
    bookSourceName: 'Loopback TOC',
    enabledCookieJar: false,
    ruleToc: TocRule(
      chapterList: r'$.data',
      chapterName: chapterName,
      chapterUrl: r'$.url',
      nextTocUrl: r'$.next',
    ),
  );
  final book = Book(
    bookUrl: '$base/book',
    tocUrl: '$base/toc/1',
    origin: base,
    originName: source.bookSourceName,
    name: 'Loopback book',
    author: 'Author',
  );
  return io.HttpOverrides.runWithHttpOverrides(() {
    final engine = BookSourceEngine(httpClient: HttpClient());
    return maxPages == null
        ? engine.getBookChapters(source, book)
        : engine.getBookChapters(source, book, maxTocPages: maxPages);
  }, _RealHttpOverrides());
}

Future<void> _json(io.HttpResponse response, Map<String, dynamic> body) async {
  response.headers.contentType = io.ContentType.json;
  response.write(jsonEncode(body));
  await response.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'missing or placeholder names use final positions across TOC pages',
    () async {
      final chapters = await _loadToc((page, response) {
        return _json(
          response,
          page == 1
              ? _page([_chapter(1), _chapter(2)..['title'] = '第 章'], '/toc/2')
              : _page([
                  _chapter(3)..['title'] = '',
                  _chapter(4)..['title'] = '第　章 夜雨',
                ]),
        );
      });
      expect(chapters.map((c) => c.title), [
        'Chapter 1',
        '第2章',
        '第3章',
        '第4章 夜雨',
      ]);
      expect(chapters.map((c) => Uri.parse(c.url).path), [
        '/chapter/1',
        '/chapter/2',
        '/chapter/3',
        '/chapter/4',
      ]);
    },
  );

  test(
    'HTML TOC runs source helpers and extracts href from the current anchor',
    () async {
      final server = await io.HttpServer.bind(
        io.InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = io.ContentType.html;
        request.response.write(
          '<div id="list"><dl><a href="/chapter/1"><dd>简介</dd></a></dl></div>',
        );
        await request.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: 'TOC source',
        enabledCookieJar: false,
        jsLib: 'function kbTocName(value) { return value.trim(); }',
        ruleToc: TocRule(
          chapterList: 'div#list dl a',
          chapterName: 'dd@text@js:kbTocName(result)',
          chapterUrl: '@href',
        ),
      );
      final chapters = await io.HttpOverrides.runWithHttpOverrides(
        () => BookSourceEngine(httpClient: HttpClient()).getBookChapters(
          source,
          Book(
            bookUrl: '$base/book',
            tocUrl: '$base/toc',
            origin: base,
            name: 'Book',
          ),
        ),
        _RealHttpOverrides(),
      );
      expect(chapters.single.title, '简介');
      expect(chapters.single.url, '$base/chapter/1');
    },
  );

  test(
    'chapter title replacement runs once and preserves chapter links',
    () async {
      final chapters = await _loadToc((page, response) {
        return _json(response, _page([_chapter(1), _chapter(2)]));
      }, chapterName: r'$.title##^(.+)$##$1');
      expect(chapters.map((chapter) => chapter.title), [
        'Chapter 1',
        'Chapter 2',
      ]);
      expect(chapters.map((chapter) => Uri.parse(chapter.url).path), [
        '/chapter/1',
        '/chapter/2',
      ]);
    },
  );

  test(
    'follows a chain beyond 50 pages and stops on a revisited URL',
    () async {
      final chapters = await _loadToc((page, response) {
        final next = page == 52 ? 1 : page + 1;
        return _json(response, _page([_chapter(page)], '/toc/$next'));
      });
      expect(chapters.map((chapter) => chapter.title), [
        for (var page = 1; page <= 52; page++) 'Chapter $page',
      ]);
      expect(chapters.map((chapter) => chapter.index), [
        for (var index = 0; index < 52; index++) index,
      ]);
    },
  );

  test(
    'throws a distinct error when the safety limit leaves a page unread',
    () async {
      final chapters = _loadToc((page, response) {
        return _json(response, _page([_chapter(page)], '/toc/${page + 1}'));
      }, maxPages: 2);
      await expectLater(
        chapters,
        throwsA(
          isA<BookSourceTocPageLimitException>().having(
            (error) => error.maxPages,
            'maxPages',
            2,
          ),
        ),
      );
    },
  );

  test('accepts a legitimate empty tail at the page limit', () async {
    final chapters = await _loadToc((page, response) {
      return _json(
        response,
        page == 1 ? _page([_chapter(1)], '/toc/2') : _page([], '/toc/1'),
      );
    }, maxPages: 2);
    expect(chapters.map((chapter) => chapter.title), ['Chapter 1']);
  });

  test('follows a repeated pinned block to the remaining chapters', () async {
    final chapters = await _loadToc((page, response) {
      return _json(
        response,
        page < 3
            ? _page([_chapter(1)], '/toc/${page + 1}')
            : _page([_chapter(2)]),
      );
    });
    expect(chapters.map((chapter) => chapter.title), [
      'Chapter 1',
      'Chapter 2',
    ]);
  });

  test(
    'changing URLs with no progress fail instead of saving a prefix',
    () async {
      final visited = <int>[];
      final chapters = _loadToc((page, response) {
        visited.add(page);
        return _json(response, _page([_chapter(1)], '/toc/${page + 1}'));
      }, maxPages: 5);
      await expectLater(chapters, throwsA(isA<BookSourceParseException>()));
      expect(visited, [1, 2, 3]);
    },
  );

  test(
    'rejects a failed listed page without returning the earlier chapters',
    () async {
      final chapters = _loadToc((page, response) {
        if (page == 2) response.statusCode = io.HttpStatus.serviceUnavailable;
        return _json(
          response,
          page == 1
              ? _page([_chapter(1)], ['/toc/2', '/toc/3'])
              : _page([_chapter(page)]),
        );
      });
      await expectLater(
        chapters,
        throwsA(
          isA<BookSourceNetworkException>().having(
            (error) => error.statusCode,
            'statusCode',
            503,
          ),
        ),
      );
    },
  );

  test('rejects a transport failure during pagination', () async {
    final chapters = _loadToc((page, response) async {
      if (page == 1) {
        await _json(response, _page([_chapter(1)], '/toc/2'));
      } else {
        final socket = await response.detachSocket(writeHeaders: false);
        socket.destroy();
      }
    });
    await expectLater(
      chapters,
      throwsA(
        isA<BookSourceNetworkException>().having(
          (error) => error.requestUrl,
          'requestUrl',
          endsWith('/toc/2'),
        ),
      ),
    );
  });

  test(
    'rejects an unparseable chain page that advertises another page',
    () async {
      final chapters = _loadToc((page, response) {
        return _json(
          response,
          _page(page == 2 ? [] : [_chapter(page)], '/toc/${page + 1}'),
        );
      }, maxPages: 3);
      await expectLater(
        chapters,
        throwsA(
          isA<BookSourceParseException>().having(
            (error) => error.message,
            'message',
            contains('第2页'),
          ),
        ),
      );
    },
  );

  test('preserves a structured login error from a later page', () async {
    final chapters = _loadToc((page, response) {
      return _json(
        response,
        page == 1
            ? _page([_chapter(1)], '/toc/2')
            : {'code': 4005, 'msg': '认证失败', 'data': []},
      );
    });
    await expectLater(
      chapters,
      throwsA(
        isA<NeedsLoginException>().having(
          (error) => error.authErrorCode,
          'authErrorCode',
          4005,
        ),
      ),
    );
  });

  test('keeps chapter variables in dedup and discards pinned copies', () async {
    final chapters = await _loadToc((page, response) {
      final first = _chapter(1, url: '/shared');
      final second = _chapter(2, url: '/shared');
      return _json(
        response,
        page == 1 ? _page([second, first], '/toc/2') : _page([first, second]),
      );
    }, chapterName: r'$.title@put:{chapterId:$.id}');
    expect(chapters.map((chapter) => chapter.title), [
      'Chapter 1',
      'Chapter 2',
    ]);
    expect(chapters.map((chapter) => jsonDecode(chapter.variable!)), [
      {'_KEYVALUE_PUT_': 'Chapter 1', 'chapterId': '1'},
      {'_KEYVALUE_PUT_': 'Chapter 2', 'chapterId': '2'},
    ]);
    expect(chapters.map((chapter) => chapter.index), [0, 1]);
  });
}
