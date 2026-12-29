import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/utils/logger.dart';

/// 请求事件
class RequestEvent {
  final String sourceId;
  final String sourceName;
  final String url;
  final bool success;
  final int? statusCode;
  final String? errorType;
  final int? responseTime;
  final bool usedWebView;
  final bool usedProxy;
  final bool usedCache;
  final bool isCacheLookup;
  final DateTime timestamp;

  RequestEvent({
    required this.sourceId,
    required this.sourceName,
    required this.url,
    required this.success,
    this.statusCode,
    this.errorType,
    this.responseTime,
    this.usedWebView = false,
    this.usedProxy = false,
    this.usedCache = false,
    this.isCacheLookup = false,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() {
    return {
      'sourceId': sourceId,
      'sourceName': sourceName,
      'url': url,
      'success': success,
      'statusCode': statusCode,
      'errorType': errorType,
      'responseTime': responseTime,
      'usedWebView': usedWebView,
      'usedProxy': usedProxy,
      'usedCache': usedCache,
      if (isCacheLookup) 'isCacheLookup': true,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  factory RequestEvent.fromJson(Map<String, dynamic> json) {
    return RequestEvent(
      sourceId: json['sourceId'],
      sourceName: json['sourceName'],
      url: json['url'],
      success: json['success'],
      statusCode: json['statusCode'],
      errorType: json['errorType'],
      responseTime: json['responseTime'],
      usedWebView: json['usedWebView'] ?? false,
      usedProxy: json['usedProxy'] ?? false,
      usedCache: json['usedCache'] ?? false,
      isCacheLookup: json['isCacheLookup'] ?? false,
      timestamp: DateTime.parse(json['timestamp']),
    );
  }
}

/// 分析报告
class AnalyticsReport {
  final int totalRequests;
  final double successRate;
  final double avgResponseTime;
  final double cloudflareRate;
  final double webViewUsageRate;
  final double proxyUsageRate;
  final double cacheHitRate;
  final int cacheLookups;
  final List<String> topFailingSources;
  final Map<String, int> errorTypeDistribution;
  final DateTime generatedAt;

  AnalyticsReport({
    required this.totalRequests,
    required this.successRate,
    required this.avgResponseTime,
    required this.cloudflareRate,
    required this.webViewUsageRate,
    required this.proxyUsageRate,
    required this.cacheHitRate,
    this.cacheLookups = 0,
    required this.topFailingSources,
    required this.errorTypeDistribution,
    required this.generatedAt,
  });

  @override
  String toString() {
    return '''
=== 书源分析报告 ===
生成时间: ${generatedAt.toString()}

总体统计:
- 总请求数: $totalRequests
- 成功率: ${(successRate * 100).toStringAsFixed(1)}%
- 平均响应时间: ${avgResponseTime.toStringAsFixed(0)}ms

技术统计:
- Cloudflare 触发率: ${(cloudflareRate * 100).toStringAsFixed(1)}%
- WebView 使用率: ${(webViewUsageRate * 100).toStringAsFixed(1)}%
- 代理使用率: ${(proxyUsageRate * 100).toStringAsFixed(1)}%
- 章节缓存命中率 ${cacheLookups == 0 ? '暂无数据' : '${(cacheHitRate * 100).toStringAsFixed(1)}%（$cacheLookups 次查询）'}

失败最多的书源:
${topFailingSources.take(10).map((s) => '- $s').join('\n')}

错误类型分布:
${errorTypeDistribution.entries.map((e) => '- ${e.key}: ${e.value}次').join('\n')}
''';
  }
}

/// 书源分析服务
///
/// 功能：
/// 1. 记录所有请求事件
/// 2. 生成统计报告
/// 3. 分析失败原因
/// 4. 提供优化建议
class BookSourceAnalytics {
  static final BookSourceAnalytics _instance = BookSourceAnalytics._internal();
  factory BookSourceAnalytics() => _instance;
  BookSourceAnalytics._internal();

  static const String _storageKey = 'legado_book_source_analytics';
  static const int _maxEvents = 10000; // 最多保留10000条事件

  final List<RequestEvent> _events = [];
  Timer? _autoSaveTimer;
  bool _initialized = false;
  Future<void>? _initializingFuture;

  /// 初始化
  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    if (_initializingFuture != null) return _initializingFuture!;
    final initFuture = _performInitialize();
    _initializingFuture = initFuture;
    initFuture.whenComplete(() {
      _initializingFuture = null;
    });
    return initFuture;
  }

  Future<void> _performInitialize() async {
    try {
      await _loadFromStorage();

      // 启动自动保存定时器（每5分钟）
      _autoSaveTimer?.cancel();
      _autoSaveTimer = Timer.periodic(
        const Duration(minutes: 5),
        (_) => _saveToStorage(),
      );

      _initialized = true;

      if (kDebugMode) {
        AppLogger.instance.info(
          '[BookSourceAnalytics] 初始化完成，已加载 ${_events.length} 条事件',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceAnalytics] 初始化失败', e);
      }
    }
  }

  /// 记录请求事件
  void logRequest({
    required String sourceId,
    required String sourceName,
    required String url,
    required bool success,
    int? statusCode,
    String? errorType,
    int? responseTime,
    bool usedWebView = false,
    bool usedProxy = false,
    bool usedCache = false,
    bool isCacheLookup = false,
  }) {
    // Search terms, URL options and signed chapter links do not belong in reports.
    final uri = Uri.tryParse(url);
    final event = RequestEvent(
      sourceId: sourceId,
      sourceName: sourceName,
      url:
          uri != null &&
              (uri.scheme == 'http' || uri.scheme == 'https') &&
              uri.host.isNotEmpty
          ? uri.origin
          : '',
      success: success,
      statusCode: statusCode,
      errorType: errorType,
      responseTime: responseTime,
      usedWebView: usedWebView,
      usedProxy: usedProxy,
      usedCache: usedCache,
      isCacheLookup: isCacheLookup,
      timestamp: DateTime.now(),
    );

    _events.add(event);

    // 限制事件数量
    if (_events.length > _maxEvents) {
      _events.removeAt(0);
    }

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[BookSourceAnalytics] 记录事件: $sourceName ${success ? '✅' : '❌'} '
        '${responseTime != null ? '${responseTime}ms' : ''}',
      );
    }
  }

  /// 生成报告
  AnalyticsReport generateReport({Duration? period}) {
    final now = DateTime.now();
    final startTime = period != null ? now.subtract(period) : DateTime(1970);

    // 筛选时间范围内的事件
    final recent = _events.where((e) => e.timestamp.isAfter(startTime));
    final relevantEvents = recent.where((e) => !e.isCacheLookup).toList();
    final lookups = recent.where((e) => e.isCacheLookup).toList();
    final hitRate = lookups.isEmpty
        ? 0.0
        : lookups.where((event) => event.usedCache).length / lookups.length;

    if (relevantEvents.isEmpty) {
      return AnalyticsReport(
        totalRequests: 0,
        successRate: 0,
        avgResponseTime: 0,
        cloudflareRate: 0,
        webViewUsageRate: 0,
        proxyUsageRate: 0,
        cacheLookups: lookups.length,
        cacheHitRate: hitRate,
        topFailingSources: [],
        errorTypeDistribution: {},
        generatedAt: now,
      );
    }

    // 统计
    final successCount = relevantEvents.where((e) => e.success).length;
    final cloudflareCount = relevantEvents
        .where((e) => e.errorType == 'cloudflare')
        .length;
    final webViewCount = relevantEvents.where((e) => e.usedWebView).length;
    final proxyCount = relevantEvents.where((e) => e.usedProxy).length;

    final responseTimes = relevantEvents
        .where((e) => e.responseTime != null)
        .map((e) => e.responseTime!)
        .toList();

    // 失败书源统计
    final failuresBySource = <String, int>{};
    for (final event in relevantEvents.where((e) => !e.success)) {
      failuresBySource[event.sourceName] =
          (failuresBySource[event.sourceName] ?? 0) + 1;
    }

    final topFailing = failuresBySource.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // 错误类型分布
    final errorTypes = <String, int>{};
    for (final event in relevantEvents.where((e) => e.errorType != null)) {
      errorTypes[event.errorType!] = (errorTypes[event.errorType!] ?? 0) + 1;
    }

    return AnalyticsReport(
      totalRequests: relevantEvents.length,
      successRate: successCount / relevantEvents.length,
      avgResponseTime: responseTimes.isNotEmpty
          ? responseTimes.reduce((a, b) => a + b) / responseTimes.length
          : 0,
      cloudflareRate: cloudflareCount / relevantEvents.length,
      webViewUsageRate: webViewCount / relevantEvents.length,
      proxyUsageRate: proxyCount / relevantEvents.length,
      cacheLookups: lookups.length,
      cacheHitRate: hitRate,
      topFailingSources: topFailing
          .take(10)
          .map((e) => '${e.key} (${e.value}次)')
          .toList(),
      errorTypeDistribution: errorTypes,
      generatedAt: now,
    );
  }

  /// 获取指定书源的事件
  List<RequestEvent> getEventsForSource(String sourceId, {Duration? period}) {
    final now = DateTime.now();
    final startTime = period != null ? now.subtract(period) : DateTime(1970);

    return _events
        .where((e) => e.sourceId == sourceId && e.timestamp.isAfter(startTime))
        .toList();
  }

  /// 获取失败事件
  List<RequestEvent> getFailureEvents({Duration? period}) {
    final now = DateTime.now();
    final startTime = period != null ? now.subtract(period) : DateTime(1970);

    return _events
        .where((e) => !e.success && e.timestamp.isAfter(startTime))
        .toList();
  }

  /// 从本地存储加载
  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);

      if (stored != null) {
        final List<dynamic> data = jsonDecode(stored);

        _events.clear();
        for (final item in data) {
          _events.add(RequestEvent.fromJson(item));
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceAnalytics] 加载失败', e);
      }
    }
  }

  /// 保存到本地存储
  Future<void> _saveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // 只保存最近的事件
      final toSave = _events.length > _maxEvents
          ? _events.sublist(_events.length - _maxEvents)
          : _events;

      final data = toSave.map((e) => e.toJson()).toList();
      await prefs.setString(_storageKey, jsonEncode(data));
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceAnalytics] 保存失败', e);
      }
    }
  }

  Future<void> flush() async {
    if (_initialized && _events.isNotEmpty) await _saveToStorage();
  }

  /// 清空所有数据
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(_storageKey)) {
      await prefs.reload();
      throw StateError('未能清除书源分析记录');
    }
    _events.clear();

    if (kDebugMode) {
      AppLogger.instance.info('[BookSourceAnalytics] 所有数据已清空');
    }
  }

  /// 导出数据
  String exportToJson() {
    return jsonEncode(_events.map((e) => e.toJson()).toList());
  }

  /// 导入数据
  Future<void> importFromJson(String jsonStr) async {
    try {
      final List<dynamic> data = jsonDecode(jsonStr);

      _events.clear();
      for (final item in data) {
        _events.add(RequestEvent.fromJson(item));
      }

      await _saveToStorage();

      if (kDebugMode) {
        AppLogger.instance.info(
          '[BookSourceAnalytics] 导入完成: ${_events.length} 条事件',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceAnalytics] 导入失败', e);
      }
    }
  }

  /// 释放资源
  void dispose() {
    _autoSaveTimer?.cancel();
    _saveToStorage();
  }
}
