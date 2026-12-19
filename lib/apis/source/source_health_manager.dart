import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/utils.dart';

/// 书源健康状态
class SourceHealthState {
  /// 最近成功次数
  int successCount;

  /// 最近失败次数
  int failureCount;

  /// 最近超时次数
  int timeoutCount;

  /// 最近平均响应时间（毫秒）
  double avgResponseTime;

  /// 最后更新时间
  DateTime lastUpdated;

  SourceHealthState({
    this.successCount = 0,
    this.failureCount = 0,
    this.timeoutCount = 0,
    this.avgResponseTime = 0,
    DateTime? lastUpdated,
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  /// 计算健康分数（0-100）
  ///
  /// 考虑因素：
  /// - 成功率（权重 60%）
  /// - 响应时间（权重 40%）
  double get healthScore {
    final total = successCount + failureCount + timeoutCount;
    if (total == 0) return 50.0; // 无数据时返回中等分数

    // 成功率分数（0-60）
    final successRate = successCount / total;
    final successScore = successRate * 60;

    // 响应时间分数（0-40）
    // 响应时间越短分数越高，超过 10 秒得 0 分
    double responseScore;
    if (avgResponseTime <= 0) {
      responseScore = 20; // 无数据时中等
    } else if (avgResponseTime <= 1000) {
      responseScore = 40; // 1秒内满分
    } else if (avgResponseTime <= 3000) {
      responseScore = 30; // 1-3秒
    } else if (avgResponseTime <= 5000) {
      responseScore = 20; // 3-5秒
    } else if (avgResponseTime <= 10000) {
      responseScore = 10; // 5-10秒
    } else {
      responseScore = 0; // 超过10秒
    }

    return successScore + responseScore;
  }

  /// 记录成功请求
  void recordSuccess(int responseTimeMs) {
    successCount++;
    _updateAvgResponseTime(responseTimeMs);
    lastUpdated = DateTime.now();
  }

  /// 记录失败请求
  void recordFailure() {
    failureCount++;
    lastUpdated = DateTime.now();
  }

  /// 记录超时请求
  void recordTimeout() {
    timeoutCount++;
    lastUpdated = DateTime.now();
  }

  void _updateAvgResponseTime(int newTime) {
    // 使用滑动平均
    if (avgResponseTime == 0) {
      avgResponseTime = newTime.toDouble();
    } else {
      // 新值权重 20%
      avgResponseTime = avgResponseTime * 0.8 + newTime * 0.2;
    }
  }

  /// 是否健康（分数 >= 30）
  bool get isHealthy => healthScore >= 30;

  /// 是否降级（分数 < 30）
  bool get isDegraded => healthScore < 30;

  @override
  String toString() {
    return 'SourceHealthState(score: ${healthScore.toStringAsFixed(1)}, '
        'success: $successCount, fail: $failureCount, timeout: $timeoutCount, '
        'avgTime: ${avgResponseTime.toStringAsFixed(0)}ms)';
  }
}

/// 书源健康度管理器
///
/// 跟踪书源请求的成功/失败/超时情况，用于：
/// - Quick Pass 书源排序（优先高健康度书源）
/// - Background Pass 降级（跳过持续失败的书源）
class SourceHealthManager {
  static final SourceHealthManager _instance = SourceHealthManager._();
  factory SourceHealthManager() => _instance;
  SourceHealthManager._();

  /// 健康状态缓存（key: bookSourceUrl）
  final Map<String, SourceHealthState> _healthStates = {};

  /// 最大缓存数量
  static const int _maxCacheSize = 500;

  /// 获取书源健康状态
  SourceHealthState getState(String sourceUrl) {
    return _healthStates[sourceUrl] ??= SourceHealthState();
  }

  /// 记录成功请求
  void recordSuccess(String sourceUrl, int responseTimeMs) {
    final state = getState(sourceUrl);
    state.recordSuccess(responseTimeMs);
    _cleanup();
    AppLogger.instance.debug('[SourceHealth] $sourceUrl success: $state');
  }

  /// 记录失败请求
  void recordFailure(String sourceUrl) {
    final state = getState(sourceUrl);
    state.recordFailure();
    _cleanup();
    AppLogger.instance.debug('[SourceHealth] $sourceUrl failure: $state');
  }

  /// 记录超时请求
  void recordTimeout(String sourceUrl) {
    final state = getState(sourceUrl);
    state.recordTimeout();
    _cleanup();
    AppLogger.instance.debug('[SourceHealth] $sourceUrl timeout: $state');
  }

  /// 获取健康分数
  double getHealthScore(String sourceUrl) {
    return _healthStates[sourceUrl]?.healthScore ?? 50.0;
  }

  /// 书源是否健康
  bool isHealthy(String sourceUrl) {
    return _healthStates[sourceUrl]?.isHealthy ?? true;
  }

  /// 书源是否降级
  bool isDegraded(String sourceUrl) {
    return _healthStates[sourceUrl]?.isDegraded ?? false;
  }

  /// 按健康度排序书源
  ///
  /// 排序规则：
  /// 1. 首先按 weight 字段（用户手动权重）
  /// 2. 其次按健康分数
  List<BookSource> sortByHealth(List<BookSource> sources) {
    final sorted = List<BookSource>.from(sources);
    sorted.sort((a, b) {
      // 先按 weight 降序
      final weightCompare = b.weight.compareTo(a.weight);
      if (weightCompare != 0) return weightCompare;

      // 再按健康分数降序
      final scoreA = getHealthScore(a.bookSourceUrl);
      final scoreB = getHealthScore(b.bookSourceUrl);
      return scoreB.compareTo(scoreA);
    });
    return sorted;
  }

  /// 过滤掉降级的书源
  List<BookSource> filterDegraded(List<BookSource> sources) {
    return sources.where((s) => !isDegraded(s.bookSourceUrl)).toList();
  }

  /// 分离健康和降级书源
  ({List<BookSource> healthy, List<BookSource> degraded}) partitionByHealth(
    List<BookSource> sources,
  ) {
    final healthy = <BookSource>[];
    final degraded = <BookSource>[];

    for (final source in sources) {
      if (isDegraded(source.bookSourceUrl)) {
        degraded.add(source);
      } else {
        healthy.add(source);
      }
    }

    return (healthy: healthy, degraded: degraded);
  }

  /// 清理过期状态
  void _cleanup() {
    if (_healthStates.length <= _maxCacheSize) return;

    // 按最后更新时间排序，移除最旧的
    final entries = _healthStates.entries.toList()
      ..sort((a, b) => a.value.lastUpdated.compareTo(b.value.lastUpdated));

    final toRemove = entries.take(_healthStates.length - _maxCacheSize);
    for (final entry in toRemove) {
      _healthStates.remove(entry.key);
    }
  }

  /// 清空所有状态
  void clear() {
    _healthStates.clear();
  }

  /// 导出状态（用于调试）
  Map<String, SourceHealthState> exportStates() {
    return Map.unmodifiable(_healthStates);
  }
}
