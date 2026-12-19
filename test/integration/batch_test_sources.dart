// test/integration/batch_test_sources.dart
// 批量测试工具 - 用于 Task 2.1: 100书源真实测试

@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';
import 'package:path/path.dart' as p;

/// 测试结果数据类
class TestResult {
  final String sourceName;
  final String sourceUrl;
  final bool success;
  final String? failureReason;
  final String? failureCategory;
  final int responseTimeMs;
  final String? detailedError;
  final DateTime testedAt;

  TestResult({
    required this.sourceName,
    required this.sourceUrl,
    required this.success,
    this.failureReason,
    this.failureCategory,
    required this.responseTimeMs,
    this.detailedError,
    DateTime? testedAt,
  }) : testedAt = testedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'sourceName': sourceName,
    'sourceUrl': sourceUrl,
    'success': success,
    'failureReason': failureReason,
    'failureCategory': failureCategory,
    'responseTimeMs': responseTimeMs,
    'detailedError': detailedError,
    'testedAt': testedAt.toIso8601String(),
  };
}

/// 失败原因分类
enum FailureCategory {
  networkError('NETWORK_ERROR'),
  loginRequired('LOGIN_REQUIRED'),
  webViewUnavailable('WEBVIEW_UNAVAILABLE'),
  invalidUrl('INVALID_URL'),
  http4xx('HTTP_4XX'),
  http5xx('HTTP_5XX'),
  databaseLocked('DATABASE_LOCKED'),
  cloudflareBlocked('CLOUDFLARE_BLOCKED'),
  ruleParseError('RULE_PARSE_ERROR'),
  noResults('NO_RESULTS'),
  timeout('TIMEOUT'),
  other('OTHER');

  const FailureCategory(this.value);
  final String value;
}

/// 批量测试工具类
class BatchTestRunner {
  final BookSourceEngine engine;
  final List<BookSource> sources;
  final int timeout;

  BatchTestRunner({
    required this.engine,
    required this.sources,
    this.timeout = 10000, // 默认10秒超时
  });

  /// 分类错误信息
  FailureCategory _categorizeError(Object error, StackTrace? stack) {
    final errorMsg = error.toString().toLowerCase();

    if (errorMsg.contains('cloudflare') || errorMsg.contains('cf_clearance')) {
      return FailureCategory.cloudflareBlocked;
    }
    if (errorMsg.contains('navigator context not available') ||
        errorMsg.contains('webview 运行时不可用') ||
        errorMsg.contains('webview 未初始化') ||
        errorMsg.contains('webview unavailable')) {
      return FailureCategory.webViewUnavailable;
    }
    if (errorMsg.contains('needsloginexception') ||
        errorMsg.contains('登录') ||
        errorMsg.contains('token') && errorMsg.contains('expired') ||
        errorMsg.contains('401 unauthorized')) {
      return FailureCategory.loginRequired;
    }
    if (errorMsg.contains('invalid url') ||
        errorMsg.contains('formatexception: invalid url')) {
      return FailureCategory.invalidUrl;
    }
    if (errorMsg.contains('database is locked')) {
      return FailureCategory.databaseLocked;
    }
    if (errorMsg.contains('规则') ||
        errorMsg.contains('解析') ||
        errorMsg.contains('parse')) {
      return FailureCategory.ruleParseError;
    }
    if (errorMsg.contains('timeout') ||
        errorMsg.contains('timeoutexception') ||
        errorMsg.contains('receive timeout')) {
      return FailureCategory.timeout;
    }
    if (errorMsg.contains('socketexception') ||
        errorMsg.contains('failed host lookup') ||
        errorMsg.contains('connection refused') ||
        errorMsg.contains('connection error')) {
      return FailureCategory.networkError;
    }
    final httpCodeMatch = RegExp(r'http\s+(\d{3})').firstMatch(errorMsg);
    if (httpCodeMatch != null) {
      final statusCode = int.tryParse(httpCodeMatch.group(1) ?? '');
      if (statusCode != null) {
        if (statusCode >= 400 && statusCode < 500) {
          return FailureCategory.http4xx;
        }
        if (statusCode >= 500 && statusCode < 600) {
          return FailureCategory.http5xx;
        }
      }
    }
    if (errorMsg.contains('empty') || errorMsg.contains('no result')) {
      return FailureCategory.noResults;
    }

    return FailureCategory.other;
  }

  /// 测试单个书源
  Future<TestResult> testSingleSource(BookSource source) async {
    final startTime = DateTime.now();

    try {
      // 执行搜索测试
      final results = await engine.searchBooks(
        source,
        '道武', // 使用常见的测试关键词
        timeout: Duration(milliseconds: timeout),
      );

      final endTime = DateTime.now();
      final responseTime = endTime.difference(startTime).inMilliseconds;

      // 判断是否有有效结果
      if (results.isEmpty) {
        return TestResult(
          sourceName: source.bookSourceName,
          sourceUrl: source.bookSourceUrl,
          success: false,
          failureReason: '搜索无结果',
          failureCategory: FailureCategory.noResults.value,
          responseTimeMs: responseTime,
        );
      }

      // 成功
      return TestResult(
        sourceName: source.bookSourceName,
        sourceUrl: source.bookSourceUrl,
        success: true,
        responseTimeMs: responseTime,
      );
    } catch (e, stack) {
      final endTime = DateTime.now();
      final responseTime = endTime.difference(startTime).inMilliseconds;

      final category = _categorizeError(e, stack);

      return TestResult(
        sourceName: source.bookSourceName,
        sourceUrl: source.bookSourceUrl,
        success: false,
        failureReason: e.toString(),
        failureCategory: category.value,
        responseTimeMs: responseTime,
        detailedError: stack.toString().split('\n').take(5).join('\n'),
      );
    }
  }

  /// 批量测试所有书源
  Future<List<TestResult>> runBatchTest({
    void Function(int current, int total)? onProgress,
  }) async {
    final results = <TestResult>[];

    for (var i = 0; i < sources.length; i++) {
      final source = sources[i];

      final result = await testSingleSource(source);
      results.add(result);

      onProgress?.call(i + 1, sources.length);

      // 避免请求过快,休息一下
      await Future.delayed(const Duration(milliseconds: 500));
    }

    return results;
  }

  /// 生成测试报告
  static Map<String, dynamic> generateReport(List<TestResult> results) {
    final successCount = results.where((r) => r.success).length;
    final failureCount = results.where((r) => !r.success).length;
    final successRate = (successCount / results.length * 100).toStringAsFixed(
      2,
    );

    // 按失败类别统计
    final categoryStats = <String, int>{};
    for (final result in results.where((r) => !r.success)) {
      final category = result.failureCategory ?? 'UNKNOWN';
      categoryStats[category] = (categoryStats[category] ?? 0) + 1;
    }

    // 平均响应时间
    final avgResponseTime = results.isEmpty
        ? 0
        : (results.map((r) => r.responseTimeMs).reduce((a, b) => a + b) /
                  results.length)
              .round();

    return {
      'summary': {
        'totalCount': results.length,
        'successCount': successCount,
        'failureCount': failureCount,
        'successRate': successRate,
        'avgResponseTimeMs': avgResponseTime,
        'testedAt': DateTime.now().toIso8601String(),
      },
      'failureStats': categoryStats,
      'details': results.map((r) => r.toJson()).toList(),
    };
  }

  /// 保存报告到文件
  static Future<void> saveReport(
    Map<String, dynamic> report, {
    String? outputPath,
  }) async {
    final timestamp = DateTime.now()
        .toIso8601String()
        .split('T')[0]
        .replaceAll('-', '');
    final defaultPath = 'docs/test_results/week2_batch_test_$timestamp.json';
    final path = outputPath ?? defaultPath;

    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
    );
  }
}

File findBookSourceBatchFixture() {
  final repoDir = _findRepoRoot();
  final candidates = <File>[
    File(
      p.join(
        repoDir.path,
        'test',
        'fixtures',
        'book_sources',
        'booksource_249.json',
      ),
    ),
    File(p.join(repoDir.path, 'sources', 'booksource_249.json')),
    File(p.join(repoDir.parent.path, 'example', 'booksource_249.json')),
  ];

  return candidates.firstWhere(
    (file) => file.existsSync(),
    orElse: () => throw StateError(
      '未找到批量书源 fixture: ${candidates.map((f) => f.path).join(', ')}',
    ),
  );
}

Directory _findRepoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('未找到仓库根目录: ${Directory.current.path}');
    }
    dir = parent;
  }
}

/// 是否运行批量真实书源测试（非常耗时）
///
/// 默认关闭，避免 CI/离线环境导致长时间等待与不稳定失败。
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/batch_test_sources.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

void main() {
  group('批量书源 fixture', () {
    test('仓库内置 249 书源 fixture 可解析出启用书源', () async {
      final jsonFile = findBookSourceBatchFixture();
      final raw = jsonDecode(await jsonFile.readAsString()) as List<dynamic>;
      final sources = raw
          .whereType<Map<String, dynamic>>()
          .map(BookSource.fromJson)
          .where((source) => source.enabled)
          .toList();

      expect(sources.length, greaterThanOrEqualTo(15));
    });
  });

  if (!_runLiveTests) return;

  TestWidgetsFlutterBinding.ensureInitialized();

  late List<BookSource> sources;
  late BookSourceEngine engine;

  setUpAll(() async {
    // 读取书源文件
    final jsonFile = findBookSourceBatchFixture();

    final raw = jsonDecode(await jsonFile.readAsString()) as List<dynamic>;
    final allSources = raw
        .map((e) => BookSource.fromJson(e as Map<String, dynamic>))
        .where((s) => s.enabled)
        .toList();

    // 取前100个书源
    sources = allSources.take(100).toList();

    // 初始化引擎
    final databaseService = DatabaseService.instance;
    await databaseService.database;
    engine = BookSourceEngine(
      httpClient: HttpClient(),
      fetchService: EnhancedBookSourceFetchService.instance,
    );
  });

  group('批量书源测试', () {
    test('100书源可用率测试', () async {
      final runner = BatchTestRunner(
        engine: engine,
        sources: sources,
        timeout: 10000,
      );

      final results = await runner.runBatchTest();

      // 生成报告
      final report = BatchTestRunner.generateReport(results);

      // 保存报告
      await BatchTestRunner.saveReport(report);

      // 断言: 至少要有一定的成功率
      final summary = report['summary'] as Map<String, dynamic>;
      expect(
        summary['successCount'] as int,
        greaterThan(0),
        reason: '至少应该有部分书源成功',
      );
    }, timeout: const Timeout(Duration(minutes: 30)));
  });
}
