import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';

/// Generates a long HTML content string for the given [label].
/// Long enough to bypass summary heuristics in the reader,
/// avoiding accidental network body-fetch paths during testing.
String rssLongContent(String label) {
  return '<p>$label：这是一段用于发布前验证的完整 RSS 正文内容。'
      '它需要足够长，避免阅读器把它误判为摘要并在 widget 测试中启动后台网络正文补全。'
      '这里继续补充段落文本，覆盖分栏详情区域的原生正文渲染、标题展示、滚动内容布局和基础可读性。'
      '额外加入稳定的本地正文段落，确保字符长度超过摘要启发式阈值，避免测试路径触发后台正文提取。'
      '测试只验证本地已缓存内容能稳定显示，不依赖外部站点或网络请求。</p>';
}

/// A canonical test RSS source factory.
RssSource rssTestSource({
  String url = 'https://source.example/feed.xml',
  String name = '测试源',
  String? group = '科技',
  bool enabled = true,
  int articleStyle = 0,
  int contentRenderMode = 2,
  int customOrder = 0,
}) {
  return RssSource(
    sourceUrl: url,
    sourceName: name,
    sourceGroup: group,
    enabled: enabled,
    articleStyle: articleStyle,
    contentRenderMode: contentRenderMode,
    customOrder: customOrder,
  );
}

/// A canonical test RSS article factory.
RssArticle rssTestArticle({
  required String origin,
  required String link,
  required String title,
  int order = 0,
  String sort = '',
  String? pubDate,
  String? description,
  String? content,
  String? image,
  bool read = false,
}) {
  return RssArticle(
    origin: origin,
    link: link,
    title: title,
    order: order,
    sort: sort,
    pubDate: pubDate ?? '2026-07-13T10:00:00+08:00',
    description: description ?? '<p>$title 摘要内容</p>',
    content: content ?? rssLongContent(title),
    image: image,
    read: read,
  );
}

/// A canonical test RSS star factory.
RssStar rssTestStar({
  required String origin,
  required String link,
  required String title,
  int starTime = 1000,
  String group = '默认分组',
}) {
  return RssStar(
    origin: origin,
    link: link,
    title: title,
    starTime: starTime,
    group: group,
    pubDate: '2026-07-13T10:00:00+08:00',
    description: '<p>$title 收藏摘要</p>',
    content: rssLongContent(title),
  );
}

/// Mixed RSS sources: two enabled (Alpha, Beta) plus one disabled.
List<RssSource> mixedRssSources() => <RssSource>[
  rssTestSource(url: 'https://alpha.example/feed.xml', name: 'Alpha 源', group: '科技', customOrder: 1),
  rssTestSource(url: 'https://beta.example/feed.xml', name: 'Beta 源', group: '设计', customOrder: 2),
  rssTestSource(url: 'https://off.example/feed.xml', name: '禁用源', group: '科技', enabled: false, customOrder: 3),
];

/// Mixed RSS articles: two enabled-source articles (Alpha, Beta)
/// plus one from the disabled source. None are marked read.
List<RssArticle> mixedRssArticles() => <RssArticle>[
  rssTestArticle(origin: 'https://alpha.example/feed.xml', link: 'https://shared.example/post', title: 'Alpha 共享链接', order: 40),
  rssTestArticle(origin: 'https://beta.example/feed.xml', link: 'https://shared.example/post', title: 'Beta 共享链接', order: 35),
  rssTestArticle(origin: 'https://beta.example/feed.xml', link: 'https://beta.example/a', title: 'Beta 未读 A', order: 30),
  rssTestArticle(origin: 'https://alpha.example/feed.xml', link: 'https://alpha.example/b', title: 'Alpha 未读 B', order: 20),
  rssTestArticle(origin: 'https://off.example/feed.xml', link: 'https://off.example/a', title: '禁用源文章', order: 99),
];
