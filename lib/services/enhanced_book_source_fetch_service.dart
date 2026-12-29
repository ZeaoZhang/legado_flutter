import 'dart:async';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/network/request_cancellation.dart';
import 'package:legado_ios/apis/network/ultimate_book_source_client.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/services/book_source_fetch_service.dart';
import 'package:legado_ios/services/book_source_health_monitor.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/utils/logger.dart';

/// 增强型书源抓取服务（集成98%方案）
///
/// 在原有 BookSourceFetchService 基础上增加：
/// 1. 健康度监控
/// 2. 统计分析
/// 3. 自动禁用
/// 4. 完整日志
class EnhancedBookSourceFetchService {
  static final EnhancedBookSourceFetchService _instance =
      EnhancedBookSourceFetchService._internal();

  static EnhancedBookSourceFetchService get instance => _instance;

  final BookSourceFetchService _fetchService = BookSourceFetchService.instance;
  final UltimateBookSourceClient _ultimateClient = UltimateBookSourceClient();
  final BookSourceHealthMonitor _healthMonitor = BookSourceHealthMonitor();
  final BookSourceAnalytics _analytics = BookSourceAnalytics();

  bool _initialized = false;
  Future<void>? _initializingFuture;

  EnhancedBookSourceFetchService._internal();

  /// 初始化所有模块
  Future<void> initialize() {
    if (_initialized) return Future.value();
    if (_initializingFuture != null) return _initializingFuture!;
    final initFuture = _performInitialize();
    _initializingFuture = initFuture;
    initFuture.whenComplete(() {
      _initializingFuture = null;
    });
    return initFuture;
  }

  Future<void> _performInitialize() async {
    await _ultimateClient.initialize();
    _initialized = true;
    AppLogger.instance.info('[EnhancedFetchService] 所有模块初始化完成');
  }

  /// 增强版页面抓取（集成健康度和统计）
  ///
  /// 在原有功能基础上增加：
  /// - 请求前检查健康度
  /// - 请求后记录统计
  /// - 自动禁用失败书源
  Future<NetworkStrResponse> fetchPageWithFullEnhancement({
    required BookSource source,
    required String originalUrl,
    required String baseUrl,
    Map<String, dynamic>? variables,
    Map<String, String>? headers,
    bool isExplore = false,
    bool enableCookieJar = true,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
    BookSourceRequestContext? requestContext,
  }) async {
    final token = requestContext?.cancelToken ?? cancelToken;
    // 确保已初始化
    if (!_initialized) {
      await initialize();
    }
    if (token?.cancelError case final cancelled?) throw cancelled;

    // 1. 检查书源健康度（使用 bookSourceUrl 作为唯一标识）
    final sourceId = source.bookSourceUrl;
    final health = _healthMonitor.getHealth(sourceId);
    final probe = health?.tryBeginRecovery();
    if (health != null && health.isDisabled && probe == null) {
      final errorMsg = '书源已被禁用: ${health.disabledReason}';

      AppLogger.instance.warning('[EnhancedFetchService] $errorMsg');

      // 记录统计
      _analytics.logRequest(
        sourceId: sourceId,
        sourceName: source.bookSourceName,
        url: originalUrl,
        success: false,
        errorType: 'disabled',
      );

      throw Exception(errorMsg);
    }

    try {
      return await _observe(
        source,
        originalUrl,
        () => _fetchService.fetchPageWithAntiBot(
          source: source,
          originalUrl: originalUrl,
          baseUrl: baseUrl,
          variables: variables,
          headers: headers,
          isExplore: isExplore,
          enableCookieJar: enableCookieJar,
          timeout: timeout,
          cancelToken: token,
          requestContext: requestContext,
        ),
        cancelToken: token,
        recoveryProbe: probe,
      );
    } finally {
      if (probe != null) health!.endRecovery(probe);
    }
  }

  /// Measure page requests at their actual transport boundary. A canceled
  /// navigation is neither a successful response nor a source failure.
  Future<T> observe<T>(
    BookSource source,
    String url,
    Future<T> Function() send, {
    CancelToken? cancelToken,
    bool webView = false,
  }) => _observe(source, url, send, cancelToken: cancelToken, webView: webView);

  Future<T> _observe<T>(
    BookSource source,
    String url,
    Future<T> Function() send, {
    CancelToken? cancelToken,
    bool webView = false,
    Object? recoveryProbe,
  }) async {
    if (url.trimLeft().startsWith('data:')) return send();
    await initialize();
    if (cancelToken?.cancelError case final cancelled?) throw cancelled;
    final timer = Stopwatch()..start();

    void record({
      int? status,
      String? error,
      bool usedWebView = false,
      bool usedProxy = false,
    }) {
      final elapsed = timer.elapsedMilliseconds;
      _healthMonitor.recordResult(
        sourceId: source.bookSourceUrl,
        sourceName: source.bookSourceName,
        success: error == null,
        responseTime: elapsed,
        errorType: error,
        recoveryProbe: recoveryProbe,
      );
      _analytics.logRequest(
        sourceId: source.bookSourceUrl,
        sourceName: source.bookSourceName,
        url: url,
        success: error == null,
        statusCode: status,
        errorType: error,
        responseTime: elapsed,
        usedWebView: webView || usedWebView,
        usedProxy: usedProxy,
      );
    }

    final T result;
    try {
      result = await send();
      if (cancelToken?.cancelError case final cancelled?) throw cancelled;
    } catch (error) {
      if (!isExpectedRequestCancellation(cancelToken?.cancelError ?? error)) {
        final status = error is DioException
            ? error.response?.statusCode
            : null;
        record(status: status, error: _failureType(error, status));
      }
      rethrow;
    }

    final raw = switch (result) {
      NetworkStrResponse response => response.raw,
      Response response => response,
      _ => null,
    };
    final status = raw?.statusCode;
    final failed = switch (result) {
      NetworkStrResponse response =>
        !response.isSuccess || response.errorMessage != null,
      Response _ => status == null || status < 200 || status >= 400,
      String html => html.trim().isEmpty,
      _ => true,
    };
    record(
      status: status ?? (webView && !failed ? 200 : null),
      error: failed
          ? _failureType(
              result is NetworkStrResponse ? result.error : null,
              status,
            )
          : null,
      usedWebView: result is NetworkStrResponse && result.usedWebView,
      usedProxy: raw?.extra['usedProxy'] == true,
    );
    return result;
  }

  String _failureType(Object? error, int? status) {
    final message = error.toString().toLowerCase();
    if (message.contains('cloudflare')) return 'cloudflare';
    if (isDeadlineCancellation(error) || message.contains('timeout')) {
      return 'timeout';
    }
    if (status == 401 || message.contains('login')) return 'login';
    if (status != null && (status < 200 || status >= 400)) {
      return 'HTTP $status';
    }
    if (error is DioException || message.contains('network')) return 'network';
    return 'unknown';
  }

  /// 获取健康度监控器
  BookSourceHealthMonitor get healthMonitor => _healthMonitor;

  /// 获取统计服务
  BookSourceAnalytics get analytics => _analytics;

  /// 获取终极客户端
  UltimateBookSourceClient get ultimateClient => _ultimateClient;

  /// 生成统计报告
  AnalyticsReport generateReport({Duration? period}) {
    return _analytics.generateReport(period: period);
  }

  /// 获取健康度摘要
  Map<String, dynamic> getHealthSummary() {
    return _healthMonitor.getStatsSummary();
  }

  /// 重置所有统计
  Future<void> resetAll() async {
    await initialize();
    await _ultimateClient.resetAll();

    AppLogger.instance.info('[EnhancedFetchService] 所有统计已重置');
  }
}
