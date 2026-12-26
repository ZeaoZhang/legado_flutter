import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/network/domain_strategy_cache.dart';
import 'package:legado_ios/services/rss/rss_category_detector.dart';
import 'package:legado_ios/services/rss/rss_content_service.dart';
import 'package:legado_ios/services/rss/rss_pagination_service.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';

const _base = 'https://coast.invalid';
const _firstPage = '''
<article><h2>潮汐 [简报]</h2><a href="/dispatch/tide">详情</a>
  <img src="/covers/tide.jpg"><div class="summary"><p>海况摘要</p>
  <audio src="/media/report.mp3"></audio></div></article>
<article><h2>没有链接的条目</h2></article>
<a class="next" href="/feed/archive?cursor=west">下一页</a>
''';
const _secondPage = '''
<article><h2>翻页重复条目</h2><a href="/dispatch/tide">详情</a></article>
<article><h2>灯塔 [简报]</h2><a href="/dispatch/beacon">详情</a></article>
''';
const _detailPage = '''
<article class="story"><p>港口今日恢复通航。</p>
  <img data-src="images/tide.jpg"><video src="/media/harbor.mp4"></video>
  <aside class="advert">广告标记</aside><script>tracking()</script>
</article>
<footer>正文之外</footer>
''';

RssSource _source() => RssSource(
  sourceUrl: '$_base/',
  sourceName: '港口简报',
  header: '{"X-Edition":"coast"}',
  ruleArticles: '@CSS:article',
  ruleTitle: r'h2@text##\s*\[简报\]$',
  ruleLink: 'a@href',
  ruleImage: 'img@src',
  ruleDescription: '.summary@html',
  ruleNextPage: 'a.next@href',
  ruleContent: '.story@html',
);

NetworkStrResponse _response(String url, String body, {int status = 200}) {
  return NetworkStrResponse(
    raw: Response<void>(
      requestOptions: RequestOptions(path: url),
      statusCode: status,
    ),
    body: body,
  );
}

class _ArticleReplay implements AdaptiveFetcher {
  _ArticleReplay(this.responses);

  final Map<String, NetworkStrResponse> responses;
  final requests = <(String, String, String?)>[];

  @override
  Future<AdaptiveFetchResult> fetch({
    required String url,
    String method = 'GET',
    Map<String, String>? headers,
    dynamic body,
    String? requestCharset,
    String? responseCharset,
    Duration timeout = const Duration(seconds: 5),
    int statusRetries = 0,
    CancelToken? cancelToken,
    bool forceWebView = false,
    Duration webViewDelayTime = Duration.zero,
    bool autoResolveLoginRequired = false,
    bool recordDomainFailures = true,
  }) async {
    requests.add((method, url, headers?['X-Edition']));
    final response = responses[url];
    if (response == null) throw StateError('Unexpected article URL: $url');
    return AdaptiveFetchResult(
      response: response,
      usedStrategy: DomainStrategyType.http,
      attempts: 1,
      fromCachedStrategy: false,
      elapsedMs: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RSS 网页无正文时不把摘要当作抓取成功覆盖已有短正文', () async {
    const source = RssSource(sourceUrl: _base, contentRenderMode: 2);
    const summaryOnly = RssArticle(
      origin: _base,
      link: '$_base/news/7',
      description: '渡口散记第7期',
    );
    final article = summaryOnly.copyWith(content: '<p>订阅正文第7期。</p>');
    final service = RssContentService(
      fetcher: _ArticleReplay({
        article.link: _response(article.link, '<html><body>导航</body></html>'),
      }),
    );
    expect(
      await service.ensureArticleContent(
        article: article,
        source: source,
        cacheResult: false,
      ),
      isNull,
    );
    expect(
      await service.fetchContent(article: summaryOnly, source: source),
      summaryOnly.description,
    );
  });

  test('RSS category discovery rejects a semantic failure with HTTP 200', () async {
    final response = NetworkStrResponse.withAntiBotError(
      base: _response(_base, '<link rel="alternate" type="application/rss+xml" href="/feed.xml">'),
      antiBotError: '网页需要验证',
    );
    final detector = RssCategoryDetector(fetcher: _ArticleReplay({_base: response}));

    final result = await detector.detect(_base);

    expect(result.error, '网页需要验证');
    expect(result.feedUrl, isNull);
  });

  test('社区 RSS：导入驼峰字段后原样执行列表、标题过滤、链接和图片规则', () async {
    final rules =
        jsonDecode(await File('test/fixtures/rss_48.json').readAsString())
            as List;
    final original = rules.cast<Map<String, dynamic>>().singleWhere(
      (source) => source['sourceName'] == '青桔网',
    );
    final source = RssSource.fromJson(
      RssSourceCompat.normalizeMapWithValues({
        'sourceUrl': _base,
        'sourceName': original['sourceName'],
        for (final key in [
          'ruleArticles',
          'ruleTitle',
          'ruleLink',
          'ruleImage',
        ])
          key: original[key],
      }),
    );
    final parsed = await RssParser.parse(
      source: source,
      sortName: '文章',
      sortUrl: _base,
      responseUrl: _base,
      body: '''
        <article class="posts-item"><a href="/story/7">
        <h2 class="item-heading">河岸来信</h2><img data-src="/image/7.jpg"></a>
        <a href="/author">作者</a></article>
        <div><a href="/other">其他内容</a></div>
      ''',
    );
    final item = parsed.articles.single;
    expect(item.title, '河岸来信');
    expect(item.link, '$_base/story/7');
    expect(item.image, '$_base/image/7.jpg');
  });

  test('RSS 分页结果可打开图文正文并保留列表带来的媒体', () async {
    final source = _source();
    final requests = <(String, String?)>[];
    final responses = {
      '$_base/feed?page=1': _response('$_base/feed?page=1', _firstPage),
      '$_base/feed/archive?cursor=west': _response(
        '$_base/feed/archive?cursor=west',
        _secondPage,
      ),
    };
    final pagination = RssPaginationService(
      fetcher: (url, {headers}) async {
        requests.add((url, headers?['X-Edition']));
        return responses[url] ?? (throw StateError('Unexpected page: $url'));
      },
    );
    final articles = await pagination.fetchMultiplePages(
      source: source,
      urlTemplate: '/feed?page={{page}}',
      baseUrl: _base,
      sortName: '海况',
      pageDelay: Duration.zero,
    );
    expect(requests, [
      ('$_base/feed?page=1', 'coast'),
      ('$_base/feed/archive?cursor=west', 'coast'),
    ]);
    expect(articles.map((article) => (article.title, article.link)), [
      ('潮汐', '$_base/dispatch/tide'),
      ('灯塔', '$_base/dispatch/beacon'),
    ]);
    final tide = articles.first;
    expect(tide.image, '$_base/covers/tide.jpg');
    expect(tide.description, contains('海况摘要'));

    final replay = _ArticleReplay({
      tide.link: _response(tide.link, _detailPage),
      articles.last.link: _response(articles.last.link, '', status: 404),
    });
    final reader = RssContentService(fetcher: replay);
    final article = await reader.ensureArticleContent(
      article: tide,
      source: source,
      cacheResult: false,
    );
    final content = html.parseFragment(article!.content!);
    expect(content.querySelector('p')?.text, '港口今日恢复通航。');
    expect(
      content.querySelector('img')?.attributes['src'],
      '$_base/dispatch/images/tide.jpg',
    );
    expect(
      content.querySelector('video')?.attributes['src'],
      '$_base/media/harbor.mp4',
    );
    expect(
      content.querySelector('audio')?.attributes['src'],
      '$_base/media/report.mp3',
    );
    expect(content.querySelector('aside,script,footer'), isNull);
    await expectLater(
      reader.fetchContent(article: articles.last, source: source),
      throwsA(predicate((error) => error.toString().contains('HTTP 404'))),
    );
    expect(replay.requests, [
      ('GET', tide.link, 'coast'),
      ('GET', articles.last.link, 'coast'),
    ]);
  });
}
