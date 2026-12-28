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
    if (health != null && health.isDisabled) {
      final errorMsg = '书源已被自动禁用: ${health.disabledReason}';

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

    final startTime = DateTime.now();
    int? statusCode;
    String? errorType;

    try {
      final response = await _fetchService.fetchPageWithAntiBot(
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
      );

      if (token?.cancelError case final cancelled?) throw cancelled;
      statusCode = response.statusCode;

      // 3. 记录成功
      final responseTime = DateTime.now().difference(startTime).inMilliseconds;

      _healthMonitor.recordResult(
        sourceId: sourceId,
        sourceName: source.bookSourceName,
        success: true,
        responseTime: responseTime,
      );

      _analytics.logRequest(
        sourceId: sourceId,
        sourceName: source.bookSourceName,
        url: originalUrl,
        success: true,
        statusCode: statusCode,
        responseTime: responseTime,
        usedWebView: response.usedWebView,
      );

      return response;
    } catch (e) {
      if (isExpectedRequestCancellation(token?.cancelError ?? e)) {
        rethrow;
      }

      // 4. 识别错误类型
      if (e.toString().contains('cloudflare') ||
          e.toString().contains('Cloudflare')) {
        errorType = 'cloudflare';
      } else if (isDeadlineCancellation(e) ||
          e.toString().contains('timeout') ||
          e.toString().contains('Timeout')) {
        errorType = 'timeout';
      } else if (e.toString().contains('network') ||
          e.toString().contains('Network')) {
        errorType = 'network';
      } else if (e.toString().contains('login') ||
          e.toString().contains('Login')) {
        errorType = 'login';
      } else {
        errorType = 'unknown';
      }

      // 5. 记录失败
      final responseTime = DateTime.now().difference(startTime).inMilliseconds;

      _healthMonitor.recordResult(
        sourceId: sourceId,
        sourceName: source.bookSourceName,
        success: false,
        errorType: errorType,
      );

      _analytics.logRequest(
        sourceId: sourceId,
        sourceName: source.bookSourceName,
        url: originalUrl,
        success: false,
        statusCode: statusCode,
        errorType: errorType,
        responseTime: responseTime,
      );

      AppLogger.instance.error(
        '[EnhancedFetchService] 抓取失败: ${source.bookSourceName} ($errorType)',
        e,
      );

      rethrow;
    }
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
    _healthMonitor.resetAll();
    await _analytics.clear();
    _ultimateClient.resetAll();

    AppLogger.instance.info('[EnhancedFetchService] 所有统计已重置');
  }
}
