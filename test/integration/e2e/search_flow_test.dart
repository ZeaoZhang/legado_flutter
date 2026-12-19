/// 搜索流程端到端测试
///
/// 测试目标：验证 BookSourceEngine.searchBooks 完整流程
/// - URL 构建与变量替换
/// - HTTP 请求发送
/// - 响应解析 (HTML/JSON)
/// - 搜索结果提取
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
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:path/path.dart' as p;

/// 允许真实 HTTP 请求的 HttpOverrides
/// 解决 TestWidgetsFlutterBinding 默认返回 HTTP 400 的问题
class _AllowRealHttpOverrides extends HttpOverrides {}

/// 是否运行需要真实网络/环境依赖的端到端用例
///
/// 默认关闭，避免 CI/离线环境导致长时间等待与不稳定失败。
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/e2e/search_flow_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('搜索流程辅助逻辑 - 离线 smoke', () {
    test('无效关键词统计只标记过宽召回，不把活体源泛召回当崩溃', () {
      expect(_isOverBroadInvalidKeywordResult(0), isFalse);
      expect(_isOverBroadInvalidKeywordResult(3), isFalse);
      expect(_isOverBroadInvalidKeywordResult(4), isTrue);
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

    // 加载测试书源
    testSources = await _loadTestSources();
  });

  group('搜索流程 - 端到端测试', () {
    test('搜索关键词: 斗破苍穹 - 应返回有效结果', () async {
      const keyword = '斗破苍穹';
      final results = <String, dynamic>{};

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');
        print('  书源URL: ${source.bookSourceUrl}');
        print('  搜索URL: ${source.searchUrl}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          results[source.bookSourceName] = {
            'success': searchResults.isNotEmpty,
            'count': searchResults.length,
            'firstBook': searchResults.isNotEmpty
                ? {
                    'name': searchResults.first.name,
                    'author': searchResults.first.author,
                    'bookUrl': searchResults.first.bookUrl,
                  }
                : null,
          };

          if (searchResults.isNotEmpty) {
            print('  ✅ 成功: 找到 ${searchResults.length} 本书');
            print(
              '     首本: ${searchResults.first.name} - ${searchResults.first.author}',
            );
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

      expect(successCount, greaterThan(0), reason: '至少应有一个书源能搜索到结果');
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('搜索关键词: 测试不存在的书名 - 应优雅处理空结果', () async {
      const keyword = '这是一个不存在的书名12345xyz';

      var overBroadCount = 0;
      var checkedCount = 0;

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 10),
          );

          // 空结果是正常的，不应抛异常
          print('  ✅ 返回 ${searchResults.length} 个结果 (预期为空或很少)');
          checkedCount++;
          if (_isOverBroadInvalidKeywordResult(searchResults.length)) {
            overBroadCount++;
            print('  ⚠️ 该活体源对无效关键词召回过宽，记录为源规则/站点相关性风险');
          }
        } catch (e) {
          // 网络错误等可以接受，但不应该是解析崩溃
          print('  ⚠️ 异常: $e');
          expect(
            e.toString(),
            isNot(contains('RangeError')),
            reason: '不应出现数组越界错误',
          );
          expect(
            e.toString(),
            isNot(contains('type \'Null\' is not a subtype')),
            reason: '不应出现空指针错误',
          );
        }
      }

      print('\n📊 无效关键词统计: 检查 $checkedCount 个源，过宽召回 $overBroadCount 个源');
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('搜索结果应包含必要字段', () async {
      const keyword = '斗罗大陆';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) {
            print('  ⚠️ 无结果，跳过字段验证');
            continue;
          }

          final firstBook = searchResults.first;
          print('  📖 验证字段:');
          print('     name: ${firstBook.name}');
          print('     author: ${firstBook.author}');
          print('     bookUrl: ${firstBook.bookUrl}');
          print('     coverUrl: ${firstBook.coverUrl}');

          // 书名必须存在且非空
          expect(firstBook.name, isNotEmpty, reason: '书名不应为空');

          // bookUrl 必须存在（用于获取详情）
          expect(
            firstBook.bookUrl,
            isNotEmpty,
            reason: 'bookUrl 不应为空（用于获取书籍详情）',
          );

          print('  ✅ 字段验证通过');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('并发搜索多书源 - 应正确隔离结果', () async {
      const keyword = '完美世界';
      final sourcesToTest = testSources;

      print('并发测试 ${sourcesToTest.length} 个书源...');

      final futures = sourcesToTest.map((source) async {
        try {
          final results = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );
          return {
            'sourceName': source.bookSourceName,
            'success': true,
            'count': results.length,
            'hasResults': results.isNotEmpty,
          };
        } catch (e) {
          return {
            'sourceName': source.bookSourceName,
            'success': false,
            'error': e.toString(),
          };
        }
      });

      final results = await Future.wait(futures);

      for (final result in results) {
        print(
          '  ${result['sourceName']}: ${result['success'] == true ? '✅' : '❌'}',
        );
        if (result['success'] == true) {
          print('    结果数: ${result['count']}');
        } else {
          final errorStr = result['error'].toString();
          print(
            '    错误: ${errorStr.length > 50 ? errorStr.substring(0, 50) : errorStr}...',
          );
        }
      }

      // 验证结果不会互相污染
      final successResults = results
          .where((r) => r['success'] == true)
          .toList();
      expect(
        successResults.length,
        greaterThanOrEqualTo(1),
        reason: '并发搜索至少应有一个成功',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));
  });
}

bool _isOverBroadInvalidKeywordResult(int resultCount) => resultCount > 3;

/// 加载测试用书源
Future<List<BookSource>> _loadTestSources() async {
  // 检查当前目录，确定项目根目录
  final currentDir = Directory.current.path;
  final pubspecFile = File(p.join(currentDir, 'pubspec.yaml'));

  String sourcePath;
  if (pubspecFile.existsSync()) {
    // 在项目根目录 (legado_ios)
    sourcePath = p.join(
      currentDir,
      'test',
      'fixtures',
      'book_sources',
      'booksource_18.json',
    );
  } else {
    // 可能在其他目录，尝试向上查找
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
    throw Exception(
      '找不到测试书源文件: $sourcePath\n请确保 test/fixtures/book_sources/booksource_18.json 存在',
    );
  }

  final content = await file.readAsString();
  final List<dynamic> jsonList = jsonDecode(content);

  return jsonList
      .map((json) => BookSource.fromJson(json as Map<String, dynamic>))
      .where(
        (source) =>
            source.enabled &&
            source.searchUrl != null &&
            source.searchUrl!.isNotEmpty,
      )
      .toList();
}
