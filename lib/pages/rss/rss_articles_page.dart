import 'package:flutter/widgets.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_list_pane.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';

class RssArticlesPage extends StatelessWidget {
  RssArticlesPage({
    super.key,
    required RssSource source,
    this.onSourceEdited,
    this.refreshInvoker,
    this.repository,
  }) : scope = RssArticleListScope.source(source);

  const RssArticlesPage.scope({
    super.key,
    required this.scope,
    this.onSourceEdited,
    this.refreshInvoker,
    this.repository,
  });

  final RssArticleListScope scope;
  final ValueChanged<RssSource>? onSourceEdited;
  final Future<RssRefreshTask> Function(String sourceUrl, {bool force})? refreshInvoker;
  final RssRepository? repository;

  @override
  Widget build(BuildContext context) {
    return RssArticleListPane(
      scope: scope,
      onSourceEdited: onSourceEdited,
      refreshInvoker: refreshInvoker,
      repository: repository,
    );
  }
}
