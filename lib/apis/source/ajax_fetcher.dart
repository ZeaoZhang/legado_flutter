import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart' show CancelToken;
import 'package:http/http.dart' as http;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_fetch_service.dart';
import 'package:legado_ios/apis/source/ajax_request_batch.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart';

/// Ajax 请求获取器抽象接口
///
/// 用于 AjaxPreRequestEngine 执行 java.ajax() 请求
/// 支持不同的实现策略：
/// - [SimpleAjaxFetcher]: 使用 http.Client，无 WebView 支持
/// - [BookSourceAjaxFetcher]: 使用 BookSourceFetchService，支持 WebView 降级
///
/// 返回值: Map(cacheKey -> 响应内容)
abstract class AjaxFetcher {
  /// 执行批量 Ajax 请求
  ///
  /// 参数:
  /// - [requests]: 待执行的请求列表
  ///
  /// 返回:
  /// - `Map<String, String>`: cacheKey -> 响应内容
  Future<Map<String, String>> executeBatch(List<AjaxRequest> requests);
}

/// 简单 Ajax 获取器
///
/// 使用 http.Client 执行请求，无 WebView 支持
/// 适用于不需要 WebView 降级的场景（如单元测试）
class SimpleAjaxFetcher implements AjaxFetcher {
  SimpleAjaxFetcher({
    required this.httpClient,
    this.timeout = const Duration(seconds: 5),
    this.maxConcurrent = 5,
  });

  final http.Client httpClient;
  final Duration timeout;
  final int maxConcurrent;

  @override
  Future<Map<String, String>> executeBatch(List<AjaxRequest> requests) async {
    final batch = AjaxRequestBatch(
      httpClient: httpClient,
      timeout: timeout,
      maxConcurrent: maxConcurrent,
    );
    return batch.executeBatch(requests);
  }
}

/// 书源 Ajax 获取器
///
/// 使用 BookSourceFetchService 执行请求，支持：
/// - WebView 自动降级
/// - Cookie 管理
/// - 反爬虫处理
/// - 健康度监控
class BookSourceAjaxFetcher implements AjaxFetcher {
  BookSourceAjaxFetcher({
    required this.bookSource,
    this.timeout = const Duration(seconds: 5),
    this.maxConcurrent = 5,
    this.cancelToken,
  });

  /// 书源配置（用于自适应策略判断）
  final BookSource bookSource;

  /// 请求超时时间
  final Duration timeout;

  /// 最大并发请求数
  final int maxConcurrent;

  /// Cancellation shared with the source request that collected these URLs.
  final CancelToken? cancelToken;

  final BookSourceFetchService _fetchService = BookSourceFetchService.instance;

  @override
  Future<Map<String, String>> executeBatch(List<AjaxRequest> requests) async {
    final results = <String, String>{};
    final startTime = DateTime.now();

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_FETCHER] ========== 批量请求开始 ==========',
      details: {
        '请求数量': requests.length,
        '书源': bookSource.bookSourceName,
        '超时': '${timeout.inSeconds}s',
        '最大并发': maxConcurrent,
      },
    );

    if (requests.isEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_FETCHER] 无请求，跳过',
      );
      return results;
    }

    // 分批执行（限流）
    for (int i = 0; i < requests.length; i += maxConcurrent) {
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            StateError('Source request cancelled during AJAX batch');
      }
      final batchRequests = requests.skip(i).take(maxConcurrent).toList();
      final batchIndex = i ~/ maxConcurrent + 1;
      final totalBatches = (requests.length / maxConcurrent).ceil();

      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_FETCHER] 批次 $batchIndex/$totalBatches: ${batchRequests.length} 个请求',
      );
      for (final req in batchRequests) {
        DiagnosticLogger.logVerbose(
          DiagnosticLogger.analyzeUrl,
          '[AJAX_FETCHER]   - ${req.method} ${req.url.length > 60 ? '${req.url.substring(0, 60)}...' : req.url}',
        );
      }

      // 并发执行当前批次
      final futures = batchRequests.map(_executeSingleRequest).toList();
      final batchResults = await Future.wait(futures);

      // 合并结果
      for (int j = 0; j < batchRequests.length; j++) {
        results[batchRequests[j].cacheKey] = batchResults[j];
      }
    }

    final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
    final successCount = results.values
        .where((v) => !v.startsWith('Error:'))
        .length;
    final failCount = results.length - successCount;

    DiagnosticLogger.logPhase(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_FETCHER] ========== 批量请求完成 ==========',
      details: {
        '总请求': requests.length,
        '成功': successCount,
        '失败': failCount,
        '耗时': '${elapsedMs}ms',
      },
    );

    return results;
  }

  /// 执行单个请求
  ///
  /// 包含整体超时控制，确保请求不会无限卡住
  Future<String> _executeSingleRequest(AjaxRequest request) async {
    final reqStartTime = DateTime.now();

    if (request.url.isEmpty) {
      DiagnosticLogger.log(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_FETCHER] ⚠️ URL为空，跳过',
      );
      return 'Error: URL为空';
    }

    // 优先使用 raw 原始字符串（保留完整 options 如 webView/charset 等）
    // 仅当 raw 与 url 相同时才重建 options
    final originalUrl = request.raw != request.url
        ? request.raw
        : _buildOriginalUrl(request);

    DiagnosticLogger.log(
      DiagnosticLogger.analyzeUrl,
      '[AJAX_FETCHER] 🔄 ${request.method} ${request.url.length > 60 ? '${request.url.substring(0, 60)}...' : request.url}',
    );
    if (request.body != null && request.body!.isNotEmpty) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_FETCHER]   body: ${request.body!.length > 100 ? '${request.body!.substring(0, 100)}...' : request.body}',
      );
    }
    if (request.headers != null && request.headers!.isNotEmpty) {
      DiagnosticLogger.logVerbose(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_FETCHER]   headers: ${request.headers!.keys.join(', ')}',
      );
    }

    try {
      // 使用 BookSourceFetchService 执行请求
      // 这会自动处理 WebView 降级、Cookie、反爬虫等
      // 添加整体超时控制：timeout + 15秒缓冲（用于 Cookie 预热等）
      final overallTimeout = timeout + const Duration(seconds: 15);

      final response = await _fetchService
          .fetchPageWithAntiBot(
            source: bookSource,
            originalUrl: originalUrl,
            baseUrl: bookSource.bookSourceUrl,
            enableCookieJar: true,
            timeout: timeout,
            cancelToken: cancelToken,
          )
          .timeout(
            overallTimeout,
            onTimeout: () {
              DiagnosticLogger.log(
                DiagnosticLogger.analyzeUrl,
                '[AJAX_FETCHER] 请求超时(${overallTimeout.inSeconds}秒): ${request.url}',
              );
              throw TimeoutException(
                'AJAX request timeout after ${overallTimeout.inSeconds}s',
              );
            },
          );

      final reqElapsedMs = DateTime.now()
          .difference(reqStartTime)
          .inMilliseconds;

      if (response.isSuccess && response.body != null) {
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '[AJAX_FETCHER] ✅ 成功 (${reqElapsedMs}ms, ${response.body!.length}字节): ${request.url.length > 40 ? '${request.url.substring(0, 40)}...' : request.url}',
        );
        return response.body!;
      } else {
        final error = 'HTTP ${response.statusCode}: 请求失败';
        DiagnosticLogger.log(
          DiagnosticLogger.analyzeUrl,
          '[AJAX_FETCHER] ❌ 失败 (${reqElapsedMs}ms): $error - ${request.url.length > 40 ? '${request.url.substring(0, 40)}...' : request.url}',
        );
        return 'Error: $error';
      }
    } catch (e, stack) {
      if (cancelToken?.isCancelled == true) rethrow;
      final reqElapsedMs = DateTime.now()
          .difference(reqStartTime)
          .inMilliseconds;
      DiagnosticLogger.logError(
        DiagnosticLogger.analyzeUrl,
        '[AJAX_FETCHER] ❌ 异常 (${reqElapsedMs}ms): ${request.url.length > 40 ? '${request.url.substring(0, 40)}...' : request.url}',
        error: e,
        stackTrace: stack,
      );
      return 'Error: ${e.toString()}';
    }
  }

  /// 构建原始 URL（包含 options）
  ///
  /// 仅当 request.raw 与 request.url 相同时才调用此方法
  /// 用于重建解析后丢失的 options（如 method/body/headers）
  String _buildOriginalUrl(AjaxRequest request) {
    // 构建 options
    final options = <String, dynamic>{};

    if (request.method != 'GET') {
      options['method'] = request.method;
    }

    if (request.body != null && request.body!.isNotEmpty) {
      options['body'] = request.body;
    }

    if (request.headers != null && request.headers!.isNotEmpty) {
      options['headers'] = request.headers;
    }

    // 如果没有额外 options，直接返回 URL
    if (options.isEmpty) {
      return request.url;
    }

    // 使用 jsonEncode 构建 options JSON（正确处理转义）
    return '${request.url},${jsonEncode(options)}';
  }
}
