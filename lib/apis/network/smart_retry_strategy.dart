import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/enhanced_http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';

/// 重试策略类型
enum RetryStrategy {
  /// 指数退避（exponential backoff）
  exponential,

  /// 固定延迟
  fixed,

  /// 线性增长
  linear,
}

/// 智能重试策略管理器
///
/// 实现多层级的重试策略：
/// 1. 直接请求（HTTP + 基础反爬虫）
/// 2. 增强请求（完整反爬虫头 + 延迟）
/// 3. Headless WebView 自动绕过
/// 4. 需要手动验证（抛出异常）
class SmartRetryStrategy {
  final EnhancedHttpClient _httpClient;
  final RetryStrategy strategy;
  final Duration baseDelay;
  final int maxRetries;

  SmartRetryStrategy({
    required EnhancedHttpClient httpClient,
    this.strategy = RetryStrategy.exponential,
    this.baseDelay = const Duration(seconds: 1),
    this.maxRetries = 3,
  }) : _httpClient = httpClient;

  /// 执行带智能重试的请求
  ///
  /// [url] 请求 URL
  /// [method] HTTP 方法
  /// [headers] 自定义请求头
  /// [data] 请求体
  /// [enableAutoWebView] 失败时自动尝试 WebView（默认 true）
  /// [onRetry] 重试回调（返回当前尝试次数和原因）
  ///
  /// 返回 NetworkStrResponse
  /// 如果所有重试都失败，抛出最后一次的异常
  Future<NetworkStrResponse> executeWithRetry({
    required String url,
    String method = 'GET',
    Map<String, dynamic>? headers,
    dynamic data,
    bool enableAutoWebView = true,
    Function(int attempt, String reason)? onRetry,
  }) async {
    Exception? lastException;

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[SmartRetry] 尝试 ${attempt + 1}/$maxRetries: $url',
          );
        }

        // 根据尝试次数选择不同策略
        final response = await _executeAttempt(
          url: url,
          method: method,
          headers: headers,
          data: data,
          attempt: attempt,
        );

        // 成功，返回响应
        if (kDebugMode) {
          AppLogger.instance.info(
            '[SmartRetry] 成功 (尝试 ${attempt + 1}/$maxRetries): $url',
          );
        }

        return response;
      } on CloudflareBypassException catch (e) {
        lastException = e;

        if (kDebugMode) {
          AppLogger.instance.warning(
            '[SmartRetry] Cloudflare 挑战 (尝试 ${attempt + 1}/$maxRetries): ${e.url}',
          );
        }

        // 最后一次尝试：使用 WebView
        if (attempt == maxRetries - 1) {
          if (enableAutoWebView) {
            return await _tryWebViewBypass(url, method, headers, data);
          } else {
            // 不使用 WebView，直接抛出异常
            rethrow;
          }
        }

        // 回调通知
        onRetry?.call(attempt + 1, 'Cloudflare 挑战');

        // 等待后重试
        await _waitBeforeRetry(attempt);
      } catch (e) {
        lastException = e is Exception ? e : Exception(e.toString());

        if (kDebugMode) {
          AppLogger.instance.error(
            '[SmartRetry] 失败 (尝试 ${attempt + 1}/$maxRetries): $url',
            e,
          );
        }

        // 最后一次尝试
        if (attempt == maxRetries - 1) {
          rethrow;
        }

        // 回调通知
        onRetry?.call(attempt + 1, e.toString());

        // 等待后重试
        await _waitBeforeRetry(attempt);
      }
    }

    // 所有重试都失败，抛出最后一次的异常
    throw lastException ?? Exception('所有重试都失败');
  }

  /// 执行单次尝试
  Future<NetworkStrResponse> _executeAttempt({
    required String url,
    required String method,
    Map<String, dynamic>? headers,
    dynamic data,
    required int attempt,
  }) async {
    switch (attempt) {
      case 0:
        // 第一次：直接请求（基础反爬虫）
        return await _httpClient.request(
          url: url,
          method: method,
          headers: headers,
          data: data,
          enableAntiCrawler: false,
          enableCookieManagement: true,
          detectCloudflare: true,
        );

      case 1:
        // 第二次：增强反爬虫
        return await _httpClient.request(
          url: url,
          method: method,
          headers: headers,
          data: data,
          enableAntiCrawler: true,
          enableCookieManagement: true,
          detectCloudflare: true,
        );

      case 2:
        // HeadlessInAppWebView bypass removed — delegate through the
        // classified normal-WebView adapter (AdaptiveFetcher).
        try {
          final stringHeaders = headers?.map((k, v) => MapEntry(k, v.toString()));
          final result = await AdaptiveFetcher.instance.fetch(
            url: url,
            method: method,
            headers: stringHeaders,
            body: data,
            forceWebView: true,
          );
          return result.response;
        } on WebViewUnavailableException catch (e) {
          throw CloudflareBypassException(
            url: url,
            message: 'WebView unavailable: ${e.message}',
          );
        }

      default:
        // 不应该到达这里
        throw Exception('Invalid attempt number: $attempt');
    }
  }

  /// 使用 WebView 获取内容（最后的回退策略）
  Future<NetworkStrResponse> _tryWebViewBypass(
    String url,
    String method,
    Map<String, dynamic>? headers,
    dynamic data,
  ) async {
    if (kDebugMode) {
      AppLogger.instance.info('[SmartRetry] Delegating final WebView bypass to AdaptiveFetcher: $url');
    }

    try {
      final stringHeaders = headers?.map((k, v) => MapEntry(k, v.toString()));
      final result = await AdaptiveFetcher.instance.fetch(
        url: url,
        method: method,
        headers: stringHeaders,
        body: data,
        forceWebView: true,
      );
      return result.response;
    } on WebViewUnavailableException catch (e) {
      throw CloudflareBypassException(
        url: url,
        message: 'WebView unavailable: ${e.message}',
      );
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[SmartRetry] AdaptiveFetcher WebView bypass exception', e);
      }
      rethrow;
    }
  }

  /// 计算重试前的等待时间
  Future<void> _waitBeforeRetry(int attempt) async {
    final delay = _calculateDelay(attempt);

    if (kDebugMode) {
      AppLogger.instance.debug('[SmartRetry] 等待 ${delay.inMilliseconds}ms 后重试');
    }

    await Future.delayed(delay);
  }

  /// 根据策略计算延迟时间
  Duration _calculateDelay(int attempt) {
    switch (strategy) {
      case RetryStrategy.exponential:
        // 指数退避：1s, 2s, 4s, 8s...
        final multiplier = math.pow(2, attempt).toInt();
        return baseDelay * multiplier;

      case RetryStrategy.fixed:
        // 固定延迟
        return baseDelay;

      case RetryStrategy.linear:
        // 线性增长：1s, 2s, 3s, 4s...
        return baseDelay * (attempt + 1);
    }
  }

  /// 快速请求（无重试）
  Future<NetworkStrResponse> executeQuick({
    required String url,
    String method = 'GET',
    Map<String, dynamic>? headers,
    dynamic data,
  }) async {
    return await _httpClient.request(
      url: url,
      method: method,
      headers: headers,
      data: data,
      enableAntiCrawler: true,
      enableCookieManagement: true,
      detectCloudflare: true,
    );
  }
}

/// 自适应重试策略
///
/// 根据历史成功率动态调整重试策略
class AdaptiveRetryStrategy extends SmartRetryStrategy {
  final Map<String, DomainStats> _domainStats = {};

  AdaptiveRetryStrategy({
    required super.httpClient,
    super.strategy,
    super.baseDelay,
    super.maxRetries,
  });

  @override
  Future<NetworkStrResponse> executeWithRetry({
    required String url,
    String method = 'GET',
    Map<String, dynamic>? headers,
    dynamic data,
    bool enableAutoWebView = true,
    Function(int attempt, String reason)? onRetry,
  }) async {
    final domain = Uri.parse(url).host;
    final stats = _domainStats.putIfAbsent(domain, () => DomainStats());

    try {
      final response = await super.executeWithRetry(
        url: url,
        method: method,
        headers: headers,
        data: data,
        enableAutoWebView: enableAutoWebView,
        onRetry: onRetry,
      );

      // 记录成功
      stats.recordSuccess();
      return response;
    } catch (e) {
      // 记录失败
      stats.recordFailure();
      rethrow;
    }
  }

  /// 获取域名统计信息
  DomainStats? getStats(String domain) => _domainStats[domain];

  /// 判断域名是否需要更激进的策略
  bool shouldUseAggressiveStrategy(String domain) {
    final stats = _domainStats[domain];
    if (stats == null) return false;

    // 成功率低于 50% 时使用更激进的策略
    return stats.successRate < 0.5;
  }
}

/// 域名统计信息
class DomainStats {
  int successCount = 0;
  int failureCount = 0;
  DateTime lastAccess = DateTime.now();

  void recordSuccess() {
    successCount++;
    lastAccess = DateTime.now();
  }

  void recordFailure() {
    failureCount++;
    lastAccess = DateTime.now();
  }

  double get successRate {
    final total = successCount + failureCount;
    return total > 0 ? successCount / total : 1.0;
  }

  int get totalRequests => successCount + failureCount;
}
