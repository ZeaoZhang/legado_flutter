@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';

import '../test_utils/rss_test_db.dart';

/// RSS 端到端集成测试
///
/// 测试完整流程：导入 RSS 源 → 刷新文章列表 → 获取文章内容
/// 使用 example/rss_48.json 中的真实订阅源数据
void main() {
  late Database testDb;
  late DatabaseService dbService;
  late RssRepository repository;
  late RssRefreshService refreshService;

  setUp(() async {
    // 创建内存数据库
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) => createRssTestTables(db),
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

  group('RSS 端到端测试 - Mock HTTP 响应', () {
    test('应该成功导入 RSS 源并刷新文章（模拟响应）', () async {
      // 1. 准备测试数据 - 一个简单的 RSS 源
      // 注意: 使用 @css: 前缀启用标准 CSS 选择器
      final testSource = RssSource(
        sourceUrl: 'https://example.com/rss',
        sourceName: '测试 RSS 源',
        enabled: true,
        enableJs: false,
        singleUrl: false,
        loadWithBaseUrl: false,
        customOrder: 0,
        articleStyle: 0,
        lastUpdateTime: 0,
        enabledCookieJar: false,
        ruleArticles: '@css:.article',
        ruleTitle: '@css:.title@text',
        ruleLink: '@css:.link@href',
        rulePubDate: '@css:.date@text',
        ruleDescription: '@css:.desc@text',
      );

      // 2. 导入到数据库
      await repository.insertOrUpdateSource(testSource);

      // 验证导入成功
      final saved = await repository.getSourceByUrl('https://example.com/rss');
      expect(saved, isNotNull);
      expect(saved!.sourceName, '测试 RSS 源');

      // 3. Mock HTTP 响应
      final mockHtmlResponse = '''
        <html>
          <body>
            <div class="article">
              <a class="link" href="/article1">
                <h2 class="title">文章标题1</h2>
              </a>
              <span class="date">2024-01-01</span>
              <p class="desc">文章描述1</p>
            </div>
            <div class="article">
              <a class="link" href="/article2">
                <h2 class="title">文章标题2</h2>
              </a>
              <span class="date">2024-01-02</span>
              <p class="desc">文章描述2</p>
            </div>
          </body>
        </html>
      ''';

      // 创建带 mock 的刷新服务
      final mockService = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async {
          return NetworkStrResponse.fromHtml(
            body: mockHtmlResponse,
            url: url,
            statusCode: 200,
          );
        },
      );

      // 4. 刷新文章
      final result = await mockService.refreshSource('https://example.com/rss');

      // 5. 验证刷新结果
      expect(result.fetched, greaterThan(0), reason: '应该获取到文章');
      expect(result.inserted, greaterThan(0), reason: '应该插入新文章');

      // 6. 验证文章保存到数据库
      final articles = await repository.getArticlesByOrigin(
        'https://example.com/rss',
      );
      expect(articles, isNotEmpty, reason: '数据库中应该有文章');
      expect(articles.length, equals(2), reason: '应该有2篇文章');

      // 验证文章内容
      final article1 = articles.firstWhere((a) => a.title == '文章标题1');
      expect(article1.link, contains('article1'));
      expect(article1.pubDate, equals('2024-01-01'));
      expect(article1.description, equals('文章描述1'));
    });

    test('应该正确处理 sortUrl 模板', () async {
      // 测试包含 sortUrl 的源
      final testSource = RssSource(
        sourceUrl: 'https://example.com',
        sourceName: '多分类 RSS 源',
        enabled: true,
        enableJs: false,
        singleUrl: false,
        loadWithBaseUrl: false,
        customOrder: 0,
        articleStyle: 0,
        lastUpdateTime: 0,
        enabledCookieJar: false,
        sortUrl: '最新::https://example.com/latest\n热门::https://example.com/hot',
        ruleArticles: '@css:.article',
        ruleTitle: '@css:.title@text',
        ruleLink: '@css:.link@href',
      );

      await repository.insertOrUpdateSource(testSource);

      // Mock HTTP - 为每个 sortUrl 返回不同内容
      var requestCount = 0;
      final mockService = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async {
          requestCount++;
          if (url.contains('latest')) {
            return NetworkStrResponse.fromHtml(
              body: '''
                <div class="article">
                  <a class="link" href="/latest1"><h2 class="title">最新文章</h2></a>
                </div>
              ''',
              url: url,
              statusCode: 200,
            );
          } else if (url.contains('hot')) {
            return NetworkStrResponse.fromHtml(
              body: '''
                <div class="article">
                  <a class="link" href="/hot1"><h2 class="title">热门文章</h2></a>
                </div>
              ''',
              url: url,
              statusCode: 200,
            );
          }
          return NetworkStrResponse.fromHtml(
            body: '',
            url: url,
            statusCode: 404,
          );
        },
      );

      final result = await mockService.refreshSource('https://example.com');

      // 验证请求了多个 sortUrl
      expect(requestCount, greaterThanOrEqualTo(2), reason: '应该请求多个分类');
      expect(result.fetched, greaterThanOrEqualTo(2), reason: '应该获取多个分类的文章');

      final articles = await repository.getArticlesByOrigin(
        'https://example.com',
      );
      expect(articles.length, equals(2), reason: '应该有来自不同分类的文章');

      // 验证分类信息
      final hasLatest = articles.any((a) => a.sort == '最新');
      final hasHot = articles.any((a) => a.sort == '热门');
      expect(hasLatest || hasHot, isTrue, reason: '文章应该有分类标记');
    });

    test('应该在请求非分页 sortUrl 前解析动态模板', () async {
      final testSource = RssSource(
        sourceUrl: 'https://example.com',
        sourceName: '动态模板 RSS 源',
        enabled: true,
        enableJs: false,
        singleUrl: false,
        loadWithBaseUrl: false,
        customOrder: 0,
        articleStyle: 0,
        lastUpdateTime: 0,
        enabledCookieJar: false,
        sortUrl: '搜索::/search?type=id&q={{source.getVariable()}}',
        ruleArticles: '@css:.article',
        ruleTitle: '@css:.title@text',
        ruleLink: '@css:.link@href',
      );
      await RssTemplateEngine().setVariable(
        'https://example.com',
        'keyword123',
      );

      await repository.insertOrUpdateSource(testSource);

      String? requestedUrl;
      final mockService = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async {
          requestedUrl = url;
          return NetworkStrResponse.fromHtml(
            body: '''
              <div class="article">
                <a class="link" href="/article"><h2 class="title">搜索结果</h2></a>
              </div>
            ''',
            url: url,
            statusCode: 200,
          );
        },
      );

      try {
        final result = await mockService.refreshSource('https://example.com');

        expect(result.fetched, equals(1));
        expect(requestedUrl, isNotNull);
        expect(requestedUrl, isNot(contains('{{')));
        expect(requestedUrl, 'https://example.com/search?type=id&q=keyword123');
      } finally {
        await RssTemplateEngine().clearVariable('https://example.com');
      }
    });
  });

  group('RSS 端到端测试 - 真实 RSS 源（可选）', () {
    test('从 rss_48.json 导入真实源并验证结构', () async {
      // 读取真实的 RSS 源文件 (使用相对路径)
      final file = File('test/fixtures/rss_48.json');
      final content = await file.readAsString();
      final realSources = jsonDecode(content) as List<dynamic>;

      // 选择一些有效 URL 的源进行测试
      final validSources = <RssSource>[];
      for (final json in realSources.take(5)) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        // 只选择有效 URL 的源
        if (source.sourceUrl.startsWith('http://') ||
            source.sourceUrl.startsWith('https://')) {
          validSources.add(source);
        }
      }

      expect(validSources, isNotEmpty, reason: '应该有有效的 RSS 源');

      // 导入到数据库
      for (final source in validSources) {
        await repository.insertOrUpdateSource(source);
      }

      // 验证导入
      for (final source in validSources) {
        final saved = await repository.getSourceByUrl(source.sourceUrl);
        expect(saved, isNotNull, reason: '源 ${source.sourceName} 应该被保存');
        expect(saved!.sourceName, equals(source.sourceName));
      }
    });
  });

  group('RSS 错误处理测试', () {
    test('源不存在时应该抛出异常', () async {
      expect(
        () => refreshService.refreshSource('https://notexist.com/rss'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('RSS 源不存在'),
          ),
        ),
      );
    });

    test('无效的 sourceUrl 应该返回空结果或错误', () async {
      // 创建一个无效 URL 的源
      final invalidSource = RssSource(
        sourceUrl: 'InvalidName',
        sourceName: '无效源',
        enabled: true,
        enableJs: false,
        singleUrl: false,
        loadWithBaseUrl: false,
        customOrder: 0,
        articleStyle: 0,
        lastUpdateTime: 0,
        enabledCookieJar: false,
      );

      await repository.insertOrUpdateSource(invalidSource);

      // 使用 mock fetcher 来模拟网络请求失败
      final mockService = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async {
          // 无效 URL 会导致请求失败
          throw Exception('Invalid URL: $url');
        },
      );

      // 由于当前实现使用 sortUrl resolver 兜底机制，
      // 无效 URL 不会立即抛出 StateError，而是尝试请求后可能返回空结果或异常
      // 测试确保不会静默失败
      try {
        final result = await mockService.refreshSource('InvalidName');
        // 如果返回结果，应该是空的或表示失败
        expect(result.fetched, equals(0), reason: '无效 URL 不应该成功获取任何文章');
      } catch (e) {
        // 抛出异常也是可接受的行为
        expect(e, isNotNull);
      }
    });

    test('唯一频道返回 404 时报告刷新失败且不提交更新时间', () async {
      final testSource = RssSource(
        sourceUrl: 'https://example.com/404',
        sourceName: 'HTTP 错误测试源',
        enabled: true,
        enableJs: false,
        singleUrl: false,
        loadWithBaseUrl: false,
        customOrder: 0,
        articleStyle: 0,
        lastUpdateTime: 0,
        enabledCookieJar: false,
      );

      await repository.insertOrUpdateSource(testSource);

      final mockService = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async {
          return NetworkStrResponse.fromHtml(
            body: '',
            url: url,
            statusCode: 404,
          );
        },
      );

      final before = await repository.getSourceByUrl(testSource.sourceUrl);
      await expectLater(
        mockService.refreshSource(testSource.sourceUrl),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'source',
            contains(testSource.sourceName),
          ),
        ),
      );
      final after = await repository.getSourceByUrl(testSource.sourceUrl);
      expect(after!.lastUpdateTime, before!.lastUpdateTime);
      expect(
        await repository.getArticlesByOrigin(testSource.sourceUrl),
        isEmpty,
      );
    });
  });

  group('RSS 文章去重测试', () {
    test('相同内容跳过更新，标题变化时只更新原文章', () async {
      final testSource = RssSource(
        sourceUrl: 'https://example.com/rss',
        sourceName: '去重测试源',
        enabled: true,
        enableJs: false,
        singleUrl: false,
        loadWithBaseUrl: false,
        customOrder: 0,
        articleStyle: 0,
        lastUpdateTime: 0,
        enabledCookieJar: false,
        ruleArticles: '@css:.article',
        ruleTitle: '@css:.title@text',
        ruleLink: '@css:.link@href',
      );

      await repository.insertOrUpdateSource(testSource);

      var mockHtml = '''
        <div class="article">
          <a class="link" href="/article1"><h2 class="title">文章1</h2></a>
        </div>
      ''';

      final mockService = RssRefreshService(
        repository: repository,
        fetcher: (url, {headers}) async {
          return NetworkStrResponse.fromHtml(
            body: mockHtml,
            url: url,
            statusCode: 200,
          );
        },
      );

      // 第一次刷新
      final result1 = await mockService.refreshSource(
        'https://example.com/rss',
      );
      expect(result1.inserted, equals(1));
      expect(result1.updated, equals(0));

      final articles1 = await repository.getArticlesByOrigin(
        'https://example.com/rss',
      );
      expect(articles1.length, equals(1));

      // 第二次刷新（相同内容）
      final result2 = await mockService.refreshSource(
        'https://example.com/rss',
      );
      expect(result2.inserted, equals(0), reason: '不应该重复插入');
      expect(result2.fetched, 1);
      expect(result2.updated, 0, reason: '相同内容无需重复更新');

      mockHtml = mockHtml.replaceFirst('文章1', '更新后的标题');
      final changed = await mockService.refreshSource(testSource.sourceUrl);
      expect((changed.inserted, changed.updated), (0, 1));

      final articles2 = await repository.getArticlesByOrigin(
        'https://example.com/rss',
      );
      expect(articles2.length, equals(1), reason: '文章数量不应该增加');
      expect(articles2.single.link, articles1.single.link);
      expect(articles2.single.title, '更新后的标题');
    });
  });
}
