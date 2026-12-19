import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/script/rss_rule_analyzer.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';

Map<String, dynamic> _normalizeSourceJson(Map<String, dynamic> source) {
  final normalized = Map<String, dynamic>.from(source);
  const mapping = <String, String>{
    'sourceUrl': 'source_url',
    'sourceName': 'source_name',
    'sourceIcon': 'source_icon',
    'sourceGroup': 'source_group',
    'sourceComment': 'source_comment',
    'variableComment': 'variable_comment',
    'jsLib': 'js_lib',
    'enabledCookieJar': 'enabled_cookie_jar',
    'concurrentRate': 'concurrent_rate',
    'loginUrl': 'login_url',
    'loginUi': 'login_ui',
    'loginCheckJs': 'login_check_js',
    'coverDecodeJs': 'cover_decode_js',
    'sortUrl': 'sort_url',
    'singleUrl': 'single_url',
    'articleStyle': 'article_style',
    'ruleArticles': 'rule_articles',
    'ruleNextPage': 'rule_next_page',
    'ruleTitle': 'rule_title',
    'rulePubDate': 'rule_pub_date',
    'ruleDescription': 'rule_description',
    'ruleImage': 'rule_image',
    'ruleLink': 'rule_link',
    'ruleContent': 'rule_content',
    'contentWhitelist': 'content_whitelist',
    'contentBlacklist': 'content_blacklist',
    'shouldOverrideUrlLoading': 'should_override_url_loading',
    'enableJs': 'enable_js',
    'loadWithBaseUrl': 'load_with_base_url',
    'injectJs': 'inject_js',
    'contentRenderMode': 'content_render_mode',
    'lastUpdateTime': 'last_update_time',
    'customOrder': 'custom_order',
  };

  mapping.forEach((camel, snake) {
    if (normalized.containsKey(camel) && !normalized.containsKey(snake)) {
      normalized[snake] = normalized[camel];
    }
  });

  return normalized;
}

void main() {
  test('森林资源规则能从 ac=detail JSON 响应解析出文章', () async {
    final sourceFile = File('test/fixtures/rss_48.json');
    final sourceJson =
        jsonDecode(await sourceFile.readAsString()) as List<dynamic>;
    final forestSourceMap = sourceJson.cast<Map<String, dynamic>>().firstWhere(
      (item) => item['sourceName'] == '森林资源',
    );
    final source = RssSource.fromJson(_normalizeSourceJson(forestSourceMap));

    const body = '''
{
  "code": 1,
  "msg": "数据列表",
  "page": "1",
  "pagecount": 317,
  "limit": "20",
  "total": 6331,
  "list": [
    {
      "vod_id": 486680,
      "type_id": 20,
      "type_name": "精品推荐",
      "vod_name": "DASS-533 人妻按摩师NTR 按摩院内被占便宜的人妻们",
      "vod_sub": "",
      "vod_en": "DASS-533",
      "vod_status": "1",
      "vod_letter": "D",
      "vod_color": "",
      "vod_tag": "",
      "vod_class": "有码中文",
      "vod_pic": "https://img.lbpic.com/2026/01/12/8d012ed6223d647a786335557d235ab6.jpeg",
      "vod_remarks": "5.0分",
      "vod_pubdate": "",
      "vod_year": "",
      "vod_area": "日本AV",
      "vod_lang": "0",
      "vod_douban_score": "0",
      "vod_hits": "0",
      "vod_hits_day": "138",
      "vod_hits_week": "138",
      "vod_hits_month": "138",
      "vod_duration": "⏱️ 128.0分钟",
      "vod_score": "5.0",
      "vod_time": "2026-01-12 10:20:00",
      "vod_play_from": "乐播",
      "vod_play_server": "no",
      "vod_play_note": "",
      "vod_play_url": "在线播放\$https://cdn.example.com/video/master.m3u8"
    }
  ]
}
''';

    final listAnalyzer = AnalyzeRule()..setContent(body);
    final elements = await listAnalyzer.getElements(source.ruleArticles!);
    expect(elements.length, 1, reason: 'ruleArticles 应该先取到 list 条目');

    final itemAnalyzer = AnalyzeRule()..setContent(elements.first);
    final debugVodId = await itemAnalyzer.getString(r'$.vod_id');
    final debugTitle = await itemAnalyzer.getString(source.ruleTitle);
    final debugLink = await itemAnalyzer.getString(source.ruleLink);
    expect(debugVodId, '486680', reason: r'item 上直接读取 $.vod_id 应该成功');
    expect(debugTitle, isNotEmpty, reason: 'ruleTitle 应该能取到 vod_name');
    expect(debugLink, isNotEmpty, reason: 'ruleLink 应该能取到 vod_id');

    final result = await RssParser.parse(
      source: source,
      sortName: '精品推荐',
      sortUrl: 'https://slapibf.com/api.php/provide/vod/?ac=detail&pg=1&t=20',
      responseUrl:
          'https://slapibf.com/api.php/provide/vod/?ac=detail&pg=1&t=20',
      body: body,
    );

    expect(result.articles.length, 1);
    final article = result.articles.first;
    expect(article.title, contains('DASS-533'));
    expect(
      article.link,
      'https://slapibf.com/api.php/provide/vod/?ac=detail&ids=486680',
    );
    expect(article.description, contains('<video'));
    expect(
      article.image,
      'https://img.lbpic.com/2026/01/12/8d012ed6223d647a786335557d235ab6.jpeg',
    );
  });

  test('规则输出污染时丢弃脚本标题和非法图片 URL', () async {
    final source = RssSource(
      sourceUrl: 'https://example.com/feed',
      sourceName: '规则污染测试',
      ruleArticles: r'$.list[*]',
      ruleTitle: r'$.title',
      ruleLink: r'$.url',
      ruleImage: r'$.image',
    );

    const body = r'''
{"list":[{"title":"loadBannerDirect('https://pic.example.com/ad.jpeg')","url":"/article/1","image":"loadBannerDirect('https://pic.example.com/ad.jpeg')"},{"title":"正常标题","url":"/article/2","image":"https://pic.example.com/cover.jpeg"}]}
''';

    final result = await RssParser.parse(
      source: source,
      sortName: '默认',
      sortUrl: 'https://example.com/feed',
      responseUrl: 'https://example.com/feed',
      body: body,
    );

    expect(result.articles.length, 1);
    expect(result.articles.single.title, '正常标题');
    expect(result.articles.single.image, 'https://pic.example.com/cover.jpeg');
    expect(
      result.articles,
      isNot(
        contains(
          predicate<RssArticle>(
            (article) => article.title.startsWith('loadBannerDirect'),
          ),
        ),
      ),
    );
  });
}
