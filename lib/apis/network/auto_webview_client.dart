import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/enhanced_http_client.dart';
import 'package:legado_ios/apis/network/smart_retry_strategy.dart';
import 'package:legado_ios/apis/network/request_sequencer.dart';
import 'package:legado_ios/apis/network/enhanced_http_headers.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/utils/logger.dart';

/// 自动 WebView 客户端
///
/// 功能：
/// 1. 自动检测需要 WebView 的场景
/// 2. 无缝切换 HTTP 和 WebView
/// 3. 智能缓存 WebView 结果
/// 4. 自适应策略选择
class AutoWebViewClient {
  final EnhancedHttpClient _httpClient;
  late final SmartRetryStrategy _retryStrategy;
  final RequestSequencer _sequencer = RequestSequencer();

  /// 域名 -> 连续 Cloudflare 失败次数
  final Map<String, int> _cloudflareFailures = {};

  /// 域名 -> 是否应该直接使用 WebView
  final Map<String, bool> _shouldUseWebView = {};

  /// WebView 缓存（域名 -> HTML内容）
  final Map<String, _WebViewCache> _webViewCache = {};

  /// 缓存有效期（默认5分钟）
  final Duration cacheExpiry;

  /// Cloudflare 触发阈值（连续失败N次后直接用WebView）
  final int cloudflareThreshold;

  AutoWebViewClient({
    EnhancedHttpClient? httpClient,
    this.cacheExpiry = const Duration(minutes: 5),
    this.cloudflareThreshold = 3,
  }) : _httpClient = httpClient ?? EnhancedHttpClient() {
    _retryStrategy = SmartRetryStrategy(httpClient: _httpClient);
  }

  /// 初始化
  Future<void> initialize() async {
    await _httpClient.initialize();
  }

  /// 智能获取内容（自动选择最佳策略）
  ///
  /// [url] 请求 URL
  /// [headers] 自定义请求头
  /// [forceWebView] 强制使用 WebView
  /// [enableCache] 启用 WebView 缓存
  ///
  /// 返回 NetworkStrResponse
  Future<NetworkStrResponse> smartFetch(
    String url, {
    Map<String, dynamic>? headers,
    bool forceWebView = false,
    bool enableCache = true,
  }) async {
    final requestId = DateTime.now().millisecondsSinceEpoch
        .toString()
        .substring(8);
    final startTime = DateTime.now();
    final domain = Uri.parse(url).host;

    AppLogger.instance.info(
      '[WEBVIEW][$requestId] ========== smartFetch 开始 ==========',
    );
    AppLogger.instance.info(
      '[WEBVIEW][$requestId] URL: ${url.length > 80 ? '${url.substring(0, 80)}...' : url}',
    );
    AppLogger.instance.debug(
      '[WEBVIEW][$requestId] 域名: $domain, forceWebView: $forceWebView, enableCache: $enableCache',
    );
    AppLogger.instance.debug(
      '[WEBVIEW][$requestId] 域名历史 - Cloudflare失败次数: ${_cloudflareFailures[domain] ?? 0}, 已标记WebView: ${_shouldUseWebView[domain] ?? false}',
    );

    // 1. 检查是否应该直接使用 WebView
    if (forceWebView || _shouldUseWebView[domain] == true) {
      AppLogger.instance.info(
        '[WEBVIEW][$requestId] ➡️ 策略: 直接使用 WebView (forceWebView=$forceWebView, 域名标记=${_shouldUseWebView[domain]})',
      );
      return await _fetchWithWebView(
        url,
        headers: headers,
        enableCache: enableCache,
        requestId: requestId,
        startTime: startTime,
      );
    }

    // 2. 检查 WebView 缓存
    if (enableCache) {
      final cached = _getFromCache(url);
      if (cached != null) {
        final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
        AppLogger.instance.info(
          '[WEBVIEW][$requestId] ✅ 缓存命中 (${elapsedMs}ms, ${cached.body?.length ?? 0}字符)',
        );
        return cached;
      }
    }

    // 3. 尝试 HTTP 请求（带智能重试）
    AppLogger.instance.info('[WEBVIEW][$requestId] ➡️ 策略: 先尝试 HTTP 请求');

    try {
      // 模拟真实用户时序
      await _sequencer.waitBeforeRequest();

      // 生成完整请求头
      String? referer = _sequencer.getReferer(url);
      final enhancedHeaders = EnhancedHttpHeaders.getCompleteHeaders(
        url: url,
        referer: referer,
      );

      if (headers != null) {
        // 转换 Map<String, dynamic> 到 Map<String, String>
        headers.forEach((key, value) {
          enhancedHeaders[key] = value.toString();
        });
      }

      // 执行请求
      AppLogger.instance.debug('[WEBVIEW][$requestId] 执行 HTTP 请求...');
      final response = await _retryStrategy.executeWithRetry(
        url: url,
        headers: enhancedHeaders,
        enableAutoWebView: false, // 我们自己处理 WebView
      );

      // HTTP 成功，重置失败计数
      _cloudflareFailures[domain] = 0;
      final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      AppLogger.instance.info(
        '[WEBVIEW][$requestId] ✅ HTTP 成功 (${elapsedMs}ms, ${response.body?.length ?? 0}字符)',
      );

      return response;
    } on CloudflareBypassException catch (_) {
      // 4. 检测到 Cloudflare，增加失败计数
      _cloudflareFailures[domain] = (_cloudflareFailures[domain] ?? 0) + 1;

      AppLogger.instance.warning(
        '[WEBVIEW][$requestId] ⚠️ 检测到 Cloudflare 挑战 (连续失败: ${_cloudflareFailures[domain]}/$cloudflareThreshold)',
      );

      // 5. 达到阈值，标记为应该直接使用 WebView
      if (_cloudflareFailures[domain]! >= cloudflareThreshold) {
        _shouldUseWebView[domain] = true;
        AppLogger.instance.info(
          '[WEBVIEW][$requestId] 域名 $domain 已标记为永久 WebView 模式',
        );
      }

      // HeadlessInAppWebView bypass removed — Cloudflare scenarios
      // now delegate through the classified normal-WebView adapter
      // (AdaptiveFetcher.fetch with forceWebView: true) via _fetchWithWebView.
      AppLogger.instance.info(
        '[WEBVIEW][$requestId] Cloudflare detected — delegating to AdaptiveFetcher WebView...',
      );
      return await _fetchWithWebView(
        url,
        headers: headers,
        enableCache: enableCache,
        requestId: requestId,
        startTime: startTime,
      );
    } catch (e) {
      final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      AppLogger.instance.error(
        '[WEBVIEW][$requestId] ❌ HTTP 请求失败 (${elapsedMs}ms): $e',
      );

      // 其他异常，尝试 WebView 回退
      AppLogger.instance.info('[WEBVIEW][$requestId] 回退到 WebView...');
      return await _fetchWithWebView(
        url,
        headers: headers,
        enableCache: enableCache,
        requestId: requestId,
        startTime: startTime,
      );
    }
  }
  /// 使用 WebView 获取内容
  ///
  /// 委托至 [AdaptiveFetcher.fetch] 的 WebView 路径，
  /// 复用其进程级能力缓存和类型化异常。
  Future<NetworkStrResponse> _fetchWithWebView(
    String url, {
    Map<String, dynamic>? headers,
    bool enableCache = true,
    String? requestId,
    DateTime? startTime,
  }) async {
    final reqId =
        requestId ??
        DateTime.now().millisecondsSinceEpoch.toString().substring(8);
    final start = startTime ?? DateTime.now();

    AppLogger.instance.info('[WEBVIEW][$reqId] 🌐 委托 AdaptiveFetcher WebView 加载...');

    try {
      // 构建规范化的 headers map
      final Map<String, String>? normalizedHeaders;
      if (headers != null && headers.isNotEmpty) {
        normalizedHeaders = headers.map((k, v) => MapEntry(k, v.toString()));
      } else {
        normalizedHeaders = null;
      }

      final result = await AdaptiveFetcher.instance.fetch(
        url: url,
        headers: normalizedHeaders,
        forceWebView: true,
        timeout: const Duration(seconds: 60),
      );

      final elapsedMs = DateTime.now().difference(start).inMilliseconds;
      AppLogger.instance.info(
        '[WEBVIEW][$reqId] ✅ AdaptiveFetcher WebView 完成 (${elapsedMs}ms, ${result.response.body?.length ?? 0}字符)',
      );

      // 缓存结果
      if (enableCache) {
        _addToCache(url, result.response);
        AppLogger.instance.debug('[WEBVIEW][$reqId] 结果已缓存');
      }

      return result.response;
    } on WebViewUnavailableException catch (e) {
      final elapsedMs = DateTime.now().difference(start).inMilliseconds;
      AppLogger.instance.error(
        '[WEBVIEW][$reqId] ❌ WebView 不可用 (${elapsedMs}ms): $e',
      );
      rethrow;
    } catch (e) {
      final elapsedMs = DateTime.now().difference(start).inMilliseconds;
      AppLogger.instance.error(
        '[WEBVIEW][$reqId] ❌ WebView 获取失败 (${elapsedMs}ms): $e',
      );
      rethrow;
    }
  }

  /// 添加到缓存
  void _addToCache(String url, NetworkStrResponse response) {
    _webViewCache[url] = _WebViewCache(
      response: response,
      cachedAt: DateTime.now(),
    );

    if (kDebugMode) {
      AppLogger.instance.debug('[AutoWebView] 缓存 WebView 结果: $url');
    }
  }

  /// 从缓存获取
  NetworkStrResponse? _getFromCache(String url) {
    final cached = _webViewCache[url];

    if (cached != null) {
      final age = DateTime.now().difference(cached.cachedAt);

      if (age < cacheExpiry) {
        return cached.response;
      } else {
        // 过期，移除
        _webViewCache.remove(url);
      }
    }

    return null;
  }

  /// 清除缓存
  void clearCache() {
    _webViewCache.clear();

    if (kDebugMode) {
      AppLogger.instance.info('[AutoWebView] 缓存已清除');
    }
  }

  /// 重置域名策略
  void resetDomain(String domain) {
    _cloudflareFailures.remove(domain);
    _shouldUseWebView.remove(domain);

    if (kDebugMode) {
      AppLogger.instance.info('[AutoWebView] 重置域名策略: $domain');
    }
  }

  /// 重置所有策略
  void resetAll() {
    _cloudflareFailures.clear();
    _shouldUseWebView.clear();
    clearCache();

    if (kDebugMode) {
      AppLogger.instance.info('[AutoWebView] 所有策略已重置');
    }
  }

  /// 获取统计信息
  Map<String, dynamic> getStats() {
    return {
      'cloudflareFailures': Map.from(_cloudflareFailures),
      'webViewDomains': _shouldUseWebView.keys.toList(),
      'cacheSize': _webViewCache.length,
    };
  }
}

/// WebView 缓存项
class _WebViewCache {
  final NetworkStrResponse response;
  final DateTime cachedAt;

  _WebViewCache({required this.response, required this.cachedAt});
}
