import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

/// 域名请求策略类型（2级简化版）
///
/// 简单直接：HTTP 失败就用 WebView
enum DomainStrategyType {
  /// HTTP 请求（默认，只带书源配置的头 + Cookie）
  http(0),

  /// WebView（处理 JS 渲染/反爬/登录态）
  webView(1);

  final int priority;
  const DomainStrategyType(this.priority);

  /// 是否需要 WebView
  bool get requiresWebView => this == webView;
}

/// 域名策略记录
///
/// 记录单个域名的最佳请求策略和相关统计信息
class DomainStrategyRecord {
  /// 当前最佳策略
  DomainStrategyType strategy;

  /// 策略更新时间
  DateTime updatedAt;

  /// 连续成功次数（用于策略降级判断）
  int consecutiveSuccesses;

  /// 连续失败次数（用于策略升级判断）
  int consecutiveFailures;

  /// 总请求次数
  int totalRequests;

  /// 成功请求次数
  int successfulRequests;

  /// 最后一次失败原因
  String? lastFailureReason;

  /// 是否需要 Cookie 注入
  bool requiresCookieInjection;

  /// 是否有 Cloudflare 保护
  bool hasCloudflareProtection;

  DomainStrategyRecord({
    this.strategy = DomainStrategyType.http,
    DateTime? updatedAt,
    this.consecutiveSuccesses = 0,
    this.consecutiveFailures = 0,
    this.totalRequests = 0,
    this.successfulRequests = 0,
    this.lastFailureReason,
    this.requiresCookieInjection = false,
    this.hasCloudflareProtection = false,
  }) : updatedAt = updatedAt ?? DateTime.now();

  /// 成功率
  double get successRate =>
      totalRequests > 0 ? successfulRequests / totalRequests : 0.0;

  /// 是否过期（默认 24 小时）
  bool isExpired({Duration expiry = const Duration(hours: 24)}) {
    return DateTime.now().difference(updatedAt) > expiry;
  }

  /// 记录成功
  void recordSuccess() {
    totalRequests++;
    successfulRequests++;
    consecutiveSuccesses++;
    consecutiveFailures = 0;
    updatedAt = DateTime.now();
  }

  /// 记录失败
  void recordFailure(String reason) {
    totalRequests++;
    consecutiveFailures++;
    consecutiveSuccesses = 0;
    lastFailureReason = reason;
    updatedAt = DateTime.now();
  }

  /// 升级策略（更重的策略）
  bool upgradeStrategy() {
    final nextPriority = strategy.priority + 1;
    final nextStrategy = DomainStrategyType.values.where(
      (s) => s.priority == nextPriority,
    );

    if (nextStrategy.isNotEmpty) {
      strategy = nextStrategy.first;
      consecutiveFailures = 0;
      updatedAt = DateTime.now();
      return true;
    }
    return false;
  }

  /// 降级策略（更轻的策略）
  bool downgradeStrategy() {
    final prevPriority = strategy.priority - 1;
    final prevStrategy = DomainStrategyType.values.where(
      (s) => s.priority == prevPriority,
    );

    if (prevStrategy.isNotEmpty) {
      strategy = prevStrategy.first;
      consecutiveSuccesses = 0;
      updatedAt = DateTime.now();
      return true;
    }
    return false;
  }

  @override
  String toString() {
    return 'DomainStrategyRecord('
        'strategy: ${strategy.name}, '
        'successRate: ${(successRate * 100).toStringAsFixed(1)}%, '
        'total: $totalRequests, '
        'cf: $hasCloudflareProtection, '
        'cookie: $requiresCookieInjection)';
  }
}

/// 域名策略缓存管理器
///
/// [P1-1] 实现域名级别的请求策略缓存，避免重复试错
///
/// 核心功能：
/// - 记录每个域名的最佳请求策略
/// - 根据成功/失败自动调整策略
/// - 支持策略过期和重置
/// - 对齐 Android 原版的域名策略逻辑
class DomainStrategyCache {
  static final DomainStrategyCache _instance = DomainStrategyCache._internal();
  static DomainStrategyCache get instance => _instance;

  /// 域名策略缓存（domain -> record）
  final Map<String, DomainStrategyRecord> _cache = {};

  /// 策略升级阈值（连续失败次数）
  static const int upgradeThreshold = 2;

  /// 策略降级阈值（连续成功次数）
  static const int downgradeThreshold = 5;

  /// 缓存过期时间
  static const Duration cacheExpiry = Duration(hours: 24);

  /// 最大缓存条目数
  static const int maxCacheSize = 500;

  DomainStrategyCache._internal();

  /// 获取域名的当前策略
  ///
  /// [url] 请求 URL
  /// [defaultStrategy] 默认策略（如果没有缓存记录）
  ///
  /// 返回当前最佳策略
  DomainStrategyType getStrategy(
    String url, {
    DomainStrategyType defaultStrategy = DomainStrategyType.http,
  }) {
    final domain = _extractDomain(url);
    final record = _cache[domain];

    if (record == null) {
      return defaultStrategy;
    }

    // 检查是否过期
    if (record.isExpired(expiry: cacheExpiry)) {
      if (kDebugMode) {
        developer.log(
          '[DomainStrategyCache] 策略过期，重置: $domain',
          name: 'DomainStrategyCache',
        );
      }
      // 过期后降级到默认策略
      record.strategy = defaultStrategy;
      record.consecutiveSuccesses = 0;
      record.consecutiveFailures = 0;
      record.updatedAt = DateTime.now();
    }

    return record.strategy;
  }

  /// 获取域名的完整策略记录
  DomainStrategyRecord? getRecord(String url) {
    final domain = _extractDomain(url);
    return _cache[domain];
  }

  /// 记录请求成功
  ///
  /// [url] 请求 URL
  /// [usedStrategy] 使用的策略
  ///
  /// 如果连续成功达到阈值，可能会降级策略
  void recordSuccess(String url, DomainStrategyType usedStrategy) {
    final domain = _extractDomain(url);
    final record = _getOrCreateRecord(domain);

    record.strategy = usedStrategy;
    record.recordSuccess();

    // 检查是否可以降级（使用更轻的策略）
    if (record.consecutiveSuccesses >= downgradeThreshold) {
      if (record.downgradeStrategy()) {
        if (kDebugMode) {
          developer.log(
            '[DomainStrategyCache] 策略降级: $domain -> ${record.strategy.name}',
            name: 'DomainStrategyCache',
          );
        }
      }
    }

    if (kDebugMode) {
      developer.log(
        '[DomainStrategyCache] 记录成功: $domain (${usedStrategy.name}), '
        '连续成功: ${record.consecutiveSuccesses}',
        name: 'DomainStrategyCache',
      );
    }
  }

  /// 记录请求失败
  ///
  /// [url] 请求 URL
  /// [usedStrategy] 使用的策略
  /// [reason] 失败原因
  /// [isCloudflare] 是否检测到 Cloudflare
  /// [requiresCookie] 是否需要 Cookie 注入
  ///
  /// 如果连续失败达到阈值，会升级策略
  void recordFailure(
    String url,
    DomainStrategyType usedStrategy,
    String reason, {
    bool isCloudflare = false,
    bool requiresCookie = false,
  }) {
    final domain = _extractDomain(url);
    final record = _getOrCreateRecord(domain);

    record.strategy = usedStrategy;
    record.recordFailure(reason);

    // 更新特征标记
    if (isCloudflare) {
      record.hasCloudflareProtection = true;
    }
    if (requiresCookie) {
      record.requiresCookieInjection = true;
    }

    // 检查是否需要升级（使用更重的策略）
    if (record.consecutiveFailures >= upgradeThreshold) {
      if (record.upgradeStrategy()) {
        if (kDebugMode) {
          developer.log(
            '[DomainStrategyCache] 策略升级: $domain -> ${record.strategy.name}',
            name: 'DomainStrategyCache',
          );
        }
      }
    }

    if (kDebugMode) {
      developer.log(
        '[DomainStrategyCache] 记录失败: $domain (${usedStrategy.name}), '
        '原因: $reason, 连续失败: ${record.consecutiveFailures}',
        name: 'DomainStrategyCache',
      );
    }
  }

  /// 标记域名需要 WebView
  void markRequiresWebView(String url) {
    final domain = _extractDomain(url);
    final record = _getOrCreateRecord(domain);

    if (!record.strategy.requiresWebView) {
      record.strategy = DomainStrategyType.webView;
      record.updatedAt = DateTime.now();

      if (kDebugMode) {
        developer.log(
          '[DomainStrategyCache] 标记需要 WebView: $domain',
          name: 'DomainStrategyCache',
        );
      }
    }
  }

  /// 标记域名有 Cloudflare 保护（直接升级到 WebView）
  void markCloudflareProtected(String url) {
    final domain = _extractDomain(url);
    final record = _getOrCreateRecord(domain);

    record.hasCloudflareProtection = true;
    record.strategy = DomainStrategyType.webView;
    record.updatedAt = DateTime.now();

    if (kDebugMode) {
      developer.log(
        '[DomainStrategyCache] 标记 Cloudflare 保护: $domain',
        name: 'DomainStrategyCache',
      );
    }
  }

  /// 重置域名策略
  void resetStrategy(String url) {
    final domain = _extractDomain(url);
    _cache.remove(domain);

    if (kDebugMode) {
      developer.log(
        '[DomainStrategyCache] 重置策略: $domain',
        name: 'DomainStrategyCache',
      );
    }
  }

  /// 清除所有缓存
  void clearAll() {
    _cache.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[DomainStrategyCache] 清除所有缓存');
    }
  }

  /// 清除过期缓存
  void clearExpired() {
    final expiredDomains = <String>[];

    for (final entry in _cache.entries) {
      if (entry.value.isExpired(expiry: cacheExpiry)) {
        expiredDomains.add(entry.key);
      }
    }

    for (final domain in expiredDomains) {
      _cache.remove(domain);
    }

    if (kDebugMode && expiredDomains.isNotEmpty) {
      developer.log(
        '[DomainStrategyCache] 清除 ${expiredDomains.length} 个过期缓存',
        name: 'DomainStrategyCache',
      );
    }
  }

  /// 获取缓存统计信息
  Map<String, dynamic> getStats() {
    int totalDomains = _cache.length;
    int cloudflareProtected = 0;
    int requiresCookie = 0;
    Map<DomainStrategyType, int> strategyDistribution = {};

    for (final record in _cache.values) {
      if (record.hasCloudflareProtection) cloudflareProtected++;
      if (record.requiresCookieInjection) requiresCookie++;

      strategyDistribution[record.strategy] =
          (strategyDistribution[record.strategy] ?? 0) + 1;
    }

    return {
      'totalDomains': totalDomains,
      'cloudflareProtected': cloudflareProtected,
      'requiresCookie': requiresCookie,
      'strategyDistribution': strategyDistribution.map(
        (k, v) => MapEntry(k.name, v),
      ),
    };
  }

  /// 获取或创建域名记录
  DomainStrategyRecord _getOrCreateRecord(String domain) {
    if (!_cache.containsKey(domain)) {
      // 检查缓存大小，必要时清理
      if (_cache.length >= maxCacheSize) {
        _evictOldest();
      }
      _cache[domain] = DomainStrategyRecord();
    }
    return _cache[domain]!;
  }

  /// 淘汰最旧的缓存条目
  void _evictOldest() {
    if (_cache.isEmpty) return;

    String? oldestDomain;
    DateTime? oldestTime;

    for (final entry in _cache.entries) {
      if (oldestTime == null || entry.value.updatedAt.isBefore(oldestTime)) {
        oldestTime = entry.value.updatedAt;
        oldestDomain = entry.key;
      }
    }

    if (oldestDomain != null) {
      _cache.remove(oldestDomain);

      if (kDebugMode) {
        developer.log(
          '[DomainStrategyCache] 淘汰最旧缓存: $oldestDomain',
          name: 'DomainStrategyCache',
        );
      }
    }
  }

  /// 提取域名
  String _extractDomain(String url) {
    try {
      final uri = Uri.parse(url);
      var host = uri.host.toLowerCase();

      // 移除 www 前缀
      if (host.startsWith('www.')) {
        host = host.substring(4);
      }

      return host;
    } catch (e) {
      // 解析失败，返回原始 URL 的一部分
      return url.replaceAll(RegExp(r'^https?://'), '').split('/').first;
    }
  }
}
