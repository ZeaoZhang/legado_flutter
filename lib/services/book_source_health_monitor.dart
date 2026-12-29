import 'dart:async';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';

/// 书源健康度状态
class BookSourceHealth {
  final String sourceId;
  String sourceName;
  int successCount = 0;
  int failureCount = 0;
  int consecutiveFailures = 0;
  DateTime lastCheck = clock.now();
  DateTime? lastSuccess;
  DateTime? lastFailure;
  List<int> responseTimes = [];
  Map<String, int> errorTypes = {}; // 错误类型统计
  bool isDisabled = false;
  String? disabledReason;
  static const _automaticReason = '连续失败过多或成功率过低';
  static const _cooldown = Duration(minutes: 5);
  bool _automaticallyDisabled = false;
  Object? _recoveryProbe;
  // Ordinary failures are still counted but must not move this deadline.
  DateTime? _cooldownStartedAt;

  bool get _canRecover {
    if (!_automaticallyDisabled || _recoveryProbe != null) return false;
    final failure = _cooldownStartedAt;
    if (failure == null) return true;
    final elapsed = clock.now().difference(failure);
    return elapsed.isNegative || elapsed >= _cooldown;
  }

  // Only the caller that reserved a probe releases it, including on cancellation.
  Object? tryBeginRecovery() {
    if (!_canRecover) return null;
    return _recoveryProbe = Object();
  }

  void endRecovery(Object? probe) {
    if (identical(_recoveryProbe, probe)) _recoveryProbe = null;
  }

  BookSourceHealth({required this.sourceId, required this.sourceName});

  /// 成功率
  double get successRate {
    final total = successCount + failureCount;
    return total > 0 ? successCount / total : 1.0;
  }

  /// 平均响应时间（毫秒）
  double get avgResponseTime {
    if (responseTimes.isEmpty) return 0;
    return responseTimes.reduce((a, b) => a + b) / responseTimes.length;
  }

  /// 健康度评分（0-100）
  double get healthScore {
    if (isDisabled) return 0;
    if (successCount + failureCount == 0) return 100; // 新书源

    // 成功率权重 60%
    final successScore = successRate * 60;

    // 响应时间权重 20%（<2s=20分，>10s=0分）
    final avgTime = avgResponseTime;
    final timeScore = avgTime < 2000
        ? 20.0
        : avgTime < 10000
        ? 20 * (1 - (avgTime - 2000) / 8000)
        : 0.0;

    // 连续失败惩罚 10%
    final failureScore = consecutiveFailures == 0
        ? 10.0
        : consecutiveFailures < 5
        ? 10 * (1 - consecutiveFailures / 5)
        : 0.0;

    // 使用频率加分 10%
    final total = successCount + failureCount;
    final usageScore = total > 10 ? 10.0 : total.toDouble();

    return successScore + timeScore + failureScore + usageScore;
  }

  /// 健康度等级
  String get healthLevel {
    final score = healthScore;
    if (score >= 80) return '优秀';
    if (score >= 60) return '良好';
    if (score >= 40) return '一般';
    if (score >= 20) return '较差';
    return '极差';
  }

  /// 是否健康
  bool get isHealthy {
    if (isDisabled) return false;
    if (consecutiveFailures == 0) return true;

    // 连续失败超过10次，不健康
    if (consecutiveFailures >= 10) return false;

    // 成功率低于30%且尝试次数足够（>20次）
    if (successCount + failureCount > 20 && successRate < 0.3) return false;

    return true;
  }

  /// 是否应该自动禁用
  bool get shouldAutoDisable {
    // 连续失败超过20次
    if (consecutiveFailures >= 20) return true;

    // 总尝试超过50次，成功率低于10%
    if (successCount + failureCount > 50 && successRate < 0.1) return true;

    return false;
  }

  /// 记录成功
  void recordSuccess(int responseTime) {
    successCount++;
    consecutiveFailures = 0;
    lastSuccess = lastCheck = clock.now();

    // 保留最近100次响应时间
    responseTimes.add(responseTime);
    if (responseTimes.length > 100) {
      responseTimes.removeAt(0);
    }
  }

  /// 记录失败
  void recordFailure({String? errorType}) {
    failureCount++;
    consecutiveFailures++;
    lastFailure = lastCheck = clock.now();

    // 统计错误类型
    if (errorType != null) {
      errorTypes[errorType] = (errorTypes[errorType] ?? 0) + 1;
    }
  }

  /// 禁用书源
  void disable(String reason, {bool automatic = false}) {
    isDisabled = true;
    disabledReason = reason;
    _automaticallyDisabled = automatic;
    _recoveryProbe = null;
    _cooldownStartedAt = automatic ? clock.now() : null;

    if (kDebugMode) {
      AppLogger.instance.warning(
        '[BookSourceHealth] 禁用书源: $sourceName ($reason)',
      );
    }
  }

  /// 启用书源
  void enable() {
    isDisabled = false;
    _automaticallyDisabled = false;
    _recoveryProbe = null;
    _cooldownStartedAt = null;
    disabledReason = null;
    consecutiveFailures = 0;

    if (kDebugMode) {
      AppLogger.instance.info('[BookSourceHealth] 启用书源: $sourceName');
    }
  }

  /// 重置统计
  void reset() {
    _recoveryProbe = null;
    successCount = 0;
    failureCount = 0;
    consecutiveFailures = 0;
    responseTimes.clear();
    errorTypes.clear();
  }

  /// 序列化
  Map<String, dynamic> toJson() {
    return {
      'sourceId': sourceId,
      'sourceName': sourceName,
      'successCount': successCount,
      'failureCount': failureCount,
      'consecutiveFailures': consecutiveFailures,
      'lastCheck': lastCheck.toIso8601String(),
      'lastSuccess': lastSuccess?.toIso8601String(),
      'lastFailure': lastFailure?.toIso8601String(),
      'responseTimes': responseTimes,
      'errorTypes': errorTypes,
      'isDisabled': isDisabled,
      'automaticallyDisabled': _automaticallyDisabled,
      'cooldownStartedAt': _cooldownStartedAt?.toIso8601String(),
      'disabledReason': disabledReason,
    };
  }

  /// 反序列化
  factory BookSourceHealth.fromJson(Map<String, dynamic> json) {
    final health = BookSourceHealth(
      sourceId: json['sourceId'],
      sourceName: json['sourceName'],
    );

    health.successCount = json['successCount'] ?? 0;
    health.failureCount = json['failureCount'] ?? 0;
    health.consecutiveFailures = json['consecutiveFailures'] ?? 0;
    health.lastCheck = DateTime.parse(json['lastCheck']);
    health.lastSuccess = json['lastSuccess'] != null
        ? DateTime.parse(json['lastSuccess'])
        : null;
    health.lastFailure = json['lastFailure'] != null
        ? DateTime.parse(json['lastFailure'])
        : null;
    health.responseTimes = (json['responseTimes'] as List?)?.cast<int>() ?? [];
    health.errorTypes = Map<String, int>.from(json['errorTypes'] ?? {});
    health.isDisabled = json['isDisabled'] ?? false;
    health.disabledReason = json['disabledReason'];
    // Older records only distinguished the automatic ban by its fixed reason.
    health._automaticallyDisabled =
        health.isDisabled &&
        (json['automaticallyDisabled'] ??
            health.disabledReason == _automaticReason);
    if (health._automaticallyDisabled) {
      final cooldown = json['cooldownStartedAt'] as String?;
      health._cooldownStartedAt = cooldown == null
          ? health.lastFailure
          : DateTime.parse(cooldown);
    }

    return health;
  }
}

/// 书源健康度监控服务
///
/// 功能：
/// 1. 记录每个书源的使用情况
/// 2. 自动计算健康度评分
/// 3. 自动禁用失败率高的书源
/// 4. 提供书源排序和过滤
/// 5. 持久化健康度数据
class BookSourceHealthMonitor {
  static final BookSourceHealthMonitor _instance =
      BookSourceHealthMonitor._internal();
  factory BookSourceHealthMonitor() => _instance;
  BookSourceHealthMonitor._internal();

  static const String _storageKey = 'legado_book_source_health';

  final Map<String, BookSourceHealth> _healthMap = {};
  Timer? _autoSaveTimer;
  bool _initialized = false;
  Future<void>? _initializingFuture;

  /// 是否启用自动禁用
  bool autoDisableEnabled = true;

  /// 初始化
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
    try {
      await _loadFromStorage();

      // 启动自动保存定时器（每分钟）
      _autoSaveTimer?.cancel();
      _autoSaveTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _saveToStorage(),
      );

      _initialized = true;

      if (kDebugMode) {
        AppLogger.instance.info(
          '[BookSourceHealthMonitor] 初始化完成，已加载 ${_healthMap.length} 个书源的健康度数据',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceHealthMonitor] 初始化失败', e);
      }
    }
  }

  /// 记录请求结果
  void recordResult({
    required String sourceId,
    required String sourceName,
    required bool success,
    int? responseTime,
    String? errorType,
    bool allowAutoDisable = true,
    Object? recoveryProbe,
  }) {
    if (recoveryProbe != null &&
        !identical(_healthMap[sourceId]?._recoveryProbe, recoveryProbe)) {
      // A reset or manual state change invalidated this probe.
      return;
    }
    final health = _healthMap.putIfAbsent(
      sourceId,
      () => BookSourceHealth(sourceId: sourceId, sourceName: sourceName),
    );

    if (success && responseTime != null) {
      if (recoveryProbe != null) health.enable();
      health.recordSuccess(responseTime);

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[BookSourceHealthMonitor] $sourceName 成功 (${responseTime}ms, '
          '成功率: ${(health.successRate * 100).toStringAsFixed(1)}%, '
          '评分: ${health.healthScore.toStringAsFixed(1)})',
        );
      }
    } else {
      health.recordFailure(errorType: errorType);
      if (recoveryProbe != null) health._cooldownStartedAt = health.lastFailure;

      if (kDebugMode) {
        AppLogger.instance.warning(
          '[BookSourceHealthMonitor] $sourceName 失败 (连续: ${health.consecutiveFailures}, '
          '成功率: ${(health.successRate * 100).toStringAsFixed(1)}%)',
        );
      }

      // 自动禁用检查
      if (allowAutoDisable &&
          autoDisableEnabled &&
          health.shouldAutoDisable &&
          !health.isDisabled) {
        health.disable(BookSourceHealth._automaticReason, automatic: true);
      }
    }
  }

  /// 获取书源健康度
  BookSourceHealth? getHealth(String sourceId) => _healthMap[sourceId];

  /// 获取所有书源健康度
  Map<String, BookSourceHealth> getAllHealth() => Map.unmodifiable(_healthMap);

  /// 获取健康的书源列表（按健康度排序）
  List<String> getHealthySources(List<String> sourceIds) {
    return sourceIds.where((id) {
      final health = _healthMap[id];
      return health == null || health.isHealthy || health._canRecover;
    }).toList()..sort((a, b) {
      final healthA = _healthMap[a]?.healthScore ?? 100.0;
      final healthB = _healthMap[b]?.healthScore ?? 100.0;
      return healthB.compareTo(healthA);
    });
  }

  /// 获取最佳书源（从候选列表中）
  String? getBestSource(List<String> sourceIds) {
    final healthySources = getHealthySources(sourceIds);
    return healthySources.isNotEmpty ? healthySources.first : null;
  }

  /// 获取禁用的书源列表
  List<String> getDisabledSources() {
    return _healthMap.entries
        .where((entry) => entry.value.isDisabled)
        .map((entry) => entry.key)
        .toList();
  }

  /// 禁用书源
  void disableSource(String sourceId, {String reason = '手动禁用'}) {
    final health = _healthMap[sourceId];
    if (health != null) {
      health.disable(reason);
      _saveToStorage();
    }
  }

  /// 启用书源
  void enableSource(String sourceId) {
    final health = _healthMap[sourceId];
    if (health != null) {
      health.enable();
      _saveToStorage();
    }
  }

  /// 重置书源统计
  void resetSource(String sourceId) {
    final health = _healthMap[sourceId];
    if (health != null) {
      health.reset();
      health.enable();
      _saveToStorage();

      if (kDebugMode) {
        AppLogger.instance.info(
          '[BookSourceHealthMonitor] 重置书源: ${health.sourceName}',
        );
      }
    }
  }

  /// 重置所有统计
  void resetAll() {
    for (final health in _healthMap.values) {
      health.reset();
      health.enable();
    }
    _saveToStorage();

    if (kDebugMode) {
      AppLogger.instance.info('[BookSourceHealthMonitor] 重置所有书源统计');
    }
  }

  /// 清除书源数据
  void removeSource(String sourceId) {
    _healthMap.remove(sourceId);
    _saveToStorage();
  }

  /// 获取统计摘要
  Map<String, dynamic> getStatsSummary() {
    final allSources = _healthMap.values.toList();

    return {
      'total': allSources.length,
      'healthy': allSources.where((h) => h.isHealthy).length,
      'unhealthy': allSources
          .where((h) => !h.isHealthy && !h.isDisabled)
          .length,
      'disabled': allSources.where((h) => h.isDisabled).length,
      'totalRequests': allSources.fold<int>(
        0,
        (sum, h) => sum + h.successCount + h.failureCount,
      ),
      'totalSuccesses': allSources.fold<int>(
        0,
        (sum, h) => sum + h.successCount,
      ),
      'overallSuccessRate': _calculateOverallSuccessRate(),
      'avgResponseTime': _calculateAvgResponseTime(),
    };
  }

  /// 获取前N名最佳书源
  List<BookSourceHealth> getTopSources(int count) {
    final sources = _healthMap.values.where((h) => !h.isDisabled).toList()
      ..sort((a, b) => b.healthScore.compareTo(a.healthScore));

    return sources.take(count).toList();
  }

  /// 获取前N名最差书源
  List<BookSourceHealth> getWorstSources(int count) {
    final sources = _healthMap.values.toList()
      ..sort((a, b) => a.healthScore.compareTo(b.healthScore));

    return sources.take(count).toList();
  }

  /// 计算总体成功率
  double _calculateOverallSuccessRate() {
    int totalSuccess = 0;
    int totalFailure = 0;

    for (final health in _healthMap.values) {
      totalSuccess += health.successCount;
      totalFailure += health.failureCount;
    }

    final total = totalSuccess + totalFailure;
    return total > 0 ? totalSuccess / total : 1.0;
  }

  /// 计算平均响应时间
  double _calculateAvgResponseTime() {
    final times = <int>[];

    for (final health in _healthMap.values) {
      times.addAll(health.responseTimes);
    }

    if (times.isEmpty) return 0;
    return times.reduce((a, b) => a + b) / times.length;
  }

  /// 从本地存储加载
  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);

      if (stored != null) {
        final Map<String, dynamic> data = jsonDecode(stored);

        _healthMap.clear();
        for (final entry in data.entries) {
          _healthMap[entry.key] = BookSourceHealth.fromJson(entry.value);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceHealthMonitor] 加载失败', e);
      }
    }
  }

  /// 保存到本地存储
  Future<void> _saveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final Map<String, dynamic> data = {};
      for (final entry in _healthMap.entries) {
        data[entry.key] = entry.value.toJson();
      }

      await prefs.setString(_storageKey, jsonEncode(data));
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[BookSourceHealthMonitor] 保存失败', e);
      }
    }
  }

  Future<void> flush() async {
    if (_initialized && _healthMap.isNotEmpty) await _saveToStorage();
  }

  /// 清空所有数据
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(_storageKey)) {
      await prefs.reload();
      throw StateError('未能清除书源健康度记录');
    }
    _healthMap.clear();

    if (kDebugMode) {
      AppLogger.instance.info('[BookSourceHealthMonitor] 所有数据已清空');
    }
  }

  /// 释放资源
  void dispose() {
    _autoSaveTimer?.cancel();
    _saveToStorage();
  }
}
