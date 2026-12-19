import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

/// 令牌桶算法实现
///
/// 用于控制请求频率:
/// - 容量(capacity): 桶中最多可存储的令牌数
/// - 补充速率(refillRate): 每秒补充的令牌数
/// - 突发支持: 当桶中有足够令牌时,允许瞬时发送多个请求
/// - 平滑限流: 长期平均速率受refillRate控制
class TokenBucket {
  /// 令牌桶容量
  final double capacity;

  /// 令牌补充速率(令牌/秒)
  final double refillRate;

  /// 当前令牌数
  double _tokens;

  /// 上次补充时间
  DateTime _lastRefill;

  TokenBucket({required this.capacity, required this.refillRate})
    : _tokens = capacity,
      _lastRefill = DateTime.now();

  /// 获取一个令牌(异步等待)
  ///
  /// 如果当前有令牌,立即返回
  /// 如果没有令牌,计算需要等待的时间并延迟返回
  Future<void> acquire() async {
    // 补充令牌
    _refill();

    // 如果有足够的令牌,直接消耗
    if (_tokens >= 1.0) {
      _tokens -= 1.0;
      return;
    }

    // 计算需要等待的时间
    final tokensNeeded = 1.0 - _tokens;
    final waitSeconds = tokensNeeded / refillRate;
    final waitTime = Duration(milliseconds: (waitSeconds * 1000).ceil());

    AppLogger.instance.debug(
      '[TokenBucket] 令牌不足,需等待 ${waitTime.inMilliseconds}ms '
      '(当前令牌: ${_tokens.toStringAsFixed(2)}, 补充速率: $refillRate/s)',
    );

    // 等待令牌补充
    await Future.delayed(waitTime);

    // 补充后再次尝试消耗
    _refill();
    _tokens -= 1.0;
  }

  /// 补充令牌
  ///
  /// 根据距离上次补充的时间,按refillRate补充令牌
  /// 令牌数不会超过capacity
  void _refill() {
    final now = DateTime.now();
    final elapsedSeconds = now.difference(_lastRefill).inMilliseconds / 1000.0;

    // 计算应补充的令牌数
    final tokensToAdd = elapsedSeconds * refillRate;

    // 更新令牌数(不超过容量)
    _tokens = math.min(capacity, _tokens + tokensToAdd);

    // 更新上次补充时间
    _lastRefill = now;
  }

  /// 获取当前令牌数(用于调试)
  double get currentTokens {
    _refill();
    return _tokens;
  }

  @override
  String toString() {
    return 'TokenBucket(capacity: $capacity, refillRate: $refillRate, '
        'current: ${currentTokens.toStringAsFixed(2)})';
  }
}

/// 请求统计信息
///
/// 用于记录书源的请求历史,计算成功率和失败率
class RequestStats {
  /// 请求记录(成功/失败),最多保留最近50条
  final Queue<bool> _requestHistory = Queue<bool>();

  /// 最大历史记录数
  static const int _maxHistorySize = 50;

  /// 记录一次请求结果
  void recordRequest({required bool success}) {
    _requestHistory.addLast(success);

    // 保持历史记录大小
    if (_requestHistory.length > _maxHistorySize) {
      _requestHistory.removeFirst();
    }
  }

  /// 计算成功率
  double get successRate {
    if (_requestHistory.isEmpty) return 1.0;

    final successCount = _requestHistory.where((success) => success).length;
    return successCount / _requestHistory.length;
  }

  /// 计算失败率
  double get failureRate => 1.0 - successRate;

  /// 获取总请求数
  int get totalRequests => _requestHistory.length;

  /// 清空统计
  void reset() {
    _requestHistory.clear();
  }

  @override
  String toString() {
    return 'RequestStats(total: $totalRequests, '
        'success: ${(successRate * 100).toStringAsFixed(1)}%, '
        'failure: ${(failureRate * 100).toStringAsFixed(1)}%)';
  }
}

/// 书源频率限制配置
class RateLimitConfig {
  /// 每分钟请求数限制 (0表示不限制)
  final int requestsPerMinute;

  /// 最小延迟(毫秒)
  final int minDelayMs;

  /// 最大延迟(毫秒)
  final int maxDelayMs;

  /// 是否启用自适应延迟
  final bool enableAdaptiveDelay;

  const RateLimitConfig({
    this.requestsPerMinute = 30,
    this.minDelayMs = 50,
    this.maxDelayMs = 500,
    this.enableAdaptiveDelay = true,
  });

  /// 从JSON解析
  factory RateLimitConfig.fromJson(Map<String, dynamic> json) {
    return RateLimitConfig(
      requestsPerMinute: json['requestsPerMinute'] as int? ?? 30,
      minDelayMs: json['minDelayMs'] as int? ?? 50,
      maxDelayMs: json['maxDelayMs'] as int? ?? 500,
      enableAdaptiveDelay: json['enableAdaptiveDelay'] as bool? ?? true,
    );
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return {
      'requestsPerMinute': requestsPerMinute,
      'minDelayMs': minDelayMs,
      'maxDelayMs': maxDelayMs,
      'enableAdaptiveDelay': enableAdaptiveDelay,
    };
  }
}

/// 频率限制管理器
///
/// 职责:
/// 1. 为每个书源维护独立的令牌桶
/// 2. 记录请求统计信息
/// 3. 根据失败率自适应调整延迟
/// 4. 支持全局默认配置和书源级别配置
class RateLimitManager {
  /// 每个书源的令牌桶
  final Map<String, TokenBucket> _buckets = {};

  /// 每个书源的请求统计
  final Map<String, RequestStats> _stats = {};

  /// 全局默认配置
  RateLimitConfig _defaultConfig = const RateLimitConfig();

  /// 书源级别配置
  final Map<String, RateLimitConfig> _sourceConfigs = {};

  /// 随机数生成器
  final math.Random _random = math.Random();

  /// 单例实例
  static final RateLimitManager _instance = RateLimitManager._internal();

  factory RateLimitManager() => _instance;

  RateLimitManager._internal();

  /// 设置全局默认配置
  void setDefaultConfig(RateLimitConfig config) {
    _defaultConfig = config;
    AppLogger.instance.debug('[RateLimit] 更新全局默认配置: $config');

    // 清空现有令牌桶,使新配置生效
    _buckets.clear();
  }

  /// 设置书源级别配置
  void setSourceConfig(String sourceUrl, RateLimitConfig config) {
    _sourceConfigs[sourceUrl] = config;
    AppLogger.instance.debug('[RateLimit] 更新书源配置: $sourceUrl -> $config');

    // 移除该书源的令牌桶,使新配置生效
    _buckets.remove(sourceUrl);
  }

  /// 获取书源配置(优先使用书源级别,否则使用全局默认)
  RateLimitConfig _getConfig(String sourceUrl) {
    return _sourceConfigs[sourceUrl] ?? _defaultConfig;
  }

  /// 获取或创建令牌桶
  TokenBucket _getBucket(String sourceUrl) {
    return _buckets.putIfAbsent(sourceUrl, () {
      final config = _getConfig(sourceUrl);

      // 如果requestsPerMinute为0,表示不限制
      if (config.requestsPerMinute <= 0) {
        AppLogger.instance.debug('[RateLimit] 书源 $sourceUrl 不限制频率');
        // 创建一个容量和速率都很大的桶,等同于不限制
        return TokenBucket(capacity: 1000.0, refillRate: 1000.0);
      }

      // 计算令牌补充速率(请求/秒)
      final refillRate = config.requestsPerMinute / 60.0;

      AppLogger.instance.debug(
        '[RateLimit] 为书源 $sourceUrl 创建令牌桶: '
        '${config.requestsPerMinute}请求/分钟 (${refillRate.toStringAsFixed(2)}请求/秒)',
      );

      return TokenBucket(
        capacity: refillRate * 2, // 容量为2秒的令牌数,允许短时突发
        refillRate: refillRate,
      );
    });
  }

  /// 获取或创建请求统计
  RequestStats _getStats(String sourceUrl) {
    return _stats.putIfAbsent(sourceUrl, () => RequestStats());
  }

  /// 等待获取令牌(频率控制入口)
  ///
  /// 1. 从令牌桶获取令牌(可能等待)
  /// 2. 根据失败率计算自适应延迟
  /// 3. 应用随机延迟
  Future<void> acquire(String sourceUrl) async {
    final config = _getConfig(sourceUrl);

    // 如果不限制频率,直接返回
    if (config.requestsPerMinute <= 0) {
      return;
    }

    // 1. 等待令牌
    final bucket = _getBucket(sourceUrl);
    await bucket.acquire();

    // 2. 计算自适应延迟
    if (config.enableAdaptiveDelay) {
      final delay = _calculateAdaptiveDelay(sourceUrl, config);
      if (delay > Duration.zero) {
        AppLogger.instance.debug(
          '[RateLimit] 自适应延迟: ${delay.inMilliseconds}ms '
          '(失败率: ${(_getStats(sourceUrl).failureRate * 100).toStringAsFixed(1)}%)',
        );
        await Future.delayed(delay);
      }
    }
  }

  /// 计算自适应延迟
  ///
  /// 根据历史失败率动态调整延迟:
  /// - 失败率 > 30%: 500-1500ms
  /// - 失败率 > 10%: 200-700ms
  /// - 失败率 <= 10%: 50-250ms
  Duration _calculateAdaptiveDelay(String sourceUrl, RateLimitConfig config) {
    final stats = _getStats(sourceUrl);
    final failureRate = stats.failureRate;

    int minDelay, maxDelay;

    if (failureRate > 0.3) {
      // 高失败率: 大幅增加延迟
      minDelay = 500;
      maxDelay = 1500;
    } else if (failureRate > 0.1) {
      // 中等失败率: 适度增加延迟
      minDelay = 200;
      maxDelay = 700;
    } else {
      // 低失败率: 使用配置的延迟范围
      minDelay = config.minDelayMs;
      maxDelay = config.maxDelayMs;
    }

    // 生成随机延迟
    final delayMs = minDelay + _random.nextInt(maxDelay - minDelay + 1);
    return Duration(milliseconds: delayMs);
  }

  /// 记录请求结果
  ///
  /// 用于自适应延迟的失败率计算
  /// 注意: 仅记录反爬虫相关的失败(403, 429),而非所有失败
  void recordRequest({
    required String sourceUrl,
    required bool success,
    int? statusCode,
  }) {
    final stats = _getStats(sourceUrl);

    // 判断是否为反爬虫相关失败
    final isAntiCrawlerFailure =
        !success && (statusCode == 403 || statusCode == 429);

    // 记录请求结果
    stats.recordRequest(success: !isAntiCrawlerFailure);

    if (kDebugMode && !success) {
      AppLogger.instance.error(
        '[RateLimit] 记录请求失败: $sourceUrl (状态码: $statusCode, '
        '反爬虫失败: $isAntiCrawlerFailure, 当前统计: $stats)',
      );
    }
  }

  /// 重置书源统计
  void resetStats(String sourceUrl) {
    _stats[sourceUrl]?.reset();
    AppLogger.instance.debug('[RateLimit] 重置书源统计: $sourceUrl');
  }

  /// 获取书源统计信息(用于调试)
  RequestStats? getStats(String sourceUrl) {
    return _stats[sourceUrl];
  }

  /// 获取所有书源的统计信息
  Map<String, RequestStats> getAllStats() {
    return Map<String, RequestStats>.unmodifiable(_stats);
  }

  /// 清空所有统计和令牌桶
  void clear() {
    _buckets.clear();
    _stats.clear();
    _sourceConfigs.clear();
    AppLogger.instance.debug('[RateLimit] 清空所有统计和令牌桶');
  }
}
