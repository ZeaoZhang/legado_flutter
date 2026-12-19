import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:sqflite/sqflite.dart';

/// Creates all RSS tables matching the canonical production schema
/// defined in [DatabaseService._onCreate].
Future<void> createRssTestTables(Database db) async {
  await db.execute('''
    CREATE TABLE rss_sources (
      source_url TEXT PRIMARY KEY,
      source_name TEXT NOT NULL DEFAULT '',
      source_icon TEXT NOT NULL DEFAULT '',
      source_group TEXT,
      source_comment TEXT,
      enabled INTEGER NOT NULL DEFAULT 1,
      variable_comment TEXT,
      js_lib TEXT,
      enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
      concurrent_rate TEXT,
      header TEXT,
      login_url TEXT,
      login_ui TEXT,
      login_check_js TEXT,
      cover_decode_js TEXT,
      sort_url TEXT,
      single_url INTEGER NOT NULL DEFAULT 0,
      article_style INTEGER NOT NULL DEFAULT 0,
      rule_articles TEXT,
      rule_next_page TEXT,
      rule_title TEXT,
      rule_pub_date TEXT,
      rule_description TEXT,
      rule_image TEXT,
      rule_link TEXT,
      rule_content TEXT,
      content_whitelist TEXT,
      content_blacklist TEXT,
      should_override_url_loading TEXT,
      style TEXT,
      enable_js INTEGER NOT NULL DEFAULT 1,
      load_with_base_url INTEGER NOT NULL DEFAULT 1,
      inject_js TEXT,
      content_render_mode INTEGER NOT NULL DEFAULT 0,
      last_update_time INTEGER NOT NULL DEFAULT 0,
      custom_order INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.execute('''
    CREATE TABLE rss_articles (
      origin TEXT NOT NULL,
      link TEXT NOT NULL,
      sort TEXT NOT NULL DEFAULT '',
      title TEXT NOT NULL DEFAULT '',
      order_num INTEGER NOT NULL DEFAULT 0,
      pub_date TEXT,
      description TEXT,
      content TEXT,
      image TEXT,
      group_name TEXT NOT NULL DEFAULT '默认分组',
      read INTEGER NOT NULL DEFAULT 0,
      variable TEXT,
      PRIMARY KEY (origin, link)
    )
  ''');
  await db.execute('''
    CREATE TABLE rss_stars (
      origin TEXT NOT NULL,
      link TEXT NOT NULL,
      sort TEXT NOT NULL DEFAULT '',
      title TEXT NOT NULL DEFAULT '',
      star_time INTEGER NOT NULL,
      pub_date TEXT,
      description TEXT,
      content TEXT,
      image TEXT,
      group_name TEXT NOT NULL DEFAULT '默认分组',
      variable TEXT,
      PRIMARY KEY (origin, link)
    )
  ''');
  await db.execute('''
    CREATE TABLE rss_read_records (
      record TEXT PRIMARY KEY,
      read_time INTEGER NOT NULL
    )
  ''');
  await db.execute('CREATE INDEX idx_rss_sources_enabled ON rss_sources (enabled)');
  await db.execute('CREATE INDEX idx_rss_sources_custom_order ON rss_sources (custom_order ASC, source_name ASC)');
  await db.execute('CREATE INDEX idx_rss_articles_origin ON rss_articles (origin)');
  await db.execute('CREATE INDEX idx_rss_articles_origin_order ON rss_articles (origin, order_num DESC)');
  await db.execute('CREATE INDEX idx_rss_articles_order ON rss_articles (order_num DESC)');
  await db.execute('CREATE INDEX idx_rss_stars_star_time ON rss_stars (star_time DESC)');
}

/// Inserts a single [RssSource] directly into the test database.
Future<void> seedRssSource(Database db, RssSource source) async {
  await db.insert(
    RssRepository.rssSourceTable,
    {
      'source_url': source.sourceUrl,
      'source_name': source.sourceName,
      'source_icon': source.sourceIcon,
      'source_group': source.sourceGroup,
      'source_comment': source.sourceComment,
      'enabled': source.enabled ? 1 : 0,
      'variable_comment': source.variableComment,
      'js_lib': source.jsLib,
      'enabled_cookie_jar': source.enabledCookieJar ? 1 : 0,
      'concurrent_rate': source.concurrentRate,
      'header': source.header,
      'login_url': source.loginUrl,
      'login_ui': source.loginUi,
      'login_check_js': source.loginCheckJs,
      'cover_decode_js': source.coverDecodeJs,
      'sort_url': source.sortUrl,
      'single_url': source.singleUrl ? 1 : 0,
      'article_style': source.articleStyle,
      'rule_articles': source.ruleArticles,
      'rule_next_page': source.ruleNextPage,
      'rule_title': source.ruleTitle,
      'rule_pub_date': source.rulePubDate,
      'rule_description': source.ruleDescription,
      'rule_image': source.ruleImage,
      'rule_link': source.ruleLink,
      'rule_content': source.ruleContent,
      'content_whitelist': source.contentWhitelist,
      'content_blacklist': source.contentBlacklist,
      'should_override_url_loading': source.shouldOverrideUrlLoading,
      'style': source.style,
      'enable_js': source.enableJs ? 1 : 0,
      'load_with_base_url': source.loadWithBaseUrl ? 1 : 0,
      'inject_js': source.injectJs,
      'content_render_mode': source.contentRenderMode,
      'last_update_time': source.lastUpdateTime,
      'custom_order': source.customOrder,
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}

/// Inserts a single [RssArticle] directly into the test database.
Future<void> seedRssArticle(Database db, RssArticle article) async {
  await db.insert(
    RssRepository.rssArticleTable,
    {
      'origin': article.origin,
      'link': article.link,
      'sort': article.sort,
      'title': article.title,
      'order_num': article.order,
      'pub_date': article.pubDate,
      'description': article.description,
      'content': article.content,
      'image': article.image,
      'group_name': article.group,
      'read': article.read ? 1 : 0,
      'variable': article.variable,
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}

/// Inserts a single [RssStar] directly into the test database.
Future<void> seedRssStar(Database db, RssStar star) async {
  await db.insert(
    RssRepository.rssStarTable,
    {
      'origin': star.origin,
      'link': star.link,
      'sort': star.sort,
      'title': star.title,
      'star_time': star.starTime,
      'pub_date': star.pubDate,
      'description': star.description,
      'content': star.content,
      'image': star.image,
      'group_name': star.group,
      'variable': star.variable,
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}

/// Inserts a single read record directly into the test database.
Future<void> seedRssReadRecord(
  Database db, {
  required String record,
  required int readTime,
}) async {
  await db.insert(
    RssRepository.rssReadRecordTable,
    {'record': record, 'read_time': readTime},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}
