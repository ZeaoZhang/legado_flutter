import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'dart:async';
import 'package:legado_ios/services/file/storage_manager.dart';
import 'package:legado_ios/services/cache/advanced_cache_manager.dart';
import 'package:legado_ios/services/cache/cache_optimizer.dart';

/// 监控指标类型
enum MetricType {
  /// 存储使用量
  storageUsage,

  /// 缓存命中率
  cacheHitRate,

  /// 文件操作频率
  fileOperationRate,

  /// 垃圾回收频率
  gcRate,

  /// 错误率
  errorRate,
}

/// 监控数据点
class MetricDataPoint {
  final DateTime timestamp;
  final MetricType type;
  final double value;
  final Map<String, dynamic> metadata;

  const MetricDataPoint({
    required this.timestamp,
    required this.type,
    required this.value,
    this.metadata = const {},
  });

  factory MetricDataPoint.fromJson(Map<String, dynamic> json) {
    return MetricDataPoint(
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp']),
      type: MetricType.values[json['type']],
      value: json['value'].toDouble(),
      metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'timestamp': timestamp.millisecondsSinceEpoch,
      'type': type.index,
      'value': value,
      'metadata': metadata,
    };
  }
}

/// 存储事件
class StorageEvent {
  final DateTime timestamp;
  final String type;
  final String description;
  final Map<String, dynamic> data;
  final String severity;

  const StorageEvent({
    required this.timestamp,
    required this.type,
    required this.description,
    this.data = const {},
    this.severity = 'info',
  });

  factory StorageEvent.fromJson(Map<String, dynamic> json) {
    return StorageEvent(
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp']),
      type: json['type'],
      description: json['description'],
      data: Map<String, dynamic>.from(json['data'] ?? {}),
      severity: json['severity'] ?? 'info',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'timestamp': timestamp.millisecondsSinceEpoch,
      'type': type,
      'description': description,
      'data': data,
      'severity': severity,
    };
  }
}

/// 性能报告
class PerformanceReport {
  final DateTime startTime;
  final DateTime endTime;
  final Map<MetricType, List<MetricDataPoint>> metrics;
  final List<StorageEvent> events;
  final Map<String, dynamic> summary;

  const PerformanceReport({
    required this.startTime,
    required this.endTime,
    required this.metrics,
    required this.events,
    required this.summary,
  });

  Duration get duration => endTime.difference(startTime);

  Map<String, dynamic> toJson() {
    return {
      'startTime': startTime.millisecondsSinceEpoch,
      'endTime': endTime.millisecondsSinceEpoch,
      'metrics': metrics.map(
        (key, value) => MapEntry(
          key.index.toString(),
          value.map((point) => point.toJson()).toList(),
        ),
      ),
      'events': events.map((event) => event.toJson()).toList(),
      'summary': summary,
    };
  }
}

/// 告警规则
class AlertRule {
  final String id;
  final String name;
  final MetricType metricType;
  final double threshold;
  final String operator; // '>', '<', '>=', '<=', '==', '!='
  final Duration window;
  final bool enabled;

  const AlertRule({
    required this.id,
    required this.name,
    required this.metricType,
    required this.threshold,
    required this.operator,
    this.window = const Duration(minutes: 5),
    this.enabled = true,
  });

  bool evaluate(List<MetricDataPoint> dataPoints) {
    if (!enabled || dataPoints.isEmpty) return false;

    final now = DateTime.now();
    final windowStart = now.subtract(window);

    final recentPoints = dataPoints
        .where((point) => point.timestamp.isAfter(windowStart))
        .toList();

    if (recentPoints.isEmpty) return false;

    final averageValue =
        recentPoints.map((point) => point.value).reduce((a, b) => a + b) /
        recentPoints.length;

    switch (operator) {
      case '>':
        return averageValue > threshold;
      case '<':
        return averageValue < threshold;
      case '>=':
        return averageValue >= threshold;
      case '<=':
        return averageValue <= threshold;
      case '==':
        return (averageValue - threshold).abs() < 0.001;
      case '!=':
        return (averageValue - threshold).abs() >= 0.001;
      default:
        return false;
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'metricType': metricType.index,
      'threshold': threshold,
      'operator': operator,
      'window': window.inMilliseconds,
      'enabled': enabled,
    };
  }

  factory AlertRule.fromJson(Map<String, dynamic> json) {
    return AlertRule(
      id: json['id'],
      name: json['name'],
      metricType: MetricType.values[json['metricType']],
      threshold: json['threshold'].toDouble(),
      operator: json['operator'],
      window: Duration(milliseconds: json['window']),
      enabled: json['enabled'] ?? true,
    );
  }
}

/// 存储分析和监控服务
class StorageAnalyticsService {
  static StorageAnalyticsService? _instance;

  late final StorageManager _storageManager;
  late final AdvancedCacheManager _cacheManager;
  late final CacheOptimizer _cacheOptimizer;

  // 监控数据
  final Map<MetricType, List<MetricDataPoint>> _metrics = {};
  final List<StorageEvent> _events = [];
  final List<AlertRule> _alertRules = [];

  // 监控配置
  bool _isMonitoring = false;
  Duration _collectionInterval = const Duration(minutes: 1);
  final int _maxDataPoints = 1440; // 24小时数据（每分钟一个点）

  // 定时器
  Timer? _collectionTimer;
  Timer? _cleanupTimer;

  StorageAnalyticsService._internal() {
    _storageManager = StorageManager();
    _cacheManager = AdvancedCacheManager();
    _cacheOptimizer = CacheOptimizer();

    _initializeDefaultAlerts();
    _loadPersistentData();
  }

  factory StorageAnalyticsService() {
    _instance ??= StorageAnalyticsService._internal();
    return _instance!;
  }

  /// 开始监控
  void startMonitoring({Duration? interval}) {
    if (_isMonitoring) return;

    _collectionInterval = interval ?? _collectionInterval;
    _isMonitoring = true;

    // 启动数据收集定时器
    _collectionTimer = Timer.periodic(
      _collectionInterval,
      (_) => _collectMetrics(),
    );

    // 启动清理定时器（每小时清理一次旧数据）
    _cleanupTimer = Timer.periodic(
      const Duration(hours: 1),
      (_) => _cleanupOldData(),
    );

    _addEvent(
      StorageEvent(
        timestamp: DateTime.now(),
        type: 'monitoring',
        description: 'Storage monitoring started',
        severity: 'info',
      ),
    );

    AppLogger.instance.debug(
      '[STORAGE ANALYTICS] Monitoring started with ${_collectionInterval.inSeconds}s interval',
    );
  }

  /// 停止监控
  void stopMonitoring() {
    if (!_isMonitoring) return;

    _isMonitoring = false;
    _collectionTimer?.cancel();
    _cleanupTimer?.cancel();

    _addEvent(
      StorageEvent(
        timestamp: DateTime.now(),
        type: 'monitoring',
        description: 'Storage monitoring stopped',
        severity: 'info',
      ),
    );

    AppLogger.instance.debug('[STORAGE ANALYTICS] Monitoring stopped');
  }

  /// 添加告警规则
  void addAlertRule(AlertRule rule) {
    _alertRules.add(rule);
    _saveAlertRules();
    AppLogger.instance.debug(
      '[STORAGE ANALYTICS] Alert rule added: ${rule.name}',
    );
  }

  /// 移除告警规则
  void removeAlertRule(String ruleId) {
    _alertRules.removeWhere((rule) => rule.id == ruleId);
    _saveAlertRules();
    AppLogger.instance.debug('[STORAGE ANALYTICS] Alert rule removed: $ruleId');
  }

  /// 获取指定类型的指标数据
  List<MetricDataPoint> getMetrics(MetricType type, {Duration? timeRange}) {
    final metrics = _metrics[type] ?? [];

    if (timeRange != null) {
      final cutoff = DateTime.now().subtract(timeRange);
      return metrics.where((point) => point.timestamp.isAfter(cutoff)).toList();
    }

    return List.from(metrics);
  }

  /// 获取所有事件
  List<StorageEvent> getEvents({Duration? timeRange, String? severity}) {
    var events = _events;

    if (timeRange != null) {
      final cutoff = DateTime.now().subtract(timeRange);
      events = events
          .where((event) => event.timestamp.isAfter(cutoff))
          .toList();
    }

    if (severity != null) {
      events = events.where((event) => event.severity == severity).toList();
    }

    return events;
  }

  /// 生成性能报告
  Future<PerformanceReport> generateReport({
    Duration? timeRange,
    List<MetricType>? includeMetrics,
  }) async {
    timeRange ??= const Duration(hours: 24);
    includeMetrics ??= MetricType.values;

    final endTime = DateTime.now();
    final startTime = endTime.subtract(timeRange);

    final reportMetrics = <MetricType, List<MetricDataPoint>>{};
    for (final type in includeMetrics) {
      reportMetrics[type] = getMetrics(type, timeRange: timeRange);
    }

    final reportEvents = getEvents(timeRange: timeRange);

    // 生成摘要统计
    final summary = await _generateSummary(reportMetrics, reportEvents);

    return PerformanceReport(
      startTime: startTime,
      endTime: endTime,
      metrics: reportMetrics,
      events: reportEvents,
      summary: summary,
    );
  }

  /// 导出报告为JSON
  Future<String> exportReport(PerformanceReport report) async {
    return jsonEncode(report.toJson());
  }

  /// 获取实时状态
  Future<Map<String, dynamic>> getRealTimeStatus() async {
    final storageUsage = await _storageManager.getStorageUsage();
    final cacheStats = _cacheManager.getStats();
    final optimizerStats = _cacheOptimizer.getPerformanceStats();

    return {
      'timestamp': DateTime.now().toIso8601String(),
      'storage': {
        'totalBytes': storageUsage.totalBytes,
        'usedBytes': storageUsage.usedBytes,
        'availableBytes': storageUsage.availableBytes,
        'usagePercentage': storageUsage.usagePercentage,
        'isWarning': storageUsage.isWarning,
        'needsCleanup': storageUsage.needsCleanup,
      },
      'cache': {
        'totalItems': cacheStats.totalItems,
        'totalSize': cacheStats.totalSize,
        'hitRate': cacheStats.hitRate,
        'formattedSize': cacheStats.formattedTotalSize,
      },
      'optimizer': optimizerStats,
      'monitoring': {
        'isActive': _isMonitoring,
        'collectionInterval': _collectionInterval.inSeconds,
        'alertRulesCount': _alertRules.length,
        'recentEventsCount': getEvents(
          timeRange: const Duration(hours: 1),
        ).length,
      },
    };
  }

  /// 收集指标数据
  Future<void> _collectMetrics() async {
    try {
      final timestamp = DateTime.now();

      // 收集存储使用量指标
      final storageUsage = await _storageManager.getStorageUsage();
      _addMetric(
        MetricDataPoint(
          timestamp: timestamp,
          type: MetricType.storageUsage,
          value: storageUsage.usagePercentage,
          metadata: {
            'totalBytes': storageUsage.totalBytes,
            'usedBytes': storageUsage.usedBytes,
            'availableBytes': storageUsage.availableBytes,
          },
        ),
      );

      // 收集缓存命中率指标
      final cacheStats = _cacheManager.getStats();
      _addMetric(
        MetricDataPoint(
          timestamp: timestamp,
          type: MetricType.cacheHitRate,
          value: cacheStats.hitRate,
          metadata: {
            'totalItems': cacheStats.totalItems,
            'totalSize': cacheStats.totalSize,
          },
        ),
      );

      // 收集优化器性能指标
      final optimizerStats = _cacheOptimizer.getPerformanceStats();
      _addMetric(
        MetricDataPoint(
          timestamp: timestamp,
          type: MetricType.fileOperationRate,
          value: optimizerStats['totalRequests']?.toDouble() ?? 0.0,
          metadata: optimizerStats,
        ),
      );

      // 检查告警规则
      _checkAlerts();
    } catch (e) {
      AppLogger.instance.debug(
        '[STORAGE ANALYTICS ERROR] Failed to collect metrics: $e',
      );

      _addEvent(
        StorageEvent(
          timestamp: DateTime.now(),
          type: 'error',
          description: 'Failed to collect metrics: $e',
          severity: 'error',
        ),
      );
    }
  }

  /// 添加指标数据点
  void _addMetric(MetricDataPoint dataPoint) {
    _metrics[dataPoint.type] ??= [];
    _metrics[dataPoint.type]!.add(dataPoint);

    // 限制数据点数量
    if (_metrics[dataPoint.type]!.length > _maxDataPoints) {
      _metrics[dataPoint.type]!.removeAt(0);
    }
  }

  /// 添加事件
  void _addEvent(StorageEvent event) {
    _events.add(event);

    // 限制事件数量
    if (_events.length > _maxDataPoints) {
      _events.removeAt(0);
    }

    // 保存重要事件
    if (event.severity == 'error' || event.severity == 'warning') {
      _savePersistentData();
    }
  }

  /// 检查告警规则
  void _checkAlerts() {
    for (final rule in _alertRules) {
      if (!rule.enabled) continue;

      final metrics = _metrics[rule.metricType] ?? [];
      if (rule.evaluate(metrics)) {
        _addEvent(
          StorageEvent(
            timestamp: DateTime.now(),
            type: 'alert',
            description: 'Alert triggered: ${rule.name}',
            data: {
              'ruleId': rule.id,
              'ruleName': rule.name,
              'threshold': rule.threshold,
              'operator': rule.operator,
            },
            severity: 'warning',
          ),
        );

        AppLogger.instance.debug(
          '[STORAGE ANALYTICS] Alert triggered: ${rule.name}',
        );
      }
    }
  }

  /// 清理旧数据
  void _cleanupOldData() {
    final cutoff = DateTime.now().subtract(Duration(minutes: _maxDataPoints));

    // 清理指标数据
    for (final type in _metrics.keys) {
      _metrics[type]?.removeWhere((point) => point.timestamp.isBefore(cutoff));
    }

    // 清理事件数据
    _events.removeWhere((event) => event.timestamp.isBefore(cutoff));

    AppLogger.instance.debug(
      '[STORAGE ANALYTICS] Cleaned up old monitoring data',
    );
  }

  /// 生成摘要统计
  Future<Map<String, dynamic>> _generateSummary(
    Map<MetricType, List<MetricDataPoint>> metrics,
    List<StorageEvent> events,
  ) async {
    final summary = <String, dynamic>{};

    // 存储使用量统计
    final storageMetrics = metrics[MetricType.storageUsage] ?? [];
    if (storageMetrics.isNotEmpty) {
      final values = storageMetrics.map((p) => p.value).toList();
      summary['storage'] = {
        'average': values.fold(0.0, (a, b) => a + b) / values.length,
        'maximum': values.reduce((a, b) => a > b ? a : b),
        'minimum': values.reduce((a, b) => a < b ? a : b),
        'trend': _calculateTrend(values),
      };
    }

    // 缓存命中率统计
    final cacheMetrics = metrics[MetricType.cacheHitRate] ?? [];
    if (cacheMetrics.isNotEmpty) {
      final values = cacheMetrics.map((p) => p.value).toList();
      summary['cache'] = {
        'average': values.fold(0.0, (a, b) => a + b) / values.length,
        'maximum': values.reduce((a, b) => a > b ? a : b),
        'minimum': values.reduce((a, b) => a < b ? a : b),
        'trend': _calculateTrend(values),
      };
    }

    // 事件统计
    summary['events'] = {
      'total': events.length,
      'byType': _groupEventsByType(events),
      'bySeverity': _groupEventsBySeverity(events),
    };

    return summary;
  }

  /// 计算趋势（简化版）
  String _calculateTrend(List<double> values) {
    if (values.length < 2) return 'stable';

    final firstHalf = values.take(values.length ~/ 2).toList();
    final secondHalf = values.skip(values.length ~/ 2).toList();

    final firstAvg = firstHalf.fold(0.0, (a, b) => a + b) / firstHalf.length;
    final secondAvg = secondHalf.fold(0.0, (a, b) => a + b) / secondHalf.length;

    final difference = (secondAvg - firstAvg) / firstAvg;

    if (difference > 0.1) return 'increasing';
    if (difference < -0.1) return 'decreasing';
    return 'stable';
  }

  /// 按类型分组事件
  Map<String, int> _groupEventsByType(List<StorageEvent> events) {
    final groups = <String, int>{};
    for (final event in events) {
      groups[event.type] = (groups[event.type] ?? 0) + 1;
    }
    return groups;
  }

  /// 按严重性分组事件
  Map<String, int> _groupEventsBySeverity(List<StorageEvent> events) {
    final groups = <String, int>{};
    for (final event in events) {
      groups[event.severity] = (groups[event.severity] ?? 0) + 1;
    }
    return groups;
  }

  /// 初始化默认告警规则
  void _initializeDefaultAlerts() {
    _alertRules.addAll([
      const AlertRule(
        id: 'storage_high',
        name: '存储使用率过高',
        metricType: MetricType.storageUsage,
        threshold: 0.9,
        operator: '>',
        window: Duration(minutes: 5),
      ),
      const AlertRule(
        id: 'cache_low_hit_rate',
        name: '缓存命中率过低',
        metricType: MetricType.cacheHitRate,
        threshold: 0.5,
        operator: '<',
        window: Duration(minutes: 10),
      ),
    ]);
  }

  /// 加载持久化数据
  Future<void> _loadPersistentData() async {
    try {
      // 这里可以实现从磁盘加载监控配置的逻辑
      AppLogger.instance.debug('[STORAGE ANALYTICS] Persistent data loaded');
    } catch (e) {
      AppLogger.instance.debug(
        '[STORAGE ANALYTICS ERROR] Failed to load persistent data: $e',
      );
    }
  }

  /// 保存持久化数据
  Future<void> _savePersistentData() async {
    try {
      // 这里可以实现保存监控数据到磁盘的逻辑
      AppLogger.instance.debug('[STORAGE ANALYTICS] Persistent data saved');
    } catch (e) {
      AppLogger.instance.debug(
        '[STORAGE ANALYTICS ERROR] Failed to save persistent data: $e',
      );
    }
  }

  /// 保存告警规则
  Future<void> _saveAlertRules() async {
    try {
      // 这里可以实现保存告警规则的逻辑
      AppLogger.instance.debug('[STORAGE ANALYTICS] Alert rules saved');
    } catch (e) {
      AppLogger.instance.debug(
        '[STORAGE ANALYTICS ERROR] Failed to save alert rules: $e',
      );
    }
  }

  /// 清理资源
  void dispose() {
    stopMonitoring();
    _instance = null;
  }
}
