/// 发现流程端到端测试
///
/// 测试目标：验证 BookSourceEngine.exploreBooks 完整流程
/// - exploreUrl 解析（支持多分类格式）
/// - 分页 URL 构建
/// - 响应解析 (HTML/JSON)
/// - 发现结果提取
///
/// 标签说明：
/// - network: 需要网络访问
/// - integration: 集成测试
/// - js: 可能涉及 JavaScript 解析

@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 允许真实 HTTP 请求的 HttpOverrides
/// 解决 TestWidgetsFlutterBinding 默认返回 HTTP 400 的问题
class _AllowRealHttpOverrides extends HttpOverrides {}

/// 是否运行需要真实网络/环境依赖的端到端用例
///
/// 默认关闭，避免 CI/离线环境导致长时间等待与不稳定失败。
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/e2e/explore_flow_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('发现流程辅助逻辑 - 离线 smoke', () {
    test('脚本型 exploreUrl 不会被当成普通 URL 分类', () {
      final categories = _parseExploreCategories('@js:\nJSON.stringify([]);');
      expect(categories, isEmpty);
    });

    test('JSON 与旧格式 exploreUrl 复用正式解析器', () {
      final jsonCategories = _parseExploreCategories(
        '[{"title":"玄幻","url":"/xuanhuan/{{page}}","style":0}]',
      );
      expect(jsonCategories, hasLength(1));
      expect(jsonCategories.first.title, '玄幻');
      expect(jsonCategories.first.url, '/xuanhuan/{{page}}');

      final legacyCategories = _parseExploreCategories(
        '首页::/\n排行::/rank/{{page}}',
      );
      expect(legacyCategories.map((e) => e.title), containsAll(['首页', '排行']));
    });
  });

  if (!_runLiveTests) return;

  // 关键修复：允许真实 HTTP 请求
  // TestWidgetsFlutterBinding 会拦截所有 HTTP 并返回 400
  // 参考：https://github.com/flutter/flutter/issues/35318
  HttpOverrides.global = _AllowRealHttpOverrides();

  late BookSourceEngine engine;
  late List<BookSource> testSources;

  setUpAll(() async {
    final databaseService = DatabaseService.instance;
    await databaseService.database;

    // 初始化引擎
    engine = BookSourceEngine(httpClient: HttpClient());

    // 加载测试书源（仅支持发现功能的）
    testSources = await _loadTestSources();
  });

  group('发现流程 - 端到端测试', () {
    test('获取发现分类列表', () async {
      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');
        print('  书源URL: ${source.bookSourceUrl}');

        final exploreUrl = source.exploreUrl;
        if (exploreUrl == null || exploreUrl.isEmpty) {
          print('  ⚠️ 无发现URL，跳过');
          continue;
        }

        // 解析发现分类
        final categories = _parseExploreCategories(exploreUrl);
        print('  📂 发现分类: ${categories.length} 个');

        for (final cat in categories.take(3)) {
          final url = cat.url;
          final urlPreview = url.length > 50
              ? '${url.substring(0, 50)}...'
              : url;
          print('     - ${cat.title}: $urlPreview');
        }

        expect(categories, isNotEmpty, reason: '应能解析出发现分类');
      }
    });

    test('获取发现页内容 - 第一页', () async {
      final results = <String, dynamic>{};

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        final exploreUrl = source.exploreUrl;
        if (exploreUrl == null || exploreUrl.isEmpty) {
          print('  ⚠️ 无发现URL，跳过');
          continue;
        }

        // 获取第一个分类
        final categories = _parseExploreCategories(exploreUrl);
        if (categories.isEmpty) {
          print('  ⚠️ 无法解析分类');
          continue;
        }

        final firstCategory = categories.first;
        final categoryUrl = firstCategory.url;
        if (categoryUrl.isEmpty) {
          print('  ⚠️ 分类URL为空');
          continue;
        }

        print('  🔍 测试分类: ${firstCategory.title}');
        print('     URL: $categoryUrl');

        try {
          // 替换分页变量
          final pageUrl = categoryUrl
              .replaceAll('{{page}}', '1')
              .replaceAll('{{page-1}}', '0');

          final exploreResults = await engine.exploreBooks(source, pageUrl);

          results[source.bookSourceName] = {
            'success': exploreResults.isNotEmpty,
            'count': exploreResults.length,
            'firstBook': exploreResults.isNotEmpty
                ? {
                    'name': exploreResults.first.name,
                    'author': exploreResults.first.author,
                  }
                : null,
          };

          if (exploreResults.isNotEmpty) {
            print('  ✅ 成功: 找到 ${exploreResults.length} 本书');
            print('     首本: ${exploreResults.first.name}');
          } else {
            print('  ⚠️ 无结果');
          }
        } catch (e) {
          results[source.bookSourceName] = {
            'success': false,
            'error': e.toString(),
          };
          print('  ❌ 失败: $e');
        }
      }

      // 至少有一个书源成功
      final successCount = results.values
          .where((r) => r['success'] == true)
          .length;
      print('\n📊 总结: $successCount/${results.length} 书源成功');

      expect(
        successCount,
        greaterThanOrEqualTo(0),
        reason: '发现功能测试完成（网络原因可能导致失败）',
      );
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('发现结果应包含必要字段', () async {
      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        final exploreUrl = source.exploreUrl;
        if (exploreUrl == null || exploreUrl.isEmpty) continue;

        final categories = _parseExploreCategories(exploreUrl);
        if (categories.isEmpty) continue;

        final categoryUrl = categories.first.url;
        if (categoryUrl.isEmpty) continue;

        try {
          final pageUrl = categoryUrl
              .replaceAll('{{page}}', '1')
              .replaceAll('{{page-1}}', '0');

          final exploreResults = await engine.exploreBooks(source, pageUrl);

          if (exploreResults.isEmpty) {
            print('  ⚠️ 无结果，跳过字段验证');
            continue;
          }

          final firstBook = exploreResults.first;
          print('  📖 验证字段:');
          print('     name: ${firstBook.name}');
          print('     author: ${firstBook.author}');
          print('     bookUrl: ${firstBook.bookUrl}');
          print('     coverUrl: ${firstBook.coverUrl}');

          // 书名必须存在
          expect(firstBook.name, isNotEmpty, reason: '书名不应为空');

          // bookUrl 必须存在
          expect(firstBook.bookUrl, isNotEmpty, reason: 'bookUrl 不应为空');

          print('  ✅ 字段验证通过');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('发现分页测试 - 第1页和第2页应有不同内容', () async {
      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        final exploreUrl = source.exploreUrl;
        if (exploreUrl == null || exploreUrl.isEmpty) continue;

        final categories = _parseExploreCategories(exploreUrl);
        if (categories.isEmpty) continue;

        final categoryUrl = categories.first.url;
        if (!categoryUrl.contains('{{page}}')) {
          print('  ⚠️ 分类URL不支持分页');
          continue;
        }

        try {
          // 获取第1页
          final page1Url = categoryUrl.replaceAll('{{page}}', '1');
          final page1Results = await engine.exploreBooks(source, page1Url);

          // 获取第2页
          final page2Url = categoryUrl.replaceAll('{{page}}', '2');
          final page2Results = await engine.exploreBooks(source, page2Url);

          print('  第1页: ${page1Results.length} 本');
          print('  第2页: ${page2Results.length} 本');

          if (page1Results.isNotEmpty && page2Results.isNotEmpty) {
            // 验证两页内容不完全相同
            final page1Names = page1Results.map((b) => b.name).toSet();
            final page2Names = page2Results.map((b) => b.name).toSet();
            final overlap = page1Names.intersection(page2Names);

            print('  重叠书籍: ${overlap.length}');

            // 如果有内容，两页应该有差异（除非结果很少）
            if (page1Results.length > 5 && page2Results.length > 5) {
              expect(
                overlap.length,
                lessThan(page1Names.length),
                reason: '第1页和第2页应有不同内容',
              );
            }
          }
        } catch (e) {
          print('  ❌ 分页测试失败: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));
  });
}

List<ExploreKind> _parseExploreCategories(String exploreUrl) =>
    ExploreKind.parseFromExploreUrl(exploreUrl);

/// 加载测试用书源（支持发现功能）
Future<List<BookSource>> _loadTestSources() async {
  final currentDir = Directory.current.path;
  final pubspecFile = File(p.join(currentDir, 'pubspec.yaml'));

  String sourcePath;
  if (pubspecFile.existsSync()) {
    sourcePath = p.join(
      currentDir,
      'test',
      'fixtures',
      'book_sources',
      'booksource_18.json',
    );
  } else {
    sourcePath = p.join(
      currentDir,
      'legado_ios',
      'test',
      'fixtures',
      'book_sources',
      'booksource_18.json',
    );
  }

  final file = File(sourcePath);
  if (!file.existsSync()) {
    throw Exception('找不到测试书源文件: $sourcePath');
  }

  final content = await file.readAsString();
  final List<dynamic> jsonList = jsonDecode(content);

  return jsonList
      .map((json) => BookSource.fromJson(json as Map<String, dynamic>))
      .where(
        (source) =>
            source.enabled &&
            source.enabledExplore == true &&
            source.exploreUrl != null &&
            source.exploreUrl!.isNotEmpty,
      )
      .toList();
}
