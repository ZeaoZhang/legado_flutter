@Tags(['network', 'integration'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:sqflite/sqflite.dart';

class _AllowRealHttpOverrides extends HttpOverrides {}

const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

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
  if (!_runLiveTests) return;

  HttpOverrides.global = _AllowRealHttpOverrides();
  TestWidgetsFlutterBinding.ensureInitialized();

  test('森林资源 refreshSource 后能写入文章', () async {
    final testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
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
      },
    );

    final dbService = DatabaseService.instance;
    await dbService.setTestDatabase(testDb);

    final sourceFile = File('test/fixtures/rss_48.json');
    final sourceJson =
        jsonDecode(await sourceFile.readAsString()) as List<dynamic>;
    final forestSourceMap = sourceJson.cast<Map<String, dynamic>>().firstWhere(
      (item) => item['sourceName'] == '森林资源',
    );
    final source = RssSource.fromJson(_normalizeSourceJson(forestSourceMap))
        .copyWith(
          sortUrl:
              '精品推荐::https://slapibf.com/api.php/provide/vod/?ac=detail&pg={{page}}&t=20',
        );

    final repository = RssRepository(databaseService: dbService);
    await repository.insertOrUpdateSource(source);
    await repository.deleteArticlesByOrigin(source.sourceUrl);

    final refreshService = RssRefreshService(repository: repository);
    try {
      final result = await refreshService.refreshSource(
        source.sourceUrl,
        force: true,
      );

      final articles = await repository.getArticlesByOrigin(
        source.sourceUrl,
        limit: 5,
      );

      expect(result.fetched, greaterThan(0));
      expect(articles, isNotEmpty);
    } finally {
      await testDb.close();
      dbService.clearTestDatabase();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
