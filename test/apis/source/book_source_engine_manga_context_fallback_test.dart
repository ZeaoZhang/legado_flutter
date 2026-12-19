@Tags(['unit', 'js'])
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';

/// 允许真实 HTTP 请求（用于本地 HttpServer 测试）
class _AllowRealHttpOverrides extends io.HttpOverrides {}

/// 默认 HttpOverrides（用于恢复）
class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('text chapter cannot fall back to the entire reader document', () async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = io.ContentType.html;
      request.response.write(
        '<!doctype html><html><head><title>Site</title>'
        '<script type="application/ld+json">{"name":"Site"}</script></head>'
        '<body><nav>跳转到正文</nav><article class="reader-body">实际段落</article></body></html>',
      );
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final source = BookSource(
      bookSourceUrl: base,
      bookSourceName: 'Reader',
      enabledCookieJar: false,
      ruleContent: ContentRule(
        content: 'article.reader-body@html@js:missingHelper(result)',
      ),
    );
    final chapter = BookChapter(
      bookUrl: base,
      url: '$base/read',
      title: 'Chapter',
      index: 0,
    );
    final content = io.HttpOverrides.runWithHttpOverrides(
      () => BookSourceEngine(
        httpClient: HttpClient(),
      ).getChapterContent(source, chapter),
      _AllowRealHttpOverrides(),
    );
    await expectLater(content, throwsA(isA<BookSourceParseException>()));

    final validSource = source.copyWith(
      jsLib: '''
function trimLabel(value) {
  var text = value.trim();
  return text;
}
function chapterBody(value) {
  var text = value.trim(), lines = text.split('\\n'), output = [], i;
  for (i = 0; i < lines.length; i++) output.push(trimLabel(lines[i]));
  return output.join('\\n');
}
''',
      ruleContent: ContentRule(
        content: 'article.reader-body@html@js:chapterBody(result)',
      ),
    );
    final validContent = await io.HttpOverrides.runWithHttpOverrides(
      () => BookSourceEngine(
        httpClient: HttpClient(),
      ).getChapterContent(validSource, chapter),
      _AllowRealHttpOverrides(),
    );
    expect(validContent.trim(), '实际段落');
  });

  test('formats full HTML only when a chapter rule returns it', () async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = io.ContentType.html;
      request.response.write(switch (request.uri.path) {
        '/novel' =>
          '<!doctype html><html><head><title>Site</title></head>'
              '<body><script>siteScript()</script><p>实际段落</p></body></html>',
        '/manga' =>
          '<!doctype html><html><body><img src="/panel.png"></body></html>',
        '/fragment' => '<img src="/panel.png">',
        '/challenge' =>
          '<!doctype html><html><head><title>Just a moment...</title>'
              '</head><body><main><form id="challenge-form"></form></main>'
              '</body></html>',
        _ =>
          '<!-- status page --><html><head><title>Under maintenance</title>'
              '</head><body><h1>Site is under maintenance</h1>'
              '<img src="/logo.png"></body></html>',
      });
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';

    Future<String> load(String path, String rule, {int sourceType = 0}) {
      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: 'Reader',
        bookSourceType: sourceType,
        enabledCookieJar: false,
        ruleContent: ContentRule(content: rule),
      );
      final chapter = BookChapter(
        bookUrl: base,
        url: '$base$path',
        title: 'Chapter',
        index: 0,
      );
      return io.HttpOverrides.runWithHttpOverrides(
        () => BookSourceEngine(
          httpClient: HttpClient(),
        ).getChapterContent(source, chapter),
        _AllowRealHttpOverrides(),
      );
    }

    const passThrough = '<js>result</js>';
    const missingSelector = 'article.reader-body@html';
    expect((await load('/novel', passThrough)).trim(), '实际段落');
    for (final (path, rule) in [
      ('/manga', passThrough),
      ('/fragment', missingSelector),
    ]) {
      expect(
        (await load(path, rule, sourceType: 2)).trim(),
        '<img src="$base/panel.png">',
      );
    }
    await expectLater(
      load('/challenge', passThrough),
      throwsA(isA<BookSourceParseException>()),
    );
    for (final rule in [missingSelector, passThrough]) {
      await expectLater(
        load('/maintenance', rule, sourceType: 2),
        throwsA(isA<BookSourceParseException>()),
      );
    }
  });

  group('BookSourceEngine 漫画 JS 上下文与兜底回归', () {
    test('book.totalChapterNum 缺失时，应从响应推断并注入 JS 上下文', () async {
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

      final responseJson = jsonEncode({
        'data': {
          'comic_chapter': [
            {'chapter_id': 'new1', 'end_num': 1, 'rule': '/c/new/\$\$.jpg'},
            {'chapter_id': 'old1', 'end_num': 2, 'rule': '/c/old/\$\$.jpg'},
          ],
        },
      });

      server.listen((request) async {
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        request.response.write(responseJson);
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '漫画测试源',
        bookSourceType: 2,
        enabledCookieJar: false,
        ruleContent: ContentRule(
          content:
              '<js>JSON.parse(result);result=String(book.totalChapterNum);</js>',
        ),
      );

      final book = Book(
        bookUrl: '$base/book/1',
        tocUrl: '$base/toc',
        origin: base,
        originName: '漫画测试源',
        name: '测试漫画',
        author: '作者',
        totalChapterNum: 0, // 故意置0，验证响应推断补全
      );
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        url: '$base/api/getcomicinfo_body/?chapter_id=old1',
        title: '序章',
        index: 0,
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final content = await engine.getChapterContent(
        source,
        chapter,
        book: book,
      );

      expect(content.trim(), '2');
    });

    test('book.totalChapterNum 失真且会导致索引越界时，应自动纠偏为响应章节数', () async {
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

      final responseJson = jsonEncode({
        'data': {
          'comic_chapter': [
            {'chapter_id': 'new1', 'end_num': 1, 'rule': '/c/new/\$\$.jpg'},
            {'chapter_id': 'old1', 'end_num': 2, 'rule': '/c/old/\$\$.jpg'},
          ],
        },
      });

      server.listen((request) async {
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        request.response.write(responseJson);
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '漫画测试源',
        bookSourceType: 2,
        enabledCookieJar: false,
        ruleContent: ContentRule(
          content:
              '<js>JSON.parse(result);result=String(book.totalChapterNum);</js>',
        ),
      );

      final book = Book(
        bookUrl: '$base/book/1',
        tocUrl: '$base/toc',
        origin: base,
        originName: '漫画测试源',
        name: '测试漫画',
        author: '作者',
        totalChapterNum: 5, // 与响应2章不一致，且会导致 num-index 越界
      );
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        url: '$base/api/getcomicinfo_body/?chapter_id=old1',
        title: '序章',
        index: 0,
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final content = await engine.getChapterContent(
        source,
        chapter,
        book: book,
      );

      expect(content.trim(), '2');
    });

    test('漫画正文规则执行失败时抛解析错误且不回退原始 JSON', () async {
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
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        request.response.write(
          jsonEncode({
            'data': {
              'comic_chapter': [
                {'chapter_id': 'a1', 'end_num': 10, 'rule': '/c/no_ext/\$\$'},
              ],
            },
          }),
        );
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '漫画测试源',
        bookSourceType: 2,
        enabledCookieJar: false,
        ruleContent: ContentRule(
          content: '<js>throw new Error("force fail");</js>',
        ),
      );
      final chapter = BookChapter(
        bookUrl: '$base/book/1',
        url: '$base/api/getcomicinfo_body/?chapter_id=a1',
        title: '第一话',
        index: 0,
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      await expectLater(
        engine.getChapterContent(source, chapter),
        throwsA(
          isA<BookSourceParseException>().having(
            (exception) => exception.phase,
            'phase',
            'content',
          ),
        ),
      );
    });

    test('非漫画类型但 JS 正文失败时，不应把 JSON 原文回退到阅读页', () async {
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
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.json;
        request.response.write(
          jsonEncode({
            'data': {
              'comic_name': '恶之环',
              'comic_desc': '测试描述',
              'comic_chapter': [
                {'chapter_id': 'a1', 'rule': '/comic/path/\$\$.jpg'},
              ],
            },
          }),
        );
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '综合测试源',
        bookSourceType: 0,
        enabledCookieJar: false,
        ruleContent: ContentRule(
          content: '<js>throw new Error("force fail");</js>',
        ),
      );
      final chapter = BookChapter(
        bookUrl: '$base/book/1',
        url: '$base/api/getcomicinfo_body/?chapter_id=a1',
        title: '第一话',
        index: 0,
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final content = await engine.getChapterContent(source, chapter);

      expect(content, isNot(contains('"comic_name"')));
      expect(content, isNot(contains('"comic_desc"')));
      expect(content, isNot(contains('测试描述')));
    });

    test('起点正文规则 chapter.isVip() 应按布尔字段执行且不触发图片兜底', () async {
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
        request.response.statusCode = io.HttpStatus.ok;
        request.response.headers.contentType = io.ContentType.html;
        request.response.write(
          '<html><body><img src="/decor.png"><main id="c-794296040"><p>第一段文本</p><p>第二段文本</p></main></body></html>',
        );
        await request.response.close();
      });

      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: '起点限免（优+）',
        bookSourceType: 0,
        enabledCookieJar: false,
        ruleContent: ContentRule(
          content:
              '<js>var body=""; if(chapter.isVip()){ body=JSON.parse(result).data } else { var cid=baseUrl.match(/\\d+\\/(\\d+)/)[1]; body=org.jsoup.Jsoup.parse(String(result)).select(\'main#c-\'+cid).html(); } body</js>',
        ),
      );
      final book = Book(
        bookUrl: '$base/book/1033014772',
        tocUrl: '$base/book/1033014772',
        origin: base,
        originName: '起点限免（优+）',
        name: '青山',
        author: '会说话的肘子',
      );
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        url: '$base/chapter/1033014772/794296040/',
        title: '1、归零',
        index: 0,
        isVip: false,
      );

      final engine = BookSourceEngine(httpClient: HttpClient());
      final content = await engine.getChapterContent(
        source,
        chapter,
        book: book,
      );

      expect(content, contains('第一段文本'));
      expect(content, contains('第二段文本'));
      expect(content, isNot(contains('<img')));
      expect(content, isNot(contains('decor.png')));
    });
  });
}
