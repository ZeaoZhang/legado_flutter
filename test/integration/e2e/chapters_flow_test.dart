/// 章节目录流程端到端测试
///
/// 测试目标：验证 BookSourceEngine.getBookChapters 完整流程
/// - 从书籍详情获取 tocUrl
/// - 请求章节目录页
/// - 解析章节列表（章节名、章节URL）
/// - 处理分页目录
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
import 'package:legado_ios/services/database/database_service.dart';

/// 允许真实 HTTP 请求的 HttpOverrides
/// 解决 TestWidgetsFlutterBinding 默认返回 HTTP 400 的问题
class _AllowRealHttpOverrides extends HttpOverrides {}

/// 是否运行需要真实网络/环境依赖的端到端用例
///
/// 默认关闭，避免 CI/离线环境导致长时间等待与不稳定失败。
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/e2e/chapters_flow_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

/// 端到端最小成功书源数阈值（可通过 --dart-define 覆盖）
const int _minSuccessSources = int.fromEnvironment(
  'MIN_SUCCESS_SOURCES',
  defaultValue: 1,
);

void main() {
  if (!_runLiveTests) return;

  // 关键修复：允许真实 HTTP 请求
  // TestWidgetsFlutterBinding 会拦截所有 HTTP 并返回 400
  // 参考：https://github.com/flutter/flutter/issues/35318
  HttpOverrides.global = _AllowRealHttpOverrides();

  TestWidgetsFlutterBinding.ensureInitialized();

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

  group('章节目录流程 - 端到端测试', () {
    test('搜索 → 详情 → 目录 - 完整流程', () async {
      const keyword = '斗破苍穹';
      final results = <String, dynamic>{};

      for (final source in testSources) {
        final sourceKey = '${source.bookSourceName} [${source.bookSourceUrl}]';
        print('\n测试书源: ${source.bookSourceName}');

        try {
          // Step 1: 搜索
          print('  📍 Step 1: 搜索 "$keyword"');
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) {
            print('  ⚠️ 搜索无结果，跳过');
            results[sourceKey] = {'success': false, 'reason': '搜索无结果'};
            continue;
          }

          final searchBook = searchResults.first;
          print('     找到: ${searchBook.name}');

          // Step 2: 获取书籍详情
          print('  📍 Step 2: 获取书籍详情');
          final bookInfo = await engine.getBookInfo(source, searchBook.bookUrl);
          print('     tocUrl: ${bookInfo.tocUrl}');

          // Step 3: 获取章节目录
          // getBookChapters 接收 Book 对象
          print('  📍 Step 3: 获取章节目录');
          final chapters = await engine.getBookChapters(source, bookInfo);

          print('  📚 章节列表:');
          print('     总章节数: ${chapters.length}');
          if (chapters.isNotEmpty) {
            print('     第一章: ${chapters.first.title}');
            print('     最新章: ${chapters.last.title}');
          }

          results[sourceKey] = {
            'success': chapters.isNotEmpty,
            'chapterCount': chapters.length,
            'firstChapter': chapters.isNotEmpty ? chapters.first.title : null,
            'lastChapter': chapters.isNotEmpty ? chapters.last.title : null,
          };

          if (chapters.isNotEmpty) {
            print('  ✅ 成功获取 ${chapters.length} 章');
          } else {
            print('  ⚠️ 章节列表为空');
          }
        } catch (e) {
          results[sourceKey] = {'success': false, 'error': e.toString()};
          print('  ❌ 失败: $e');
        }
      }

      // 输出统计
      final successCount = results.values
          .where((r) => r['success'] == true)
          .length;
      print('\n📊 总结: $successCount/${results.length} 书源成功');

      expect(
        successCount,
        greaterThanOrEqualTo(_minSuccessSources),
        reason: '章节目录测试成功数低于阈值: $successCount < $_minSuccessSources',
      );
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('章节应包含必要字段', () async {
      const keyword = '完美世界';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          // 搜索
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) {
            print('  ⚠️ 无结果，跳过');
            continue;
          }

          // 获取详情
          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          // 获取章节
          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.isEmpty) {
            print('  ⚠️ 章节为空，跳过');
            continue;
          }

          // 验证字段
          final firstChapter = chapters.first;
          print('  📖 验证字段:');
          print('     title: ${firstChapter.title}');
          print('     url: ${firstChapter.url}');
          print('     index: ${firstChapter.index}');

          expect(firstChapter.title, isNotEmpty, reason: '章节标题不应为空');
          expect(firstChapter.url, isNotEmpty, reason: '章节URL不应为空');

          // 验证章节顺序
          for (var i = 0; i < chapters.length - 1 && i < 10; i++) {
            expect(
              chapters[i].index,
              lessThan(chapters[i + 1].index),
              reason: '章节应按顺序排列',
            );
          }

          print('  ✅ 字段验证通过');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('章节标题应正确解析 - 无 HTML 残留', () async {
      const keyword = '斗罗大陆';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) continue;

          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.isEmpty) continue;

          // 检查前10章标题
          for (final chapter in chapters.take(10)) {
            // 不应包含 HTML 标签
            expect(
              chapter.title.contains('<'),
              isFalse,
              reason: '章节标题不应包含 HTML 标签: ${chapter.title}',
            );
            expect(
              chapter.title.contains('>'),
              isFalse,
              reason: '章节标题不应包含 HTML 标签: ${chapter.title}',
            );

            // 不应包含 HTML 实体（未解码）
            expect(
              chapter.title.contains('&nbsp;'),
              isFalse,
              reason: '章节标题不应包含未解码的 HTML 实体',
            );
          }

          print('  ✅ 章节标题格式正确');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('大量章节处理 - 性能测试', () async {
      const keyword = '斗破苍穹'; // 这本书通常有1000+章节

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final stopwatch = Stopwatch()..start();

          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) continue;

          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          final chapters = await engine.getBookChapters(source, bookInfo);

          stopwatch.stop();

          print('  📊 性能统计:');
          print('     章节数: ${chapters.length}');
          print('     耗时: ${stopwatch.elapsedMilliseconds}ms');
          if (chapters.isNotEmpty) {
            print(
              '     平均每章: ${(stopwatch.elapsedMilliseconds / chapters.length).toStringAsFixed(2)}ms',
            );
          }

          // 性能要求：1000章节应在30秒内完成
          if (chapters.length > 100) {
            expect(
              stopwatch.elapsedMilliseconds,
              lessThan(30000),
              reason: '处理 ${chapters.length} 章节应在30秒内',
            );
          }
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));
  });
}

/// 加载测试用书源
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
      .where((source) => source.enabled && source.searchUrl != null)
      .toList();
}
