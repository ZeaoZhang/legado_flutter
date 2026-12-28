import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';

class _Loopback extends io.HttpOverrides {}

void main() {
  // Replay rules against synthetic responses, without importing source scripts,
  // credentials, book text, or making requests to the original sites.
  Future<List<BookChapter>> parse(
    String body,
    TocRule rule, {
    String? variable,
  }) async {
    final server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = body.startsWith('{')
          ? io.ContentType.json
          : io.ContentType.html;
      request.response.write(body);
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    return io.HttpOverrides.runWithHttpOverrides(
      () => BookSourceEngine(httpClient: HttpClient()).getBookChapters(
        BookSource(
          bookSourceUrl: base,
          bookSourceName: '目录规则',
          enabledCookieJar: false,
          ruleToc: rule,
        ),
        Book(
          bookUrl: '$base/book',
          origin: base,
          name: '样书',
          variable: variable,
        ),
      ),
      _Loopback(),
    );
  }

  test(
    'restore real names before falling back, after deduplication and reversal',
    () async {
      final chapters = await parse(
        '''
      <dl id="list">
        <dd><a href="/c">第 章</a></dd>
        <dd><a href="/c">第 章</a></dd>
        <dd><a href="/b" title="第27章 夜雨">第 章</a></dd>
        <dd><a href="/a"></a></dd>
        <dd></dd>
      </dl>''',
        TocRule(
          chapterList: '-id.list@tag.dd',
          chapterName: 'tag.a@text',
          chapterUrl: 'tag.a@href',
        ),
      );
      expect(chapters.map((c) => c.title), ['第1章', '第27章 夜雨', '第3章']);
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b', '/c']);
      expect(chapters.map((c) => c.index), [0, 1, 2]);
    },
  );

  test(
    'do not turn empty entries or deliberately filtered navigation into chapters',
    () async {
      final chapters = await parse(
        '''
      <div class="list">
        <a href="/prev">上一页</a><a href="/c">序章</a>
        <a href="/next">下一页</a><a></a>
      </div>''',
        TocRule(
          chapterList: '.list a',
          chapterName: 'text##上一页|下一页',
          chapterUrl: 'href',
        ),
      );
      expect(chapters.single.title, '序章');
      await expectLater(
        parse(
          '<div><a></a></div>',
          TocRule(
            chapterList: 'div a',
            chapterName: 'text',
            chapterUrl: 'href',
          ),
        ),
        throwsA(isA<BookSourceParseException>()),
      );
    },
  );

  test(
    'JS title filtering does not resurrect navigation via fallback',
    () async {
      final chapters = await parse(
        '''
      <div class="list">
        <a href="/prev" title="上一页">上一页</a>
        <a href="/a">开篇</a>
        <a href="/b" title="归途">第 章</a>
        <a href="/c"></a>
        <a href="/next">下一页</a>
      </div>''',
        TocRule(
          chapterList: '.list a',
          chapterName: r"text@js:/页$/.test(result)?'':result",
          chapterUrl: 'href',
        ),
      );
      expect(chapters.map((c) => c.title), ['开篇', '归途', '第3章']);
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b', '/c']);
    },
    tags: ['js'],
  );

  test(
    'regex title filtering distinguishes erased and missing JSON titles',
    () async {
      final chapters = await parse(
        jsonEncode({
          'items': [
            {'text': '下一页', 'title': '导航', 'href': '/next'},
            {'text': '', 'title': '开篇', 'href': '/a'},
            {'href': '/b'},
          ],
        }),
        TocRule(
          chapterList: 'items',
          chapterName: r'text##^.*页$',
          chapterUrl: 'href',
        ),
      );
      expect(chapters.map((c) => c.title), ['开篇', '第2章']);
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b']);
    },
  );

  test(
    'exclude all pinned indices before extracting the remaining anchors',
    () async {
      final chapters = await parse(
        '''
      <dl class="listmain">
        ${List.generate(12, (i) => '<dd><a href="/pin$i">置顶$i</a></dd>').join()}
        <dd><a href="/a">第一章</a></dd><dd><a href="/b">第二章</a></dd>
      </dl>''',
        TocRule(
          chapterList: 'class.listmain@dd!0:1:2:3:4:5:6:7:8:9:10:11',
          chapterName: 'tag.a@text',
          chapterUrl: 'tag.a@href',
        ),
      );
      expect(chapters.map((c) => c.title), ['第一章', '第二章']);
    },
  );

  test(
    'chained selectors handle classes, groups, self and direct text',
    () async {
      final chapters = await parse(
        '''
      <div class="wrap s-list">
        <h3 class="catalog-title">卷一</h3>
        <ul>
          <li><a href="/a"><span class="icn">&#xe905;</span>第一章</a></li>
          <li><a href="/b">第二章</a></li>
        </ul>
      </div>''',
        TocRule(
          chapterList: 'div.wrap.s-list@h3.catalog-title, li',
          chapterName:
              '{{@@span.icn@text##\ue905##🖼️}}{{@@h3.catalog-title@text||@@a@ownText}}',
          chapterUrl: 'a@href',
          isVolume: 'h3.catalog-title@text',
        ),
      );
      expect(chapters.map((c) => c.title), ['卷一', '第一章', '第二章']);
      expect(chapters.map((c) => c.isVolume), [true, false, false]);
      expect(chapters.first.url, startsWith('卷一'));
      expect(Uri.parse(chapters.last.url).path, '/b');
    },
  );

  test('a volume rule can match a regex attribute of the current li', () async {
    final chapters = await parse(
      '''
      <ul class="profile-main">
        <li style="width:100%;padding:2px 8px">第一卷</li>
        <li style="width:calc(50% - 8px)"><a href="/1">第一章 起</a></li>
        <li style="width:100%;padding:2px 8px">第二卷</li>
        <li style="width:50%"><a href="/2">第 章 承</a></li>
      </ul>
      ''',
      TocRule(
        chapterList: '.profile-main li',
        chapterName: 'a@text||li[style~=width:100%;]@text',
        chapterUrl: 'a@href',
        isVolume: 'li[style~=width:100%;]@text',
      ),
    );
    expect(chapters.map((c) => c.isVolume), [true, false, true, false]);
    expect(chapters.map((c) => c.title), ['第一卷', '第一章 起', '第二卷', '第2章 承']);
    expect(chapters.map((c) => c.index), [0, 1, 2, 3]);
    expect(chapters.last.url, endsWith('/2'));
  });

  test(
    'volume headings without links survive deduplication and do not load the TOC as text',
    () async {
      final chapters = await parse(
        jsonEncode({
          'items': [
            {'text': '上卷', 'href': '', 'volume': true},
            {'text': '开篇', 'href': '/a', 'volume': false},
            {'text': '下卷', 'href': '', 'volume': true},
            {'text': '尾声', 'href': '/b', 'volume': false},
          ],
        }),
        TocRule(
          chapterList: 'items',
          chapterName: 'text',
          chapterUrl: 'href',
          isVolume: 'volume',
        ),
      );
      expect(chapters.map((c) => c.title), ['上卷', '开篇', '下卷', '尾声']);
      final engine = BookSourceEngine(httpClient: HttpClient());
      for (final volume in chapters.where((e) => e.isVolume)) {
        expect(volume.url, startsWith(volume.title));
        expect(
          await engine.getChapterContent(
            BookSource(
              bookSourceName: '目录规则',
              bookSourceUrl: 'https://example.invalid',
            ),
            volume.copyWith(tag: '卷简介'),
          ),
          '卷简介',
        );
      }
    },
  );

  test(
    'a standalone volume label cannot point at the catalog itself',
    () async {
      final chapters = await parse(
        '''
        <section class="works-main cl"><div class="profile-main">
          <ul><li>第一卷</li><li><a href="/a">第01章 雾港</a></li>
          <li>第二卷</li><li><a href="/b">第三卷</a></li></ul>
        </div></section>''',
        TocRule(
          chapterList: 'class.works-main cl@class.profile-main@ul@li',
          chapterName: 'li@text',
          chapterUrl: 'li@a@href',
        ),
      );
      expect(chapters.map((c) => c.title), ['第一卷', '第01章 雾港', '第二卷', '第三卷']);
      expect(chapters.map((c) => c.isVolume), [true, false, true, false]);
      expect(chapters.first.url, startsWith('第一卷'));
      expect(Uri.parse(chapters.last.url).path, '/b');
    },
  );

  test(
    'raw colon TOC keeps capture groups as data and applies title cleanup',
    () async {
      final chapters = await parse(
        '''
      <dl>正文卷<dd><a href ="/a">第17章 夜雨（求票）</a></dd>
      <dd><a href ="/b">第18章 再见</a></dd></dl>''',
        TocRule(
          chapterList: r':正文卷[\s\S]*?/dl&&href ="([^"]+)">([^<]+)',
          chapterName: r'$2##（求票）',
          chapterUrl: r'$1',
        ),
      );
      expect(chapters.map((c) => c.title), ['第17章 夜雨', '第18章 再见']);
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b']);
    },
  );

  test('raw colon TOC expands URL templates once and keeps options', () async {
    final chapters = await parse(
      r'''
      <dl><dd><a href="/a?literal=$2">第1章</a></dd>
      <dd><a href="/b?literal=@js:0&variable={{key}}&percent=%26">第2章</a></dd></dl>''',
      TocRule(
        chapterList: r':href="([^"]+)">([^<]+)',
        chapterName: r'$2',
        chapterUrl: r'$1,{"webView":true,"label":"$2"}',
      ),
    );
    expect(chapters.map((c) => c.title), ['第1章', '第2章']);
    final urls = chapters.map((c) => c.url.split(',{')).toList();
    expect(urls.map((parts) => Uri.parse(parts.first).path), ['/a', '/b']);
    expect(
      urls.map((parts) => Uri.parse(parts.first).queryParameters['literal']),
      [r'$2', '@js:0'],
    );
    expect(
      urls.map((parts) => Uri.parse(parts.first).isAbsolute),
      everyElement(isTrue),
    );
    expect(urls.map((parts) => jsonDecode('{${parts.last}')), [
      {'webView': true, 'label': '第1章'},
      {'webView': true, 'label': '第2章'},
    ]);

    final requests = <AnalyzeUrl>[];
    for (final chapter in chapters) {
      final request = AnalyzeUrl(
        originalUrl: chapter.url,
        baseUrl: chapter.bookUrl,
        variables: {'key': 'not captured'},
        hasSeparateRequestOptions: true,
      );
      await request.init();
      requests.add(request);
    }
    expect(requests.map((request) => request.useWebView()), [true, true]);
    expect(
      requests.map((request) => Uri.parse(request.getUrl()).queryParameters),
      [
        {'literal': r'$2'},
        {'literal': '@js:0', 'variable': '{{key}}', 'percent': '&'},
      ],
    );
  });

  test('capture data stays literal in authored URL and option scripts', () async {
    const path = "/chapter'+(1+1)+'";
    const label = "name'+(3+3)+'";
    final rule = TocRule(
      chapterList: r':href="([^"]+)">([^<]+)',
      chapterName: r'$2',
      chapterUrl:
          r'''@js:'$1',{"js":"result + '?name=' + encodeURIComponent('$2')"}''',
    );
    final chapter = (await parse('<a href="$path">$label</a>', rule)).single;
    final request = AnalyzeUrl(
      originalUrl: chapter.url,
      baseUrl: chapter.bookUrl,
      chapter: chapter,
      bookSource: BookSource(
        bookSourceUrl: chapter.bookUrl,
        bookSourceName: 'capture',
        ruleToc: rule,
      ),
    );
    await request.init();
    final uri = Uri.parse(request.getUrl());
    expect(Uri.decodeComponent(uri.path), path);
    expect(uri.queryParameters['name'], label);
  }, tags: ['js']);

  test(
    'entity decoding precedes capture isolation and only author variables expand',
    () async {
      final rule = TocRule(
        chapterList: r':href="([^"]+)">([^<]+)',
        chapterName: r'$2',
        chapterUrl:
            r'$1,{"webView":true,"headers":{"X-Key":"{{key}}","X-Title":"$2"},"body":"item={{key}}"}',
      );
      final chapter = (await parse(
        '<a href="/a?q=&#64;js:0&amp;b=&#x40;js:2&amp;c=&lt;js&gt;3&lt;/js&gt;">{{key}} @get:{key}</a>',
        rule,
      )).single;
      final request = AnalyzeUrl(
        originalUrl: chapter.url,
        baseUrl: chapter.bookUrl,
        chapter: chapter,
        variables: {'key': 'test"value'},
        bookSource: BookSource(
          bookSourceUrl: chapter.bookUrl,
          bookSourceName: 'capture',
          ruleToc: rule,
        ),
      );
      await request.init();
      expect(Uri.parse(request.getUrl()).queryParameters, {
        'q': '@js:0',
        'b': '@js:2',
        'c': '<js>3</js>',
      });
      expect(request.getHeaders()?['X-Key'], 'test"value');
      expect(request.getHeaders()?['X-Title'], '{{key}} @get:{key}');
      expect(request.body, 'item=test"value');
      expect(request.useWebView(), isTrue);
    },
    tags: ['js'],
  );

  test(
    'colon TOC chapter requests run authored scripts, not captured data',
    () async {
      final server = await io.HttpServer.bind(
        io.InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() async => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      Uri? requestedChapter;
      String? requestedLabel;
      server.listen((request) async {
        request.response.headers.contentType = io.ContentType.html;
        if (request.uri.path == '/book') {
          request.response.write(
            r'<a href="/chapter?literal=@js:0&variable=@get:{key}&dollar=$2">Chapter 1 @js:0 {{key}} "}"</a>',
          );
        } else {
          requestedChapter = request.uri;
          requestedLabel = request.headers.value('x-chapter-label');
          request.response.write('<div id="content">Chapter text</div>');
        }
        await request.response.close();
      });
      final source = BookSource(
        bookSourceUrl: base,
        bookSourceName: 'Colon TOC',
        enabledCookieJar: false,
        ruleToc: TocRule(
          chapterList: r'+:href="([^"]+)">([^<]+)',
          chapterName: r'$2',
          chapterUrl:
              r'$1<js>result + "&authored=yes"</js>,{"headers":{"X-Chapter-Label":"$2"}}',
        ),
        ruleContent: ContentRule(content: '@css:#content@text'),
      );
      final book = Book(bookUrl: '$base/book', origin: base, name: 'Book');
      await io.HttpOverrides.runWithHttpOverrides(() async {
        final engine = BookSourceEngine(httpClient: HttpClient());
        final chapters = await engine.getBookChapters(source, book);
        expect(
          await engine.getChapterContent(source, chapters.single, book: book),
          '　　Chapter text',
        );
      }, _Loopback());
      expect(requestedChapter?.path, '/chapter');
      expect(requestedChapter?.queryParameters, {
        'literal': '@js:0',
        'variable': '@get:{key}',
        'dollar': r'$2',
        'authored': 'yes',
      });
      expect(requestedLabel, 'Chapter 1 @js:0 {{key}} "}"');
    },
    tags: ['js'],
  );

  test(
    'bare JSON list keys keep structured rows and alternate chapter names',
    () async {
      final chapters = await parse(
        jsonEncode({
          'items': [
            {'chaptername': '第17章 夜雨', 'url': '/a'},
            {'chaptername': '第 章', 'chapterName': '第18章 归途', 'url': '/b'},
            {'url': '/c'},
            <String, dynamic>{},
          ],
        }),
        TocRule(
          chapterList: 'items',
          chapterName: 'chaptername',
          chapterUrl: 'url',
        ),
      );
      expect(chapters.map((c) => c.title), ['第17章 夜雨', '第18章 归途', '第3章']);
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b', '/c']);
    },
  );

  test(
    'keep templated multiline POST options together and ignore empty JSON sentinel rows',
    () async {
      final chapters = await parse(
        jsonEncode({
          'list': [
            {'id': 41, 'title': '上'},
            {'id': 42, 'title': '下'},
            <String, dynamic>{},
          ],
        }),
        TocRule(
          chapterList: r'$.list[*]',
          chapterName: r'$.title',
          chapterUrl: r'''{{source.getKey()}}/content,{
          "method": "POST",
          "body": {"chapterId":{{$.id}}}
        }''',
        ),
      );
      expect(chapters.map((c) => c.title), ['上', '下']);
      for (final chapter in chapters) {
        final url = chapter.url.split(',{');
        expect(Uri.parse(url.first).path, '/content');
        expect(
          jsonDecode('{${url.last}')['body']['chapterId'],
          41 + chapter.index,
        );
      }
    },
    tags: ['js'],
  );

  test('JS template URLs use each row, not the outer JSON object', () async {
    final chapters = await parse(
      jsonEncode({
        'list': [
          {'id': 41, 'name': '第一章'},
          {'id': 42, 'name': '第二章'},
        ],
      }),
      TocRule(
        chapterList:
            r'''@js:JSON.parse(result).list.map($=>({name:$.name,url:`/chapter/${$.id}`}))''',
        chapterName: 'name',
        chapterUrl: 'url',
      ),
    );
    expect(chapters.map((c) => Uri.parse(c.url).path), [
      '/chapter/41',
      '/chapter/42',
    ]);
    expect(chapters.map((c) => c.title), ['第一章', '第二章']);
  }, tags: ['js']);

  test('java.getElements keeps chapter objects selected by JSONPath', () async {
    final chapters = await parse(
      jsonEncode({
        'data': {
          'items': [
            {'cid': '1', 'title': '开篇'},
            {'cid': '2', 'title': '归途'},
          ],
        },
      }),
      TocRule(
        chapterList:
            r'''@js:java.getElements('$..items.*').map(c => ({name:c.title,url:'/read/'+c.cid}))''',
        chapterName: 'name',
        chapterUrl: 'url',
      ),
    );
    expect(chapters.map((c) => c.title), ['开篇', '归途']);
    expect(chapters.map((c) => Uri.parse(c.url).path), ['/read/1', '/read/2']);
  }, tags: ['js']);

  test('XPath position comparisons skip both navigation rows', () async {
    final chapters = await parse(
      '''
      <div id="chapterlist">
        <p><a href="/start">首页</a></p><p><a href="/a">第一章</a></p>
        <p><a href="/b">第二章</a></p><p><a href="/end">尾页</a></p>
      </div>''',
      TocRule(
        chapterList:
            "//div[@id='chapterlist']/p[position() >= 2 and position() < last()]",
        chapterName: '//a/text()',
        chapterUrl: '//a/@href',
      ),
    );
    expect(chapters.map((c) => c.title), ['第一章', '第二章']);
    expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b']);
  });

  test(
    'a source which uses href on the parent keeps unique nested links',
    () async {
      final chapters = await parse(
        '''
      <ul><li><a href="/a">第一章</a></li><li><a href="/b">第二章</a></li></ul>''',
        TocRule(chapterList: 'ul@li', chapterName: 'text', chapterUrl: 'href'),
      );
      expect(chapters.map((c) => Uri.parse(c.url).path), ['/a', '/b']);
    },
  );
  test(
    'select explicit group indices in source order, skipping other lists',
    () async {
      final chapters = await parse(
        '''
      <section class="groups"><a href="/pin">置顶</a></section>
      <section class="groups"><a href="/a">开篇</a></section>
      <section class="groups"><a href="/skip">广告</a></section>
      <section class="groups"><a href="/b">尾声</a></section>''',
        TocRule(
          chapterList: 'class.groups[1,3]@a',
          chapterName: 'text',
          chapterUrl: 'href',
        ),
      );
      expect(chapters.map((c) => c.title), ['开篇', '尾声']);
    },
  );

  test('template text, then JS, then regex cleanup use the same row', () async {
    final chapters = await parse(
      '<ul><li><a href="/a">第一百零二章 夜雨</a></li></ul>',
      TocRule(
        chapterList: 'ul@li@a',
        chapterName: r'''{{@@text}}
@js:result.replace(/^第.+章/,'第'+java.toNumChapter(result)+'章')
##夜雨##清晨''',
        chapterUrl: 'href',
      ),
    );
    expect(chapters.single.title, '第102章 清晨');
  }, tags: ['js']);

  test(
    'TOC scripts can read the book variable after selecting anchors',
    () async {
      final chapters = await parse(
        '<ul><li><a href="/a">第一章</a></li><li><a href="/b">第二章</a></li></ul>',
        TocRule(
          chapterList: '''ul@li@a
<js>var n=book.getVariable("custom"); result.slice(0, result.length-Number(n));</js>''',
          chapterName: 'text',
          chapterUrl: 'href',
        ),
        variable: '{"custom":"1"}',
      );
      expect(chapters.single.title, '第一章');
      expect(Uri.parse(chapters.single.url).path, '/a');
    },
    tags: ['js'],
  );
}
