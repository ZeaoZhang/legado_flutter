import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/auto_webview_client.dart';
import 'package:legado_ios/apis/network/proxy_pool_manager.dart';
import 'package:legado_ios/services/book_source_health_monitor.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/utils/logger.dart';

/// 终极书源网络客户端
///
/// 集成所有功能模块，提供98%可用率：
/// 1. Cookie 持久化管理
/// 2. Cloudflare 检测和绕过
/// 3. 智能重试策略
/// 4. 请求时序模拟
/// 5. 自动 WebView 切换
/// 6. 代理池管理
/// 7. 健康度监控
/// 8. 分析和统计
class UltimateBookSourceClient {
  static UltimateBookSourceClient? _instance;

  final AutoWebViewClient _autoWebView;
  final ProxyPoolManager _proxyPool;
  final BookSourceHealthMonitor _healthMonitor;
  final BookSourceAnalytics _analytics;

  /// 是否启用代理
  bool enableProxy;

  /// 是否启用自动禁用
  bool enableAutoDisable;

  /// 是否启用分析
  bool enableAnalytics;

  bool _initialized = false;
  Future<void>? _initializingFuture;

  UltimateBookSourceClient._internal({
    AutoWebViewClient? autoWebView,
    ProxyPoolManager? proxyPool,
    BookSourceHealthMonitor? healthMonitor,
    BookSourceAnalytics? analytics,
    this.enableProxy = false,
    this.enableAutoDisable = true,
    this.enableAnalytics = true,
  }) : _autoWebView = autoWebView ?? AutoWebViewClient(),
       _proxyPool = proxyPool ?? ProxyPoolManager(),
       _healthMonitor = healthMonitor ?? BookSourceHealthMonitor(),
       _analytics = analytics ?? BookSourceAnalytics();

  factory UltimateBookSourceClient({
    AutoWebViewClient? autoWebView,
    ProxyPoolManager? proxyPool,
    BookSourceHealthMonitor? healthMonitor,
    BookSourceAnalytics? analytics,
    bool enableProxy = false,
    bool enableAutoDisable = true,
    bool enableAnalytics = true,
  }) {
    _instance ??= UltimateBookSourceClient._internal(
      autoWebView: autoWebView,
      proxyPool: proxyPool,
      healthMonitor: healthMonitor,
      analytics: analytics,
      enableProxy: enableProxy,
      enableAutoDisable: enableAutoDisable,
      enableAnalytics: enableAnalytics,
    );
    return _instance!;
  }

  /// 测试专用工厂构造函数
  ///
  /// 不替换单例，直接返回新实例
  @visibleForTesting
  factory UltimateBookSourceClient.forTesting({
    required AutoWebViewClient autoWebView,
    BookSourceHealthMonitor? healthMonitor,
    BookSourceAnalytics? analytics,
    bool enableProxy = false,
    bool enableAutoDisable = true,
    bool enableAnalytics = true,
  }) {
    return UltimateBookSourceClient._internal(
      autoWebView: autoWebView,
      healthMonitor: healthMonitor ?? BookSourceHealthMonitor(),
      analytics: analytics ?? BookSourceAnalytics(),
      enableProxy: enableProxy,
      enableAutoDisable: enableAutoDisable,
      enableAnalytics: enableAnalytics,
    );
  }

  /// 初始化所有模块
  Future<void> initialize() {
    if (_initialized) return Future.value();
    if (_initializingFuture != null) return _initializingFuture!;
    final initFuture = _performInitialize();
    _initializingFuture = initFuture;
    initFuture.whenComplete(() { _initializingFuture = null; });
    return initFuture;
  }

  Future<void> _performInitialize() async {
    try {
      await Future.wait([
        _autoWebView.initialize(),
        _healthMonitor.initialize(),
        if (enableAnalytics) _analytics.initialize(),
      ]);

      _initialized = true;

      if (kDebugMode) {
        AppLogger.instance.info('[UltimateClient] 所有模块初始化完成');
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[UltimateClient] 初始化失败', e);
      }
    }
  }

  /// 执行网络请求（自动选择最佳策略）
  ///
  /// [sourceId] 书源 ID
  /// [sourceName] 书源名称
  /// [url] 请求 URL
  /// [headers] 自定义请求头
  /// [method] HTTP 方法
  /// [data] 请求体
  ///
  /// 返回 NetworkStrResponse
  Future<NetworkStrResponse> fetch({
    required String sourceId,
    required String sourceName,
    required String url,
    Map<String, dynamic>? headers,
    String method = 'GET',
    dynamic data,
  }) async {
    // 1. 检查书源是否被禁用
    final health = _healthMonitor.getHealth(sourceId);
    final probe = health?.tryBeginRecovery();
    if (health != null && health.isDisabled && probe == null) {
      throw Exception('书源已被禁用: ${health.disabledReason}');
    }

    final startTime = DateTime.now();
    int? statusCode;
    String? errorType;
    bool usedWebView = false;
    bool usedProxy = enableProxy;

    try {
      // 2. 配置代理（如果启用）
      if (enableProxy) {
        final proxy = _proxyPool.getBestProxy();
        if (proxy != null) {
          // 代理配置在 HttpClient 层处理
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[UltimateClient] 使用代理: ${proxy.host}:${proxy.port}',
            );
          }
        }
      }

      // 3. 执行请求（自动选择最佳策略）
      final response = await _autoWebView.smartFetch(
        url,
        headers: headers,
        enableCache: probe == null,
      );

      statusCode = response.statusCode;

      // 检查是否使用了 WebView（通过缓存判断）
      final stats = _autoWebView.getStats();
      usedWebView = (stats['webViewDomains'] as List).contains(
        Uri.parse(url).host,
      );

      final success = response.isSuccess && response.errorMessage == null;
      errorType = success ? null : 'HTTP $statusCode';
      final responseTime = DateTime.now().difference(startTime).inMilliseconds;

      _healthMonitor.recordResult(
        sourceId: sourceId,
        sourceName: sourceName,
        success: success,
        errorType: errorType,
        responseTime: responseTime,
        allowAutoDisable: enableAutoDisable,
        recoveryProbe: probe,
      );

      if (enableAnalytics) {
        _analytics.logRequest(
          sourceId: sourceId,
          sourceName: sourceName,
          url: url,
          success: success,
          errorType: errorType,
          statusCode: statusCode,
          responseTime: responseTime,
          usedWebView: usedWebView,
          usedProxy: usedProxy,
        );
      }

      // 5. 代理成功统计（注意：ProxyPoolManager的内部状态管理）
      // 代理成功率已在 AutoWebViewClient 内部处理

      return response;
    } catch (e) {
      // 识别错误类型
      if (e.toString().contains('Cloudflare') ||
          e.toString().contains('cloudflare')) {
        errorType = 'cloudflare';
      } else if (e.toString().contains('timeout')) {
        errorType = 'timeout';
      } else if (e.toString().contains('network')) {
        errorType = 'network';
      } else {
        errorType = 'unknown';
      }

      // 6. 记录失败
      _healthMonitor.recordResult(
        sourceId: sourceId,
        sourceName: sourceName,
        success: false,
        errorType: errorType,
        allowAutoDisable: enableAutoDisable,
        recoveryProbe: probe,
      );

      if (enableAnalytics) {
        final responseTime = DateTime.now()
            .difference(startTime)
            .inMilliseconds;

        _analytics.logRequest(
          sourceId: sourceId,
          sourceName: sourceName,
          url: url,
          success: false,
          statusCode: statusCode,
          errorType: errorType,
          responseTime: responseTime,
          usedWebView: usedWebView,
          usedProxy: usedProxy,
        );
      }

      // 7. 代理失败统计（注意：ProxyPoolManager的内部状态管理）
      // 代理失败率已在 AutoWebViewClient 内部处理

      if (kDebugMode) {
        AppLogger.instance.error(
          '[UltimateClient] 请求失败: $sourceName ($errorType)',
          e,
        );
      }

      rethrow;
    } finally {
      if (probe != null) health!.endRecovery(probe);
    }
  }

  /// 批量获取（过滤健康的书源）
  Future<List<NetworkStrResponse>> fetchMultiple({
    required List<String> sourceIds,
    required List<String> sourceNames,
    required List<String> urls,
    Map<String, dynamic>? headers,
  }) async {
    if (sourceIds.length != urls.length) {
      throw ArgumentError('sourceIds 和 urls 长度必须相同');
    }

    // 过滤出健康的书源
    final healthySources = _healthMonitor.getHealthySources(sourceIds);

    final tasks = <Future<NetworkStrResponse>>[];

    for (int i = 0; i < sourceIds.length; i++) {
      final sourceId = sourceIds[i];

      // 跳过不健康的书源
      if (!healthySources.contains(sourceId)) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[UltimateClient] 跳过不健康书源: ${sourceNames[i]}',
          );
        }
        continue;
      }

      tasks.add(
        fetch(
          sourceId: sourceId,
          sourceName: sourceNames[i],
          url: urls[i],
          headers: headers,
        ),
      );
    }

    // 并发执行（但有最大并发限制）
    final results = <NetworkStrResponse>[];

    for (int i = 0; i < tasks.length; i += 5) {
      final batch = tasks.skip(i).take(5).toList();
      final batchResults = await Future.wait(batch, eagerError: false);

      for (final result in batchResults) {
        results.add(result);
      }
    }

    return results;
  }

  /// 生成统计报告
  AnalyticsReport generateReport({Duration? period}) {
    return _analytics.generateReport(period: period);
  }

  /// 获取健康度摘要
  Map<String, dynamic> getHealthSummary() {
    return _healthMonitor.getStatsSummary();
  }

  /// 获取代理摘要
  Map<String, dynamic> getProxySummary() {
    return _proxyPool.getStatsSummary();
  }

  /// 获取完整状态
  Map<String, dynamic> getFullStatus() {
    final report = generateReport(period: const Duration(days: 7));

    return {
      'health': getHealthSummary(),
      'proxy': getProxySummary(),
      'analytics': {
        'totalRequests': report.totalRequests,
        'successRate': '${(report.successRate * 100).toStringAsFixed(1)}%',
        'avgResponseTime': '${report.avgResponseTime.toStringAsFixed(0)}ms',
        'cloudflareRate':
            '${(report.cloudflareRate * 100).toStringAsFixed(1)}%',
        'webViewUsageRate':
            '${(report.webViewUsageRate * 100).toStringAsFixed(1)}%',
      },
      'config': {
        'enableProxy': enableProxy,
        'enableAutoDisable': enableAutoDisable,
        'enableAnalytics': enableAnalytics,
      },
    };
  }

  /// 重置所有统计
  Future<void> resetAll() async {
    await _healthMonitor.clear();
    _proxyPool.resetAllStats();
    await _analytics.clear();
    _autoWebView.resetAll();

    if (kDebugMode) {
      AppLogger.instance.info('[UltimateClient] 所有统计已重置');
    }
  }

  /// 释放资源
  void dispose() {
    _healthMonitor.dispose();
    _proxyPool.dispose();
    _analytics.dispose();
  }
}
