/// 简单HTTP请求测试
///
/// 使用不需要 WebView 的书源验证 HTTP 请求修复
///
/// 标签说明：
/// - network: 需要网络访问
/// - integration: 集成测试

@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';

/// 允许真实 HTTP 请求的 HttpOverrides
/// 解决 TestWidgetsFlutterBinding 默认返回 HTTP 400 的问题
class _AllowRealHttpOverrides extends HttpOverrides {}

/// 是否运行需要真实网络的集成用例
///
/// 默认关闭，避免 CI/离线环境导致不稳定失败。
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/e2e/simple_http_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

void main() {
  if (!_runLiveTests) return;

  // 关键修复：允许真实 HTTP 请求
  // TestWidgetsFlutterBinding 会拦截所有 HTTP 并返回 400
  // 必须设置 HttpOverrides.global 来绕过
  HttpOverrides.global = _AllowRealHttpOverrides();

  TestWidgetsFlutterBinding.ensureInitialized();

  late BookSourceEngine engine;
  late List<BookSource> testSources;

  setUpAll(() async {
    engine = BookSourceEngine();

    testSources = await _loadSimpleHttpSources();
    print('\n加载了 ${testSources.length} 个简单HTTP书源');
  });

  group('简单HTTP请求测试', () {
    test('GET 请求书源 - 验证基础功能', () async {
      const keyword = '斗破苍穹';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');
        print('  URL: ${source.bookSourceUrl}');
        print('  搜索URL: ${source.searchUrl}');

        try {
          final results = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 30),
          );

          print('  ✅ 成功: ${results.length} 本书');

          if (results.isNotEmpty) {
            final first = results.first;
            print('    第一本: ${first.name}');
            print('    作者: ${first.author}');
            print('    URL: ${first.bookUrl}');
          }

          expect(results, isNotEmpty, reason: '应该返回搜索结果');

          // 至少有一个书源成功就通过
          if (results.isNotEmpty) {
            return;
          }
        } catch (e) {
          print('  ❌ 失败: $e');
        }
      }

      fail('所有 ${testSources.length} 个简单HTTP书源都失败了');
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}

/// 加载简单的HTTP书源（排除需要 WebView 和 JS 的）
Future<List<BookSource>> _loadSimpleHttpSources() async {
  final currentDir = Directory.current.path;
  final pubspecFile = File(p.join(currentDir, 'pubspec.yaml'));

  String sourcePath;
  if (pubspecFile.existsSync()) {
    sourcePath = p.join(
      currentDir,
      'test',
      'fixtures',
      'book_sources',
      'booksource_249.json',
    );
  } else {
    sourcePath = p.join(
      currentDir,
      'legado_ios',
      'test',
      'fixtures',
      'book_sources',
      'booksource_249.json',
    );
  }

  final file = File(sourcePath);
  if (!file.existsSync()) {
    throw Exception('找不到书源文件: $sourcePath');
  }

  final content = await file.readAsString();
  final List<dynamic> jsonList = jsonDecode(content);

  return jsonList
      .map((json) => BookSource.fromJson(json as Map<String, dynamic>))
      .where((source) {
        // 过滤条件：
        // 1. 已启用
        // 2. 有搜索URL
        // 3. 不需要 WebView
        // 4. 不包含复杂 JS
        final searchUrl = source.searchUrl ?? '';
        return source.enabled &&
            searchUrl.isNotEmpty &&
            !searchUrl.contains('webView') &&
            !searchUrl.contains('<js>') &&
            !searchUrl.contains('@js:');
      })
      .take(10) // 只取前10个
      .toList();
}
