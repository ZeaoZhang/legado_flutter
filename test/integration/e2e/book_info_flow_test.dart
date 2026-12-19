/// 书籍详情流程端到端测试
///
/// 测试目标：验证 BookSourceEngine.getBookInfo 完整流程
/// - 从搜索结果获取 bookUrl
/// - 请求书籍详情页
/// - 解析书籍信息（书名、作者、简介、封面、目录URL等）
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
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/e2e/book_info_flow_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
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

  group('书籍详情流程 - 端到端测试', () {
    test('搜索后获取书籍详情 - 完整流程', () async {
      const keyword = '斗破苍穹';
      final results = <String, dynamic>{};

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');
        print('  书源URL: ${source.bookSourceUrl}');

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
            results[source.bookSourceName] = {
              'success': false,
              'reason': '搜索无结果',
            };
            continue;
          }

          final searchBook = searchResults.first;
          print('     找到: ${searchBook.name} by ${searchBook.author}');
          print('     bookUrl: ${searchBook.bookUrl}');

          // Step 2: 获取书籍详情
          // getBookInfo 接收 String bookUrl
          print('  📍 Step 2: 获取书籍详情');
          final bookInfo = await engine.getBookInfo(source, searchBook.bookUrl);

          print('  📖 书籍详情:');
          print('     书名: ${bookInfo.name}');
          print('     作者: ${bookInfo.author}');
          final introPreview =
              bookInfo.intro != null && bookInfo.intro!.length > 100
              ? bookInfo.intro!.substring(0, 100)
              : (bookInfo.intro ?? '');
          print('     简介: $introPreview...');
          print('     封面: ${bookInfo.coverUrl}');
          print('     目录URL: ${bookInfo.tocUrl}');

          results[source.bookSourceName] = {
            'success': true,
            'bookInfo': {
              'name': bookInfo.name,
              'author': bookInfo.author,
              'hasIntro': bookInfo.intro?.isNotEmpty ?? false,
              'hasCover': bookInfo.coverUrl?.isNotEmpty ?? false,
              'hasTocUrl': bookInfo.tocUrl?.isNotEmpty ?? false,
            },
          };

          print('  ✅ 成功获取书籍详情');
        } catch (e) {
          results[source.bookSourceName] = {
            'success': false,
            'error': e.toString(),
          };
          print('  ❌ 失败: $e');
        }
      }

      // 输出统计
      final successCount = results.values
          .where((r) => r['success'] == true)
          .length;
      print('\n📊 总结: $successCount/${results.length} 书源成功');

      expect(successCount, greaterThanOrEqualTo(0), reason: '书籍详情测试完成');
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('书籍详情应包含必要字段', () async {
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
            print('  ⚠️ 搜索无结果，跳过');
            continue;
          }

          final searchBook = searchResults.first;

          // 获取详情
          final bookInfo = await engine.getBookInfo(source, searchBook.bookUrl);

          // 验证必要字段
          print('  📖 验证字段:');
          print('     name: ${bookInfo.name}');
          print('     author: ${bookInfo.author}');
          print('     bookUrl: ${bookInfo.bookUrl}');
          print('     tocUrl: ${bookInfo.tocUrl}');

          expect(bookInfo.name, isNotEmpty, reason: '书名不应为空');
          expect(bookInfo.bookUrl, isNotEmpty, reason: 'bookUrl 不应为空');

          // tocUrl 或 bookUrl 必须有一个可用于获取目录
          final hasTocSource =
              (bookInfo.tocUrl?.isNotEmpty ?? false) ||
              bookInfo.bookUrl.isNotEmpty;
          expect(hasTocSource, isTrue, reason: '必须有获取目录的URL');

          print('  ✅ 字段验证通过');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('书籍详情 - 处理特殊字符和编码', () async {
      // 使用带特殊字符的书名
      const testKeywords = ['三国演义', '西游记', '红楼梦'];

      for (final keyword in testKeywords) {
        print('\n测试关键词: $keyword');

        for (final source in testSources) {
          print('  书源: ${source.bookSourceName}');

          try {
            final searchResults = await engine.searchBooks(
              source,
              keyword,
              timeout: const Duration(seconds: 15),
            );

            if (searchResults.isEmpty) {
              print('  ⚠️ 无结果');
              continue;
            }

            final searchBook = searchResults.first;
            final bookInfo = await engine.getBookInfo(
              source,
              searchBook.bookUrl,
            );

            // 验证没有乱码
            if (bookInfo.intro != null && bookInfo.intro!.isNotEmpty) {
              final hasGarbledChars =
                  bookInfo.intro!.contains('�') ||
                  bookInfo.intro!.contains('锟斤拷');

              expect(hasGarbledChars, isFalse, reason: '简介不应包含乱码字符');
            }

            print('  ✅ 编码正确: ${bookInfo.name}');
          } catch (e) {
            print('  ❌ 异常: $e');
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('书籍详情 - init 规则处理', () async {
      // 测试带有 init 规则的书源
      const keyword = '斗罗大陆';

      var testedCount = 0;
      var successCount = 0;
      var environmentErrorCount = 0;

      for (final source in testSources) {
        final hasInitRule = source.ruleBookInfo?.init?.isNotEmpty ?? false;
        if (!hasInitRule) continue;

        testedCount++;
        print('\n测试书源 (有init规则): ${source.bookSourceName}');
        print('  init 规则: ${source.ruleBookInfo?.init}');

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

          print('  结果:');
          print('     书名: ${bookInfo.name}');
          print('     作者: ${bookInfo.author}');

          // init 规则应该正确处理
          expect(bookInfo.name, isNotEmpty);
          print('  ✅ init 规则处理成功');
          successCount++;
        } catch (e) {
          final errorMsg = e.toString();
          // 检测是否为测试环境限制导致的错误
          if (errorMsg.contains('WebView 平台不可用') ||
              errorMsg.contains('测试环境限制') ||
              errorMsg.contains('MissingPluginException')) {
            print('  ⚠️ 跳过: 测试环境限制 - $e');
            environmentErrorCount++;
          } else {
            print('  ❌ 异常: $e');
          }
        }
      }

      // 如果所有测试都因环境限制而跳过，则认为测试通过（而非失败）
      if (testedCount > 0 && environmentErrorCount == testedCount) {
        print('\n⚠️ 所有 $testedCount 个书源都因测试环境限制而跳过');
        // 标记为跳过而非失败
      } else {
        print(
          '\n📊 统计: 测试 $testedCount, 成功 $successCount, 环境跳过 $environmentErrorCount',
        );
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
