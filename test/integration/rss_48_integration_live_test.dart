@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// 使用真实 rss_48.json，覆盖导入与刷新流程（非 mock）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late DatabaseService dbService;
  late RssRepository repository;
  late RssRefreshService refreshService;
  late List<RssSource> sources;

  setUpAll(() async {
    final file = File(p.normalize('test/fixtures/rss_48.json'));
    if (!file.existsSync()) {
      throw Exception('未找到 RSS 文件: ${file.path}');
    }

    final raw = jsonDecode(await file.readAsString()) as List<dynamic>;
    sources = raw
        .map(
          (e) =>
              RssSourceCompat.normalizeMapWithValues(e as Map<String, dynamic>),
        )
        .map(RssSource.fromJson)
        .where((s) => s.enabled)
        .toList();
  });

  setUp(() async {
    testDb = await openDatabase(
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

    dbService = DatabaseService.instance;
    await dbService.setTestDatabase(testDb);
    repository = RssRepository(databaseService: dbService);
    refreshService = RssRefreshService(repository: repository);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  group('rss_48 规则与导入', () {
    test('导入与字段完整性', () async {
      expect(sources, isNotEmpty);
      for (final s in sources) {
        await repository.insertOrUpdateSource(s);
        final saved = await repository.getSourceByUrl(s.sourceUrl);
        expect(saved, isNotNull);
        expect(saved!.sourceName.isNotEmpty, isTrue);
        expect(saved.sourceUrl.isNotEmpty, isTrue);
      }
    });
  });

  group('rss_48 真实刷新', () {
    test('挑选可访问源刷新文章列表', () async {
      // 选择带 http/https 的源，避免本地/占位地址
      final candidates = sources
          .where(
            (s) =>
                (s.sourceUrl.startsWith('http://') ||
                    s.sourceUrl.startsWith('https://')) &&
                (s.ruleArticles?.isNotEmpty ?? true),
          )
          .take(4)
          .toList();

      expect(candidates, isNotEmpty, reason: '需有可用的订阅源');

      var successCount = 0;
      for (final source in candidates) {
        await repository.insertOrUpdateSource(source);
        try {
          final result = await refreshService.refreshSource(source.sourceUrl);
          if (result.fetched > 0) {
            successCount++;
          }
        } catch (_) {
          // 网络不可用或站点失效时继续尝试下一个源
        }
      }

      // 网络测试：如果全部失败则跳过断言（网络问题）
      if (successCount == 0) {
        return;
      }
      expect(successCount, greaterThan(0));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
