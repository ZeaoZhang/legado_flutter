import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/rss_source.dart';

void main() {
  test('source scope exposes source title and source-only actions', () {
    const source = RssSource(sourceUrl: 'https://source.example/feed.xml', sourceName: '源名称');
    final scope = RssArticleListScope.source(source);

    expect(scope.kind, RssArticleListScopeKind.source);
    expect(scope.title, '源名称');
    expect(scope.source, source);
    expect(scope.showsSourceName, isFalse);
    expect(scope.supportsSourceActions, isTrue);
    expect(scope.supportsNetworkRefresh, isTrue);
  });

  test('aggregate scopes expose fixed titles and aggregate metadata', () {
    expect(const RssArticleListScope.all().title, '全部文章');
    expect(const RssArticleListScope.unread().title, '未读');
    expect(const RssArticleListScope.starred().title, '收藏');
    expect(const RssArticleListScope.all().showsSourceName, isTrue);
    expect(const RssArticleListScope.unread().supportsSourceActions, isFalse);
    expect(const RssArticleListScope.starred().supportsNetworkRefresh, isFalse);
  });

  test('scope query codes round trip through route parsing', () {
    expect(RssArticleListScope.fromCode('all'), const RssArticleListScope.all());
    expect(RssArticleListScope.fromCode('unread'), const RssArticleListScope.unread());
    expect(RssArticleListScope.fromCode('starred'), const RssArticleListScope.starred());
    expect(const RssArticleListScope.all().code, 'all');
  });
}
