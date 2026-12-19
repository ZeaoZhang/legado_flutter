import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/pages/rss/rss_management_screen.dart';
import 'package:legado_ios/pages/rss/rss_articles_page.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';
import 'package:legado_ios/pages/rss/rss_article_search_page.dart';
import 'package:legado_ios/pages/rss/rss_source_edit_screen.dart';
import 'package:legado_ios/pages/rss/rss_source_debug_page.dart';
import 'package:legado_ios/pages/rss/rss_auto_refresh_settings_page.dart';
import 'package:legado_ios/pages/rss/rss_split_view_page.dart';
import 'package:legado_ios/pages/rss/rss_global_search_page.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

Map<String, dynamic>? _toJsonMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, mapValue) => MapEntry(key.toString(), mapValue));
  }
  return null;
}

RssSource? _parseRssSource(dynamic value) {
  if (value is RssSource) {
    return value;
  }

  final map = _toJsonMap(value);
  if (map == null) {
    return null;
  }

  final nestedSource = map['source'] ?? map['rssSource'];
  if (nestedSource != null && nestedSource != value) {
    return _parseRssSource(nestedSource);
  }

  try {
    return RssSource.fromJson(map);
  } catch (_) {
    return null;
  }
}

RssArticle? _parseRssArticle(dynamic value) {
  if (value is RssArticle) {
    return value;
  }

  final map = _toJsonMap(value);
  if (map == null) {
    return null;
  }

  final nestedArticle = map['article'] ?? map['rssArticle'];
  if (nestedArticle != null && nestedArticle != value) {
    return _parseRssArticle(nestedArticle);
  }

  try {
    return RssArticle.fromJson(map);
  } catch (_) {
    return null;
  }
}

RssArticleListScope _parseArticleListScope(dynamic extra) {
  if (extra is RssArticleListScope) return extra;
  final source = _parseRssSource(extra);
  if (source != null) return RssArticleListScope.source(source);
  return const RssArticleListScope.all();
}

Widget _buildMissingParamsPage(String message) {
  return Scaffold(
    appBar: AppBar(title: const Text('RSS')),
    body: IOSEmptyState(icon: Icons.rss_feed, title: message),
  );
}

/// RSS 相关路由
List<RouteBase> getRssRoutes() {
  return [
    GoRoute(
      path: AppRouter.rssSourceManagement,
      name: 'rssSourceManagement',
      builder: (context, state) => RSSManagementScreen(
        importOnOpen: state.uri.queryParameters['action'] == 'import',
      ),
    ),
    GoRoute(
      path: AppRouter.rssArticles,
      name: 'rssArticles',
      builder: (context, state) {
        final source = _parseRssSource(state.extra);
        if (source == null) {
          return _buildMissingParamsPage('缺少 RSS 源参数');
        }
        return RssArticlesPage(source: source);
      },
    ),
    GoRoute(
      path: AppRouter.rssArticleReader,
      name: 'rssArticleReader',
      builder: (context, state) {
        final extra = _toJsonMap(state.extra);
        final source = _parseRssSource(extra?['source']);
        final article = _parseRssArticle(extra?['article']);
        if (source == null || article == null) {
          return _buildMissingParamsPage('缺少 RSS 文章阅读参数');
        }
        return RssArticleReaderPage(source: source, article: article);
      },
    ),
    GoRoute(
      path: AppRouter.rssArticleSearch,
      name: 'rssArticleSearch',
      builder: (context, state) {
        final source = _parseRssSource(state.extra);
        if (source == null) {
          return _buildMissingParamsPage('缺少 RSS 源参数');
        }
        return RssArticleSearchPage(source: source);
      },
    ),
    GoRoute(
      path: AppRouter.rssSourceEdit,
      name: 'rssSourceEdit',
      builder: (context, state) {
        final source = _parseRssSource(state.extra);
        return RssSourceEditScreen(rssSource: source);
      },
    ),
    GoRoute(
      path: AppRouter.rssSourceDebug,
      name: 'rssSourceDebug',
      builder: (context, state) {
        final source = _parseRssSource(state.extra);
        if (source == null) {
          return _buildMissingParamsPage('缺少 RSS 源参数');
        }
        return RssSourceDebugPage(source: source);
      },
    ),
    GoRoute(
      path: AppRouter.rssArticleList,
      name: 'rssArticleList',
      builder: (context, state) =>
          RssArticlesPage.scope(scope: _parseArticleListScope(state.extra)),
    ),
    GoRoute(
      path: AppRouter.rssFavorites,
      name: 'rssFavorites',
      builder: (context, state) =>
          const RssArticlesPage.scope(scope: RssArticleListScope.starred()),
    ),
    GoRoute(
      path: AppRouter.rssGlobalSearch,
      name: 'rssGlobalSearch',
      builder: (context, state) => const RssGlobalSearchPage(),
    ),
    GoRoute(
      path: AppRouter.rssAutoRefreshSettings,
      name: 'rssAutoRefreshSettings',
      builder: (context, state) => const RssAutoRefreshSettingsPage(),
    ),
    GoRoute(
      path: AppRouter.rssSplitView,
      name: 'rssSplitView',
      builder: (context, state) {
        final source = _parseRssSource(state.extra);
        if (source == null) {
          return _buildMissingParamsPage('缺少 RSS 源参数');
        }
        return RssSplitViewPage(source: source);
      },
    ),
  ];
}
