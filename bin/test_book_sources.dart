#!/usr/bin/env dart
// bin/test_book_sources.dart
// 独立的书源测试CLI工具 - 绕过Flutter测试环境限制
// 使用方法: dart run bin/test_book_sources.dart [--count=15] [--output=report.json]

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:html/parser.dart' as html_parser;

/// 测试结果
class SourceTestResult {
  final String sourceName;
  final String sourceUrl;
  final bool success;
  final String? failureReason;
  final String? failureCategory;
  final int responseTimeMs;
  final int? resultCount;
  final String? detailedError;
  final DateTime testedAt;

  SourceTestResult({
    required this.sourceName,
    required this.sourceUrl,
    required this.success,
    this.failureReason,
    this.failureCategory,
    required this.responseTimeMs,
    this.resultCount,
    this.detailedError,
    DateTime? testedAt,
  }) : testedAt = testedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'sourceName': sourceName,
    'sourceUrl': sourceUrl,
    'success': success,
    if (failureReason != null) 'failureReason': failureReason,
    if (failureCategory != null) 'failureCategory': failureCategory,
    'responseTimeMs': responseTimeMs,
    if (resultCount != null) 'resultCount': resultCount,
    if (detailedError != null) 'detailedError': detailedError,
    'testedAt': testedAt.toIso8601String(),
  };
}

/// 失败分类
enum FailureCategory {
  networkError('NETWORK_ERROR'),
  cloudflareBlocked('CLOUDFLARE_BLOCKED'),
  ruleParseError('RULE_PARSE_ERROR'),
  noResults('NO_RESULTS'),
  timeout('TIMEOUT'),
  httpError('HTTP_ERROR'),
  other('OTHER');

  const FailureCategory(this.value);
  final String value;
}

/// 简化的书源测试器
class SimpleBookSourceTester {
  final Dio _dio;
  final int timeout;

  SimpleBookSourceTester({this.timeout = 15000}) : _dio = _createDio(timeout);

  /// 创建配置好的Dio实例（包含SSL忽略）
  static Dio _createDio(int timeout) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: Duration(milliseconds: timeout),
        receiveTimeout: Duration(milliseconds: timeout),
        followRedirects: true,
        validateStatus: (status) => status != null && status < 500,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        },
      ),
    );

    // 配置SSL证书忽略（与应用内HttpClient保持一致）
    // 用于支持证书配置不规范的书源站点
    if (dio.httpClientAdapter is IOHttpClientAdapter) {
      (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final client = HttpClient();
        // 忽略SSL证书验证错误
        client.badCertificateCallback = (cert, host, port) => true;
        client.connectionTimeout = Duration(milliseconds: timeout);
        client.idleTimeout = const Duration(seconds: 30);
        return client;
      };
    }

    return dio;
  }

  /// 分类错误
  FailureCategory _categorizeError(Object error) {
    final errorMsg = error.toString().toLowerCase();

    if (errorMsg.contains('cloudflare') ||
        errorMsg.contains('cf_clearance') ||
        errorMsg.contains('challenge')) {
      return FailureCategory.cloudflareBlocked;
    }
    if (errorMsg.contains('socketexception') ||
        errorMsg.contains('connection refused') ||
        errorMsg.contains('network is unreachable')) {
      return FailureCategory.networkError;
    }
    if (errorMsg.contains('timeout')) {
      return FailureCategory.timeout;
    }
    if (errorMsg.contains('403') || errorMsg.contains('forbidden')) {
      return FailureCategory.cloudflareBlocked;
    }
    if (errorMsg.contains('404') || errorMsg.contains('not found')) {
      return FailureCategory.httpError;
    }
    if (errorMsg.contains('empty') || errorMsg.contains('no result')) {
      return FailureCategory.noResults;
    }

    return FailureCategory.other;
  }

  /// 检测是否为"融合书源"（无法直接测试的书源）
  ///
  /// 融合书源的bookSourceUrl不是URL，而是标识符
  /// 例如: "大灰狼融合4.0", "晴天融合4.0", "轻文库小说"
  static bool isFusionSource(String bookSourceUrl) {
    // 清理URL
    final cleaned = bookSourceUrl.trim();

    // 不以http开头且不包含.的很可能是融合书源标识符
    if (!cleaned.startsWith('http') && !cleaned.contains('.')) {
      return true;
    }

    // 中文开头的通常是融合书源
    if (cleaned.isNotEmpty) {
      final firstChar = cleaned.codeUnitAt(0);
      // 中文字符范围: 0x4E00-0x9FFF
      if (firstChar >= 0x4E00 && firstChar <= 0x9FFF) {
        // 但如果包含 https:// 或 http:// 则仍然是有效URL
        if (!cleaned.contains('://')) {
          return true;
        }
      }
    }

    return false;
  }

  /// 清理URL（去除空格、修复常见问题）
  static String _cleanUrl(String url) {
    var cleaned = url.trim();

    // 处理URL中间的空格（通常是错误的）
    // 但保留在正确位置的空格（如查询参数中的%20）
    if (cleaned.contains(' ')) {
      // 分离查询参数
      final queryIdx = cleaned.indexOf('?');
      if (queryIdx > 0) {
        final base = cleaned.substring(0, queryIdx).replaceAll(' ', '');
        final query = cleaned.substring(queryIdx);
        cleaned = '$base$query';
      } else {
        cleaned = cleaned.replaceAll(' ', '');
      }
    }

    return cleaned;
  }

  /// 检测URL是否包含中文字符（在域名部分）
  static bool _hasChineseInDomain(String url) {
    // 首先检查原始URL字符串中的域名部分
    final protocolEnd = url.indexOf('://');
    if (protocolEnd < 0) return false;

    // 查找域名的结束位置（第一个 / 或 ? 或 # 或字符串结尾）
    var domainEnd = url.length;
    for (int i = protocolEnd + 3; i < url.length; i++) {
      final char = url[i];
      if (char == '/' || char == '?' || char == '#') {
        domainEnd = i;
        break;
      }
    }

    final domain = url.substring(protocolEnd + 3, domainEnd);

    // 检查域名中是否有中文字符
    for (int i = 0; i < domain.length; i++) {
      final code = domain.codeUnitAt(i);
      // 中文字符范围: 0x4E00-0x9FFF (CJK Unified Ideographs)
      if (code >= 0x4E00 && code <= 0x9FFF) {
        return true;
      }
    }
    return false;
  }

  /// 检测URL是否包含未解析的JS模板变量
  static bool hasUnresolvedJsVars(String url) {
    return url.contains('{{') ||
        url.contains('source.getKey') ||
        url.contains('Url()') ||
        url.contains("Get('") ||
        url.contains('java.') ||
        url.contains('cookie.');
  }

  /// 构建搜索URL
  String _buildSearchUrl(Map<String, dynamic> source, String keyword) {
    var baseUrl = source['bookSourceUrl'] as String;
    final searchUrl = source['searchUrl'] as String?;

    // 清理baseUrl
    baseUrl = _cleanUrl(baseUrl);

    if (searchUrl == null || searchUrl.isEmpty) {
      return baseUrl;
    }

    // 简单的变量替换
    var url = searchUrl
        .replaceAll('{{key}}', Uri.encodeComponent(keyword))
        .replaceAll('{{page}}', '1')
        .replaceAll(r'${key}', Uri.encodeComponent(keyword))
        .replaceAll(r'${page}', '1');

    // 处理JS规则 - 跳过复杂JS
    if (url.startsWith('@js:') || url.contains('<js>')) {
      // 对于JS规则，直接返回基础URL加简单搜索
      // 这是简化处理，完整测试需要JS引擎
      return '$baseUrl/search?keyword=${Uri.encodeComponent(keyword)}';
    }

    // 处理选项部分（逗号分隔的JSON）
    final commaIdx = url.indexOf(',{');
    if (commaIdx > 0) {
      url = url.substring(0, commaIdx);
    }

    // 清理URL
    url = _cleanUrl(url);

    // 解析为绝对URL
    if (!url.startsWith('http')) {
      var cleanBaseUrl = baseUrl;
      // 移除fragment
      final fragmentIdx = cleanBaseUrl.indexOf('#');
      if (fragmentIdx >= 0) {
        cleanBaseUrl = cleanBaseUrl.substring(0, fragmentIdx);
      }
      // 确保baseUrl以/结尾
      if (!cleanBaseUrl.endsWith('/')) {
        cleanBaseUrl = '$cleanBaseUrl/';
      }
      // 处理相对路径
      if (url.startsWith('/')) {
        final uri = Uri.parse(cleanBaseUrl);
        url = '${uri.scheme}://${uri.host}$url';
      } else {
        url = '$cleanBaseUrl$url';
      }
    }

    return url;
  }

  /// 检测Cloudflare保护
  bool _detectCloudflare(String body, int statusCode) {
    if (statusCode == 403 || statusCode == 503) {
      if (body.contains('cloudflare') ||
          body.contains('cf-') ||
          body.contains('challenge') ||
          body.contains('Just a moment')) {
        return true;
      }
    }
    return false;
  }

  /// 测试单个书源
  Future<SourceTestResult> testSource(
    Map<String, dynamic> source,
    String keyword,
  ) async {
    final sourceName = source['bookSourceName'] as String? ?? '未知书源';
    final sourceUrl = source['bookSourceUrl'] as String? ?? '';
    final startTime = DateTime.now();

    // 检测融合书源（无法测试）
    if (isFusionSource(sourceUrl)) {
      print('  ⚠️ 跳过: 融合书源（需要JS引擎）');
      return SourceTestResult(
        sourceName: sourceName,
        sourceUrl: sourceUrl,
        success: false,
        failureReason: '融合书源（需要JS引擎解析URL）',
        failureCategory: 'FUSION_SOURCE',
        responseTimeMs: 0,
      );
    }

    try {
      final searchUrl = _buildSearchUrl(source, keyword);

      // 检测未解析的JS变量
      if (hasUnresolvedJsVars(searchUrl)) {
        print('  ⚠️ 跳过: URL包含未解析的JS变量');
        print('  📡 URL: $searchUrl');
        return SourceTestResult(
          sourceName: sourceName,
          sourceUrl: sourceUrl,
          success: false,
          failureReason: 'URL包含未解析的JS模板变量',
          failureCategory: 'JS_VAR_UNRESOLVED',
          responseTimeMs: 0,
        );
      }

      // 检测中文域名（Dart Uri不支持，需要Punycode转换）
      if (_hasChineseInDomain(searchUrl)) {
        print('  ⚠️ 跳过: 中文域名（需要Punycode转换）');
        print('  📡 URL: $searchUrl');
        return SourceTestResult(
          sourceName: sourceName,
          sourceUrl: sourceUrl,
          success: false,
          failureReason: '中文域名（CLI不支持，应用内正常）',
          failureCategory: 'IDN_DOMAIN',
          responseTimeMs: 0,
        );
      }

      print('  📡 请求: $searchUrl');

      final response = await _dio.get(searchUrl);
      final endTime = DateTime.now();
      final responseTime = endTime.difference(startTime).inMilliseconds;

      final statusCode = response.statusCode ?? 0;
      final body = response.data?.toString() ?? '';

      print(
        '  📊 状态: $statusCode, 响应大小: ${body.length} 字节, 耗时: ${responseTime}ms',
      );

      // 检测Cloudflare
      if (_detectCloudflare(body, statusCode)) {
        return SourceTestResult(
          sourceName: sourceName,
          sourceUrl: sourceUrl,
          success: false,
          failureReason: 'Cloudflare保护',
          failureCategory: FailureCategory.cloudflareBlocked.value,
          responseTimeMs: responseTime,
        );
      }

      // 检查HTTP状态
      if (statusCode >= 400) {
        return SourceTestResult(
          sourceName: sourceName,
          sourceUrl: sourceUrl,
          success: false,
          failureReason: 'HTTP $statusCode',
          failureCategory: FailureCategory.httpError.value,
          responseTimeMs: responseTime,
        );
      }

      // 简单检查是否有内容
      if (body.isEmpty) {
        return SourceTestResult(
          sourceName: sourceName,
          sourceUrl: sourceUrl,
          success: false,
          failureReason: '响应为空',
          failureCategory: FailureCategory.noResults.value,
          responseTimeMs: responseTime,
        );
      }

      // 尝试解析响应判断是否有搜索结果
      // 这里只是简单检查，不做完整的规则解析
      int estimatedResults = 0;

      // 检查JSON响应
      if (body.trim().startsWith('{') || body.trim().startsWith('[')) {
        try {
          final json = jsonDecode(body);
          if (json is List) {
            estimatedResults = json.length;
          } else if (json is Map) {
            // 查找常见的列表字段
            for (final key in ['data', 'list', 'items', 'books', 'result']) {
              if (json[key] is List) {
                estimatedResults = (json[key] as List).length;
                break;
              }
            }
          }
        } catch (_) {
          // JSON解析失败，不一定是错误
        }
      } else {
        // HTML响应 - 简单计数链接
        final doc = html_parser.parse(body);
        final links = doc.querySelectorAll('a');
        estimatedResults = links.length > 10 ? links.length ~/ 5 : 0;
      }

      // 即使没有具体结果，只要响应正常也算成功
      return SourceTestResult(
        sourceName: sourceName,
        sourceUrl: sourceUrl,
        success: true,
        responseTimeMs: responseTime,
        resultCount: estimatedResults,
      );
    } on DioException catch (e) {
      final endTime = DateTime.now();
      final responseTime = endTime.difference(startTime).inMilliseconds;
      final category = _categorizeError(e);

      String reason;
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        reason = '请求超时';
      } else if (e.type == DioExceptionType.connectionError) {
        reason = '连接失败: ${e.message}';
      } else {
        reason = e.message ?? e.toString();
      }

      return SourceTestResult(
        sourceName: sourceName,
        sourceUrl: sourceUrl,
        success: false,
        failureReason: reason,
        failureCategory: category.value,
        responseTimeMs: responseTime,
        detailedError: e.toString(),
      );
    } catch (e, stack) {
      final endTime = DateTime.now();
      final responseTime = endTime.difference(startTime).inMilliseconds;
      final category = _categorizeError(e);

      return SourceTestResult(
        sourceName: sourceName,
        sourceUrl: sourceUrl,
        success: false,
        failureReason: e.toString(),
        failureCategory: category.value,
        responseTimeMs: responseTime,
        detailedError: stack.toString().split('\n').take(5).join('\n'),
      );
    }
  }

  /// 批量测试
  Future<List<SourceTestResult>> runBatchTest(
    List<Map<String, dynamic>> sources, {
    String keyword = '道武',
    void Function(int current, int total)? onProgress,
  }) async {
    final results = <SourceTestResult>[];

    for (var i = 0; i < sources.length; i++) {
      final source = sources[i];
      final name = source['bookSourceName'] ?? '未知';
      print('\n📚 测试 [${i + 1}/${sources.length}]: $name');

      final result = await testSource(source, keyword);
      results.add(result);

      final status = result.success ? '✅ 成功' : '❌ 失败';
      print('  $status - ${result.failureReason ?? "响应正常"}');

      onProgress?.call(i + 1, sources.length);

      // 避免请求过快
      await Future.delayed(const Duration(milliseconds: 800));
    }

    return results;
  }

  /// 生成报告
  static Map<String, dynamic> generateReport(List<SourceTestResult> results) {
    final successCount = results.where((r) => r.success).length;
    final failureCount = results.where((r) => !r.success).length;
    final successRate = results.isEmpty
        ? '0.00'
        : (successCount / results.length * 100).toStringAsFixed(2);

    // 按失败类别统计
    final categoryStats = <String, int>{};
    for (final result in results.where((r) => !r.success)) {
      final category = result.failureCategory ?? 'UNKNOWN';
      categoryStats[category] = (categoryStats[category] ?? 0) + 1;
    }

    // 按失败类别排序
    final sortedCategories = categoryStats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // 平均响应时间
    final avgResponseTime = results.isEmpty
        ? 0
        : (results.map((r) => r.responseTimeMs).reduce((a, b) => a + b) /
                  results.length)
              .round();

    // 成功的平均响应时间
    final successResults = results.where((r) => r.success).toList();
    final avgSuccessResponseTime = successResults.isEmpty
        ? 0
        : (successResults.map((r) => r.responseTimeMs).reduce((a, b) => a + b) /
                  successResults.length)
              .round();

    return {
      'summary': {
        'totalCount': results.length,
        'successCount': successCount,
        'failureCount': failureCount,
        'successRate': successRate,
        'avgResponseTimeMs': avgResponseTime,
        'avgSuccessResponseTimeMs': avgSuccessResponseTime,
        'testedAt': DateTime.now().toIso8601String(),
      },
      'failureStats': Map.fromEntries(sortedCategories),
      'details': results.map((r) => r.toJson()).toList(),
    };
  }
}

Future<void> main(List<String> args) async {
  print('=' * 60);
  print('📖 书源批量测试工具 (CLI版本)');
  print('=' * 60);

  // 解析参数
  int count = 15;
  String outputPath = 'docs/test_results/cli_test_report.json';
  String keyword = '道武';

  for (final arg in args) {
    if (arg.startsWith('--count=')) {
      count = int.tryParse(arg.substring(8)) ?? 15;
    } else if (arg.startsWith('--output=')) {
      outputPath = arg.substring(9);
    } else if (arg.startsWith('--keyword=')) {
      keyword = arg.substring(10);
    }
  }

  // 读取书源文件 - 支持多个可能的路径
  final possiblePaths = [
    'example/booksource_249.json',
    '../example/booksource_249.json',
    'test/fixtures/book_sources/booksource_249.json',
  ];

  File? sourceFile;
  for (final path in possiblePaths) {
    final file = File(path);
    if (file.existsSync()) {
      sourceFile = file;
      break;
    }
  }

  if (sourceFile == null) {
    print('❌ 错误: 未找到书源文件');
    print('尝试过以下路径:');
    for (final path in possiblePaths) {
      print('  - $path');
    }
    exit(1);
  }

  print('\n📁 读取书源文件: ${sourceFile.path}');
  final jsonContent = await sourceFile.readAsString();
  final allSources = (jsonDecode(jsonContent) as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .where((s) => s['enabled'] != false)
      .toList();

  print('📊 已加载 ${allSources.length} 个启用的书源');

  // 取指定数量测试
  final testSources = allSources.take(count).toList();
  print('🎯 本次测试 $count 个书源');
  print('🔍 搜索关键词: $keyword');
  print('');

  // 运行测试
  final tester = SimpleBookSourceTester(timeout: 15000);
  final startTime = DateTime.now();

  final results = await tester.runBatchTest(
    testSources,
    keyword: keyword,
    onProgress: (current, total) {
      // 进度已在runBatchTest中打印
    },
  );

  final endTime = DateTime.now();
  final totalTime = endTime.difference(startTime);

  // 生成报告
  final report = SimpleBookSourceTester.generateReport(results);

  // 打印摘要
  print('\n' + '=' * 60);
  print('📊 测试摘要');
  print('=' * 60);
  final summary = report['summary'] as Map<String, dynamic>;
  print('测试数量: ${summary['totalCount']}');
  print('成功数量: ${summary['successCount']}');
  print('失败数量: ${summary['failureCount']}');
  print('成功率: ${summary['successRate']}%');
  print('平均响应时间: ${summary['avgResponseTimeMs']}ms');
  print('成功平均响应时间: ${summary['avgSuccessResponseTimeMs']}ms');
  print('总耗时: ${totalTime.inSeconds}秒');
  print('=' * 60);

  // 打印失败分类
  print('\n📈 失败分类统计:');
  final failureStats = report['failureStats'] as Map<String, dynamic>;
  if (failureStats.isEmpty) {
    print('  ✅ 无失败记录!');
  } else {
    failureStats.forEach((category, count) {
      print('  - $category: $count');
    });
  }

  // 打印部分成功详情
  final successDetails = (report['details'] as List)
      .where((d) => d['success'] == true)
      .take(5);
  if (successDetails.isNotEmpty) {
    print('\n✅ 成功示例 (前5个):');
    for (final detail in successDetails) {
      print('  - ${detail['sourceName']} (${detail['responseTimeMs']}ms)');
      if (detail['resultCount'] != null) {
        print('    估计结果数: ${detail['resultCount']}');
      }
    }
  }

  // 打印部分失败详情
  final failureDetails = (report['details'] as List)
      .where((d) => d['success'] == false)
      .take(5);
  if (failureDetails.isNotEmpty) {
    print('\n❌ 失败示例 (前5个):');
    for (final detail in failureDetails) {
      print('  - ${detail['sourceName']}');
      print('    类别: ${detail['failureCategory']}');
      print('    原因: ${detail['failureReason']}');
    }
  }

  // 保存报告
  final outputFile = File(outputPath);
  await outputFile.parent.create(recursive: true);
  await outputFile.writeAsString(
    const JsonEncoder.withIndent('  ').convert(report),
  );
  print('\n💾 报告已保存: $outputPath');

  print('\n✅ 测试完成!');
}
