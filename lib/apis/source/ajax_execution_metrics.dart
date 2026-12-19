/// Ajax 执行性能指标
///
/// 功能:
/// 1. 记录迭代次数和请求数量
/// 2. 记录缓存命中情况
/// 3. 记录各阶段执行时间
/// 4. 计算性能统计数据
class AjaxExecutionMetrics {
  AjaxExecutionMetrics();

  /// 总迭代次数
  int totalIterations = 0;

  /// 总请求数量
  int totalRequests = 0;

  /// 缓存命中次数
  int cacheHits = 0;

  /// 缓存未命中次数
  int cacheMisses = 0;

  /// JavaScript 执行时间（毫秒）
  final List<int> jsExecutionTimes = [];

  /// 网络请求时间（毫秒）
  final List<int> networkRequestTimes = [];

  /// 整体开始时间
  DateTime? _startTime;

  /// 整体结束时间
  DateTime? _endTime;

  /// 记录开始时间
  void recordStart() {
    _startTime = DateTime.now();
  }

  /// 记录结束时间
  void recordEnd() {
    _endTime = DateTime.now();
  }

  /// 记录迭代
  void recordIteration() {
    totalIterations++;
  }

  /// 记录缓存命中
  void recordCacheHit() {
    cacheHits++;
  }

  /// 记录缓存未命中
  void recordCacheMiss() {
    cacheMisses++;
  }

  /// 记录 JavaScript 执行时间
  ///
  /// 参数:
  /// - [durationMs]: 执行时间（毫秒）
  void recordJsExecutionTime(int durationMs) {
    jsExecutionTimes.add(durationMs);
  }

  /// 记录网络请求时间
  ///
  /// 参数:
  /// - [durationMs]: 请求时间（毫秒）
  void recordNetworkRequestTime(int durationMs) {
    networkRequestTimes.add(durationMs);
    totalRequests++;
  }

  /// 计算缓存命中率
  ///
  /// 返回:
  /// - double: 缓存命中率（0.0-1.0）
  double get cacheHitRate {
    final total = cacheHits + cacheMisses;
    if (total == 0) return 0.0;
    return cacheHits / total;
  }

  /// 计算总 JavaScript 执行时间（毫秒）
  int get totalJsExecutionTime {
    return jsExecutionTimes.fold(0, (sum, time) => sum + time);
  }

  /// 计算总网络请求时间（毫秒）
  int get totalNetworkRequestTime {
    return networkRequestTimes.fold(0, (sum, time) => sum + time);
  }

  /// 计算端到端总时间（毫秒）
  int get totalDuration {
    if (_startTime == null || _endTime == null) return 0;
    return _endTime!.difference(_startTime!).inMilliseconds;
  }

  /// 计算平均 JavaScript 执行时间（毫秒）
  double get averageJsExecutionTime {
    if (jsExecutionTimes.isEmpty) return 0.0;
    return totalJsExecutionTime / jsExecutionTimes.length;
  }

  /// 计算平均网络请求时间（毫秒）
  double get averageNetworkRequestTime {
    if (networkRequestTimes.isEmpty) return 0.0;
    return totalNetworkRequestTime / networkRequestTimes.length;
  }

  /// 生成性能摘要
  ///
  /// 返回:
  /// - `Map<String, dynamic>`: 性能摘要数据
  Map<String, dynamic> toSummary() {
    return {
      '总迭代次数': totalIterations,
      '总请求数': totalRequests,
      '缓存命中数': cacheHits,
      '缓存未命中数': cacheMisses,
      '缓存命中率': '${(cacheHitRate * 100).toStringAsFixed(1)}%',
      'JS执行总时间': '${totalJsExecutionTime}ms',
      'JS平均执行时间': '${averageJsExecutionTime.toStringAsFixed(1)}ms',
      '网络请求总时间': '${totalNetworkRequestTime}ms',
      '网络平均请求时间': '${averageNetworkRequestTime.toStringAsFixed(1)}ms',
      '端到端总时间': '${totalDuration}ms',
    };
  }

  /// 生成格式化的性能摘要字符串
  ///
  /// 返回:
  /// - String: 格式化的性能摘要
  String toFormattedString() {
    final summary = toSummary();
    final buffer = StringBuffer();
    buffer.writeln('[AJAX性能摘要]');
    summary.forEach((key, value) {
      buffer.writeln('  $key: $value');
    });
    return buffer.toString();
  }

  /// 重置所有指标
  void reset() {
    totalIterations = 0;
    totalRequests = 0;
    cacheHits = 0;
    cacheMisses = 0;
    jsExecutionTimes.clear();
    networkRequestTimes.clear();
    _startTime = null;
    _endTime = null;
  }
}
