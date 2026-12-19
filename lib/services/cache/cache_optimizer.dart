import 'package:legado_ios/utils/logger.dart';
import 'dart:collection';
import 'dart:math';
import 'package:legado_ios/services/cache/advanced_cache_manager.dart';

/// 缓存优化策略
enum CacheOptimizationStrategy {
  /// LRU - 最近最少使用
  lru,

  /// LFU - 最少使用频率
  lfu,

  /// ARC - 自适应替换缓存
  arc,

  /// FIFO - 先进先出
  fifo,

  /// Random - 随机替换
  random,
}

/// 缓存访问模式
enum AccessPattern {
  /// 顺序访问
  sequential,

  /// 随机访问
  random,

  /// 热点访问
  hotspot,

  /// 混合模式
  mixed,
}

/// 缓存项统计信息
class CacheItemStats {
  int accessCount = 0;
  DateTime lastAccessTime = DateTime.now();
  DateTime createTime = DateTime.now();
  double accessFrequency = 0.0;
  List<DateTime> accessHistory = [];

  void recordAccess() {
    accessCount++;
    lastAccessTime = DateTime.now();
    accessHistory.add(lastAccessTime);

    // 保持访问历史在合理范围内
    if (accessHistory.length > 100) {
      accessHistory.removeRange(0, accessHistory.length - 100);
    }

    _calculateFrequency();
  }

  void _calculateFrequency() {
    if (accessHistory.length < 2) {
      accessFrequency = 0.0;
      return;
    }

    final now = DateTime.now();
    const timeWindow = Duration(hours: 1);
    final recentAccesses = accessHistory
        .where((time) => now.difference(time) <= timeWindow)
        .length;

    accessFrequency = recentAccesses / timeWindow.inMinutes;
  }

  Map<String, dynamic> toJson() {
    return {
      'accessCount': accessCount,
      'lastAccessTime': lastAccessTime.millisecondsSinceEpoch,
      'createTime': createTime.millisecondsSinceEpoch,
      'accessFrequency': accessFrequency,
    };
  }
}

/// ARC缓存算法实现
class ARCCache<K, V> {
  final int capacity;

  // T1: 最近被访问一次的页面
  final LinkedHashMap<K, V> _t1 = LinkedHashMap();

  // T2: 最近被访问至少两次的页面
  final LinkedHashMap<K, V> _t2 = LinkedHashMap();

  // B1: T1的历史记录
  final LinkedHashSet<K> _b1 = LinkedHashSet();

  // B2: T2的历史记录
  final LinkedHashSet<K> _b2 = LinkedHashSet();

  // 自适应参数
  int _p = 0;

  ARCCache(this.capacity);

  V? get(K key) {
    // Case I: X in T1 ∪ T2
    if (_t1.containsKey(key)) {
      final value = _t1.remove(key) as V;
      _t2[key] = value;
      return value;
    }

    if (_t2.containsKey(key)) {
      final value = _t2.remove(key) as V;
      _t2[key] = value; // Move to end
      return value;
    }

    return null;
  }

  void put(K key, V value) {
    // Case I: X in T1 ∪ T2 (hit)
    if (_t1.containsKey(key) || _t2.containsKey(key)) {
      get(key); // This will move it to T2
      if (_t2.containsKey(key)) {
        _t2[key] = value;
      }
      return;
    }

    // Case II: X in B1 (miss in cache, hit in B1)
    if (_b1.contains(key)) {
      _p = min(_p + max(1, _b2.length ~/ _b1.length), capacity);
      _replace(key);
      _b1.remove(key);
      _t2[key] = value;
      return;
    }

    // Case III: X in B2 (miss in cache, hit in B2)
    if (_b2.contains(key)) {
      _p = max(_p - max(1, _b1.length ~/ _b2.length), 0);
      _replace(key);
      _b2.remove(key);
      _t2[key] = value;
      return;
    }

    // Case IV: X not in T1 ∪ T2 ∪ B1 ∪ B2 (miss)
    if (_t1.length + _b1.length == capacity) {
      if (_t1.length < capacity) {
        _b1.remove(_b1.first);
        _replace(key);
      } else {
        _t1.remove(_t1.keys.first);
      }
    } else if (_t1.length + _t2.length + _b1.length + _b2.length >= capacity) {
      if (_t1.length + _t2.length + _b1.length + _b2.length == 2 * capacity) {
        _b2.remove(_b2.first);
      }
      _replace(key);
    }

    _t1[key] = value;
  }

  void _replace(K key) {
    if (_t1.isNotEmpty &&
        ((_t1.length > _p) || (_b2.contains(key) && _t1.length == _p))) {
      final lru = _t1.keys.first;
      _t1.remove(lru);
      _b1.add(lru);
    } else {
      final lru = _t2.keys.first;
      _t2.remove(lru);
      _b2.add(lru);
    }
  }

  int get length => _t1.length + _t2.length;
  bool get isEmpty => _t1.isEmpty && _t2.isEmpty;
  bool get isFull => length >= capacity;
}

/// 智能缓存预取器
class CachePrefetcher {
  final Map<String, List<String>> _accessPatterns = {};

  /// 记录访问模式
  void recordAccess(String key) {
    final parts = key.split('_');
    if (parts.length >= 2) {
      final prefix = parts[0];
      _accessPatterns[prefix] ??= [];
      _accessPatterns[prefix]!.add(key);

      // 保持模式历史在合理范围内
      if (_accessPatterns[prefix]!.length > 50) {
        _accessPatterns[prefix]!.removeRange(
          0,
          _accessPatterns[prefix]!.length - 50,
        );
      }
    }
  }

  /// 预测下一个可能访问的键
  List<String> predictNextKeys(String currentKey, int count) {
    final predictions = <String>[];

    // 顺序预测
    predictions.addAll(_predictSequential(currentKey, count));

    // 模式预测
    predictions.addAll(_predictByPattern(currentKey, count));

    return predictions.take(count).toList();
  }

  List<String> _predictSequential(String currentKey, int count) {
    final predictions = <String>[];
    final parts = currentKey.split('_');

    if (parts.length >= 2) {
      final prefix = parts[0];
      final numberPart = parts.last;
      final currentNumber = int.tryParse(numberPart);

      if (currentNumber != null) {
        for (int i = 1; i <= count; i++) {
          predictions.add('${prefix}_${currentNumber + i}');
        }
      }
    }

    return predictions;
  }

  List<String> _predictByPattern(String currentKey, int count) {
    final predictions = <String>[];
    final parts = currentKey.split('_');

    if (parts.isNotEmpty) {
      final prefix = parts[0];
      final pattern = _accessPatterns[prefix];

      if (pattern != null && pattern.isNotEmpty) {
        final currentIndex = pattern.lastIndexOf(currentKey);
        if (currentIndex >= 0 && currentIndex < pattern.length - 1) {
          // 找到当前键之后最常访问的键
          final nextKeys = pattern.skip(currentIndex + 1).take(count);
          predictions.addAll(nextKeys);
        }
      }
    }

    return predictions;
  }
}

/// 缓存优化器
class CacheOptimizer {
  static CacheOptimizer? _instance;

  late final AdvancedCacheManager _cacheManager;

  // 优化配置
  CacheOptimizationStrategy _strategy = CacheOptimizationStrategy.arc;
  AccessPattern _detectedPattern = AccessPattern.mixed;

  // 统计信息
  final Map<String, CacheItemStats> _itemStats = {};
  final CachePrefetcher _prefetcher = CachePrefetcher();

  // ARC缓存实例（用于热数据）
  late final ARCCache<String, dynamic> _hotCache;

  // 性能监控
  int _totalRequests = 0;
  int _cacheHits = 0;
  int _cacheMisses = 0;
  int _prefetchHits = 0;

  CacheOptimizer._internal() {
    _cacheManager = AdvancedCacheManager();
    _hotCache = ARCCache(1000); // 热数据缓存容量

    _startOptimizationTimer();
  }

  factory CacheOptimizer() {
    _instance ??= CacheOptimizer._internal();
    return _instance!;
  }

  /// 设置优化策略
  void setStrategy(CacheOptimizationStrategy strategy) {
    _strategy = strategy;
    AppLogger.instance.debug(
      '[CACHE OPTIMIZER] Strategy changed to: $strategy',
    );
  }

  /// 智能缓存获取
  Future<T?> smartGet<T>(String key, CacheType type) async {
    _totalRequests++;

    // 记录访问统计
    _recordAccess(key);

    // 首先检查热缓存
    if (_isHotData(key)) {
      final hotResult = _hotCache.get(key);
      if (hotResult != null) {
        _cacheHits++;
        return hotResult as T?;
      }
    }

    // 从主缓存获取
    final result = await _cacheManager.get<T>(key, type);

    if (result != null) {
      _cacheHits++;

      // 如果是热数据，加入热缓存
      if (_isHotData(key)) {
        _hotCache.put(key, result);
      }

      // 触发预取
      _triggerPrefetch(key, type);
    } else {
      _cacheMisses++;
    }

    return result;
  }

  /// 智能缓存设置
  Future<void> smartPut<T>(
    String key,
    T data,
    CacheType type, {
    Duration? expireDuration,
  }) async {
    // 记录访问统计
    _recordAccess(key);

    // 根据策略决定缓存位置
    if (_shouldCacheInHot(key, data)) {
      _hotCache.put(key, data);
    }

    // 保存到主缓存
    await _cacheManager.put(key, data, type, expireDuration: expireDuration);

    // 记录访问模式
    _prefetcher.recordAccess(key);
  }

  /// 执行缓存优化
  Future<void> optimize() async {
    try {
      AppLogger.instance.debug(
        '[CACHE OPTIMIZER] Starting cache optimization...',
      );

      // 1. 检测访问模式
      _detectAccessPattern();

      // 2. 根据模式调整策略
      _adjustStrategy();

      // 3. 清理低效缓存
      await _cleanupIneffectiveCache();

      // 4. 预取热点数据
      await _prefetchHotData();

      // 5. 重新组织缓存结构
      await _reorganizeCache();

      AppLogger.instance.debug(
        '[CACHE OPTIMIZER] Cache optimization completed',
      );
      _logPerformanceStats();
    } catch (e) {
      AppLogger.instance.debug(
        '[CACHE OPTIMIZER ERROR] Optimization failed: $e',
      );
    }
  }

  /// 获取缓存性能统计
  Map<String, dynamic> getPerformanceStats() {
    final hitRate = _totalRequests > 0 ? _cacheHits / _totalRequests : 0.0;
    final prefetchEffectiveness = _cacheHits > 0
        ? _prefetchHits / _cacheHits
        : 0.0;

    return {
      'totalRequests': _totalRequests,
      'cacheHits': _cacheHits,
      'cacheMisses': _cacheMisses,
      'hitRate': hitRate,
      'prefetchHits': _prefetchHits,
      'prefetchEffectiveness': prefetchEffectiveness,
      'strategy': _strategy.toString(),
      'detectedPattern': _detectedPattern.toString(),
      'hotCacheSize': _hotCache.length,
      'trackedItems': _itemStats.length,
    };
  }

  /// 记录访问
  void _recordAccess(String key) {
    _itemStats[key] ??= CacheItemStats();
    _itemStats[key]!.recordAccess();

    // 限制统计信息数量
    if (_itemStats.length > 10000) {
      _cleanupOldStats();
    }
  }

  /// 检测访问模式
  void _detectAccessPattern() {
    if (_itemStats.isEmpty) return;

    // 分析访问频率分布
    final frequencies = _itemStats.values
        .map((s) => s.accessFrequency)
        .toList();
    frequencies.sort((a, b) => b.compareTo(a));

    // 检测是否有明显的热点
    if (frequencies.length > 10) {
      final top10Avg = frequencies.take(10).fold(0.0, (a, b) => a + b) / 10;
      final totalAvg =
          frequencies.fold(0.0, (a, b) => a + b) / frequencies.length;

      if (top10Avg > totalAvg * 5) {
        _detectedPattern = AccessPattern.hotspot;
      } else {
        _detectedPattern = AccessPattern.mixed;
      }
    }

    // 分析访问顺序
    final sequentialCount = _countSequentialAccess();
    final totalAccess = _itemStats.values.fold(
      0,
      (sum, stats) => sum + stats.accessCount,
    );

    if (sequentialCount > totalAccess * 0.7) {
      _detectedPattern = AccessPattern.sequential;
    } else if (sequentialCount < totalAccess * 0.3) {
      _detectedPattern = AccessPattern.random;
    }
  }

  /// 计算顺序访问数量
  int _countSequentialAccess() {
    int sequentialCount = 0;
    final keys = _itemStats.keys.toList();
    keys.sort();

    for (int i = 0; i < keys.length - 1; i++) {
      final current = keys[i];
      final next = keys[i + 1];

      if (_isSequential(current, next)) {
        sequentialCount += _itemStats[current]!.accessCount;
      }
    }

    return sequentialCount;
  }

  /// 判断是否为顺序访问
  bool _isSequential(String key1, String key2) {
    final parts1 = key1.split('_');
    final parts2 = key2.split('_');

    if (parts1.length >= 2 && parts2.length >= 2) {
      final prefix1 = parts1[0];
      final prefix2 = parts2[0];

      if (prefix1 == prefix2) {
        final num1 = int.tryParse(parts1.last);
        final num2 = int.tryParse(parts2.last);

        if (num1 != null && num2 != null) {
          return (num2 - num1).abs() == 1;
        }
      }
    }

    return false;
  }

  /// 根据模式调整策略
  void _adjustStrategy() {
    switch (_detectedPattern) {
      case AccessPattern.sequential:
        _strategy = CacheOptimizationStrategy.fifo;
        break;
      case AccessPattern.hotspot:
        _strategy = CacheOptimizationStrategy.lfu;
        break;
      case AccessPattern.random:
        _strategy = CacheOptimizationStrategy.arc;
        break;
      case AccessPattern.mixed:
        _strategy = CacheOptimizationStrategy.arc;
        break;
    }
  }

  /// 清理低效缓存
  Future<void> _cleanupIneffectiveCache() async {
    final lowEfficiencyKeys = <String>[];
    final cutoffTime = DateTime.now().subtract(const Duration(hours: 24));

    for (final entry in _itemStats.entries) {
      final stats = entry.value;

      // 找出访问频率低且长时间未访问的项
      if (stats.accessFrequency < 0.1 &&
          stats.lastAccessTime.isBefore(cutoffTime)) {
        lowEfficiencyKeys.add(entry.key);
      }
    }

    // 清理这些低效缓存
    for (final key in lowEfficiencyKeys) {
      final cacheType = _parseCacheType(key);
      await _cacheManager.remove(key, cacheType);
      _itemStats.remove(key);
    }

    AppLogger.instance.debug(
      '[CACHE OPTIMIZER] Cleaned ${lowEfficiencyKeys.length} low-efficiency cache items',
    );
  }

  /// 预取热点数据
  Future<void> _prefetchHotData() async {
    final hotKeys = _getHotKeys(50); // 获取前50个热点键

    for (final key in hotKeys) {
      final predictions = _prefetcher.predictNextKeys(key, 3);

      for (final predictedKey in predictions) {
        final cacheType = _parseCacheType(predictedKey);
        final cached = await _cacheManager.get(predictedKey, cacheType);

        if (cached == null) {
          // 这里可以实现实际的数据预取逻辑
          // 例如：从数据源预取数据并缓存
          AppLogger.instance.debug(
            '[CACHE OPTIMIZER] Would prefetch: $predictedKey',
          );
        } else {
          _prefetchHits++;
        }
      }
    }
  }

  /// 重新组织缓存结构
  Future<void> _reorganizeCache() async {
    // 根据访问频率重新组织热缓存
    final hotKeys = _getHotKeys(1000);

    for (final key in hotKeys) {
      if (!_hotCache._t1.containsKey(key) && !_hotCache._t2.containsKey(key)) {
        final cacheType = _parseCacheType(key);
        final data = await _cacheManager.get(key, cacheType);

        if (data != null) {
          _hotCache.put(key, data);
        }
      }
    }
  }

  /// 获取热点键
  List<String> _getHotKeys(int count) {
    final sortedEntries = _itemStats.entries.toList()
      ..sort(
        (a, b) => b.value.accessFrequency.compareTo(a.value.accessFrequency),
      );

    return sortedEntries.take(count).map((e) => e.key).toList();
  }

  /// 判断是否为热数据
  bool _isHotData(String key) {
    final stats = _itemStats[key];
    if (stats == null) return false;

    return stats.accessFrequency > 1.0 || stats.accessCount > 10;
  }

  /// 判断是否应该缓存到热缓存
  bool _shouldCacheInHot<T>(String key, T data) {
    // 根据数据大小和访问频率决定
    final stats = _itemStats[key];
    final dataSize = _calculateDataSize(data);

    // 小数据且访问频率高的优先进入热缓存
    return dataSize < 10 * 1024 && (stats?.accessFrequency ?? 0) > 0.5;
  }

  /// 计算数据大小（简化版）
  int _calculateDataSize(dynamic data) {
    if (data is String) {
      return data.length * 2; // UTF-16
    } else if (data is List) {
      return data.length * 8; // 估算
    } else {
      return 1024; // 默认1KB
    }
  }

  /// 解析缓存类型
  CacheType _parseCacheType(String key) {
    if (key.startsWith('chapterContent_')) return CacheType.chapterContent;
    if (key.startsWith('bookCover_')) return CacheType.bookCover;
    if (key.startsWith('networkImage_')) return CacheType.networkImage;
    if (key.startsWith('searchResult_')) return CacheType.searchResult;
    if (key.startsWith('bookInfo_')) return CacheType.bookInfo;
    if (key.startsWith('tocCache_')) return CacheType.tocCache;
    return CacheType.chapterContent;
  }

  /// 清理旧统计信息
  void _cleanupOldStats() {
    final cutoffTime = DateTime.now().subtract(const Duration(days: 7));
    final oldKeys = _itemStats.entries
        .where((entry) => entry.value.lastAccessTime.isBefore(cutoffTime))
        .map((entry) => entry.key)
        .toList();

    for (final key in oldKeys) {
      _itemStats.remove(key);
    }

    AppLogger.instance.debug(
      '[CACHE OPTIMIZER] Cleaned ${oldKeys.length} old stats',
    );
  }

  /// 触发预取
  void _triggerPrefetch(String key, CacheType type) {
    // 异步预取，不阻塞当前请求
    Future.microtask(() async {
      final predictions = _prefetcher.predictNextKeys(key, 2);

      for (final predictedKey in predictions) {
        final cached = await _cacheManager.get(predictedKey, type);
        if (cached != null) {
          _prefetchHits++;
        }
      }
    });
  }

  /// 启动优化定时器
  void _startOptimizationTimer() {
    // 每30分钟自动优化一次
    Future.delayed(const Duration(minutes: 30), () {
      optimize();
      _startOptimizationTimer();
    });
  }

  /// 输出性能统计日志
  void _logPerformanceStats() {
    final stats = getPerformanceStats();
    AppLogger.instance.debug('[CACHE OPTIMIZER] Performance Stats: $stats');
  }
}
