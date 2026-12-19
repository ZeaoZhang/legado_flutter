import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:synchronized/synchronized.dart';

/// 统一的源级别限流器
///
/// 支持格式:
/// - "5/1000" (1000ms内最多5次)
/// - "1000" (纯延迟，等价于 1次/1000ms)
/// - null 或空 (默认 3次/1000ms)
///
/// 对齐 Android Legado 的源级别限流行为
class SourceRateLimiter {
  /// 源ID (用于日志标识)
  final String sourceId;

  /// 时间窗口内最大请求次数
  final int maxRequests;

  /// 时间窗口长度
  final Duration window;

  /// 请求时间队列 (用于滑动窗口算法)
  final Queue<DateTime> _requestTimes = Queue();

  /// 同步锁 (防止竞态条件)
  final Lock _lock = Lock();

  /// 私有构造函数
  SourceRateLimiter._(this.sourceId, this.maxRequests, this.window);

  /// 从规则字符串解析创建限流器
  ///
  /// [sourceId] 源ID，用于日志和管理
  /// [rateLimit] 限流规则字符串:
  ///   - "5/1000": 1000ms内最多5次
  ///   - "1000": 纯延迟，等价于 1次/1000ms
  ///   - null/空: 默认 3次/1000ms
  factory SourceRateLimiter.fromRule(String sourceId, String? rateLimit) {
    if (rateLimit == null || rateLimit.trim().isEmpty) {
      // 默认: 3次/1000ms
      return SourceRateLimiter._(
        sourceId,
        3,
        const Duration(milliseconds: 1000),
      );
    }

    final trimmed = rateLimit.trim();

    if (trimmed.contains('/')) {
      // 格式: "次数/毫秒" (如 "5/1000")
      final parts = trimmed.split('/');
      final count = int.tryParse(parts[0]) ?? 3;
      final ms = int.tryParse(parts[1]) ?? 1000;
      return SourceRateLimiter._(
        sourceId,
        count.clamp(1, 100), // 限制范围 1-100
        Duration(milliseconds: ms.clamp(100, 60000)), // 限制范围 100ms-60s
      );
    } else {
      // 格式: "毫秒" (纯延迟，等价于 1次/毫秒)
      final ms = int.tryParse(trimmed) ?? 1000;
      return SourceRateLimiter._(
        sourceId,
        1,
        Duration(milliseconds: ms.clamp(100, 60000)),
      );
    }
  }

  /// 执行带限流的请求
  ///
  /// 使用滑动窗口算法:
  /// 1. 清理过期的请求记录
  /// 2. 如果窗口内请求数达到上限，等待最早请求过期
  /// 3. 记录当前请求时间
  /// 4. 执行请求
  Future<T> execute<T>(Future<T> Function() request) async {
    await _lock.synchronized(() async {
      final now = DateTime.now();

      // 清理过期记录
      final cutoff = now.subtract(window);
      while (_requestTimes.isNotEmpty && _requestTimes.first.isBefore(cutoff)) {
        _requestTimes.removeFirst();
      }

      // 如果达到限制，等待最早请求过期
      if (_requestTimes.length >= maxRequests) {
        final oldestRequest = _requestTimes.first;
        final waitUntil = oldestRequest.add(window);
        final waitDuration = waitUntil.difference(DateTime.now());

        if (!waitDuration.isNegative) {
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[SourceRateLimiter] $sourceId 达到限流上限 ($maxRequests/${window.inMilliseconds}ms), '
              '等待 ${waitDuration.inMilliseconds}ms',
            );
          }
          await Future.delayed(waitDuration);
        }

        // 等待后再次清理过期记录
        final newCutoff = DateTime.now().subtract(window);
        while (_requestTimes.isNotEmpty &&
            _requestTimes.first.isBefore(newCutoff)) {
          _requestTimes.removeFirst();
        }
      }

      // 记录当前请求时间
      _requestTimes.add(DateTime.now());

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[SourceRateLimiter] $sourceId 请求通过 '
          '(当前窗口: ${_requestTimes.length}/$maxRequests)',
        );
      }
    });

    // 执行请求 (在锁外执行，避免阻塞其他请求)
    return await request();
  }

  /// 获取当前状态
  Map<String, dynamic> getStatus() {
    return {
      'sourceId': sourceId,
      'maxRequests': maxRequests,
      'windowMs': window.inMilliseconds,
      'currentRequests': _requestTimes.length,
    };
  }

  /// 重置限流器状态
  void reset() {
    _requestTimes.clear();
    if (kDebugMode) {
      AppLogger.instance.debug('[SourceRateLimiter] $sourceId 已重置');
    }
  }
}

/// 源级别限流器管理器
///
/// 单例模式，管理所有源的限流器实例
/// 带有自动清理机制，防止内存泄漏
class SourceRateLimiterManager {
  /// 单例实例
  static final SourceRateLimiterManager instance =
      SourceRateLimiterManager._internal();

  /// 私有构造函数
  SourceRateLimiterManager._internal();

  /// 限流器映射表 (sourceId -> SourceRateLimiter)
  final Map<String, SourceRateLimiter> _limiters = {};

  /// 最后访问时间映射表 (sourceId -> DateTime)
  final Map<String, DateTime> _lastAccess = {};

  /// 同步锁 (保护 _limiters 和 _lastAccess 的并发访问)
  final Lock _lock = Lock();

  /// 清理定时器
  Timer? _cleanupTimer;

  /// 清理间隔 (默认5分钟)
  static const Duration _cleanupInterval = Duration(minutes: 5);

  /// 不活跃超时时间 (默认5分钟不使用则清理)
  static const Duration _inactiveTimeout = Duration(minutes: 5);

  /// 获取或创建指定源的限流器
  ///
  /// [sourceId] 源ID
  /// [rateLimit] 限流规则字符串
  Future<SourceRateLimiter> getLimiter(
    String sourceId,
    String? rateLimit,
  ) async {
    return await _lock.synchronized(() {
      _lastAccess[sourceId] = DateTime.now();

      if (!_limiters.containsKey(sourceId)) {
        _limiters[sourceId] = SourceRateLimiter.fromRule(sourceId, rateLimit);
        _ensureCleanupTimer();

        if (kDebugMode) {
          final limiter = _limiters[sourceId]!;
          AppLogger.instance.debug(
            '[SourceRateLimiterManager] 创建限流器: $sourceId '
            '(${limiter.maxRequests}/${limiter.window.inMilliseconds}ms)',
          );
        }
      }

      return _limiters[sourceId]!;
    });
  }

  /// 同步版本的获取限流器 (用于不需要等待的场景)
  SourceRateLimiter getLimiterSync(String sourceId, String? rateLimit) {
    _lastAccess[sourceId] = DateTime.now();

    if (!_limiters.containsKey(sourceId)) {
      _limiters[sourceId] = SourceRateLimiter.fromRule(sourceId, rateLimit);
      _ensureCleanupTimer();

      if (kDebugMode) {
        final limiter = _limiters[sourceId]!;
        AppLogger.instance.debug(
          '[SourceRateLimiterManager] 创建限流器: $sourceId '
          '(${limiter.maxRequests}/${limiter.window.inMilliseconds}ms)',
        );
      }
    }

    return _limiters[sourceId]!;
  }

  /// 确保清理定时器已启动
  void _ensureCleanupTimer() {
    _cleanupTimer ??= Timer.periodic(_cleanupInterval, (_) {
      _cleanupInactiveLimiters();
    });
  }

  /// 清理不活跃的限流器
  void _cleanupInactiveLimiters() {
    final cutoff = DateTime.now().subtract(_inactiveTimeout);
    final toRemove = <String>[];

    for (final entry in _lastAccess.entries) {
      if (entry.value.isBefore(cutoff)) {
        toRemove.add(entry.key);
      }
    }

    for (final id in toRemove) {
      _limiters.remove(id);
      _lastAccess.remove(id);
    }

    if (kDebugMode && toRemove.isNotEmpty) {
      AppLogger.instance.debug(
        '[SourceRateLimiterManager] 清理了 ${toRemove.length} 个不活跃的限流器: $toRemove',
      );
    }
  }

  /// 获取指定源的限流器状态
  Map<String, dynamic>? getStatus(String sourceId) {
    return _limiters[sourceId]?.getStatus();
  }

  /// 获取所有限流器的状态
  Map<String, Map<String, dynamic>> getAllStatus() {
    return Map.fromEntries(
      _limiters.entries.map(
        (entry) => MapEntry(entry.key, entry.value.getStatus()),
      ),
    );
  }

  /// 重置指定源的限流器
  void resetLimiter(String sourceId) {
    _limiters[sourceId]?.reset();
  }

  /// 移除指定源的限流器
  void removeLimiter(String sourceId) {
    _limiters.remove(sourceId);
    _lastAccess.remove(sourceId);

    if (kDebugMode) {
      AppLogger.instance.debug('[SourceRateLimiterManager] 移除限流器: $sourceId');
    }
  }

  /// 清除所有限流器
  void clearAll() {
    _limiters.clear();
    _lastAccess.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[SourceRateLimiterManager] 已清除所有限流器');
    }
  }

  /// 释放资源
  void dispose() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _limiters.clear();
    _lastAccess.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[SourceRateLimiterManager] 已释放');
    }
  }

  /// 获取当前管理的限流器数量
  int get limiterCount => _limiters.length;
}
