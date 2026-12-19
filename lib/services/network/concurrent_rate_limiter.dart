import 'dart:async';

import 'package:dio/dio.dart' show CancelToken, DioException, RequestOptions;
import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:synchronized/synchronized.dart';

/// 信号量实现
///
/// 用于限制并发操作数量
/// 使用 synchronized 包提供原子操作保护，防止竞态条件
class Semaphore {
  final int maxConcurrent;
  int _currentCount = 0;
  final List<Completer<void>> _waitQueue = [];

  /// 同步锁 (保护 _currentCount 和 _waitQueue 的并发访问)
  final Lock _lock = Lock();

  Semaphore(this.maxConcurrent);

  /// 请求获取信号量
  ///
  /// 如果当前并发数未达到上限，立即返回
  /// 否则等待直到有可用槽位或超时
  Future<void> acquire({Duration? timeout, CancelToken? cancelToken}) async {
    Completer<void>? completer;

    await _lock.synchronized(() {
      if (cancelToken?.isCancelled == true) {
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: ''),
              reason: 'Request cancelled while waiting for rate limit',
            );
      }
      if (_currentCount < maxConcurrent) {
        _currentCount++;
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[Semaphore] Acquired (current: $_currentCount/$maxConcurrent)',
          );
        }
        return;
      }

      // 需要等待，创建 completer 在锁外等待
      completer = Completer<void>();
      _waitQueue.add(completer!);

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[Semaphore] Waiting in queue (position: ${_waitQueue.length}, current: $_currentCount/$maxConcurrent)',
        );
      }
    });

    // 如果不需要等待 (completer 为 null)，直接返回
    if (completer == null) {
      if (cancelToken?.isCancelled == true) {
        release();
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: ''),
              reason: 'Request cancelled while waiting for rate limit',
            );
      }
      return;
    }

    final waiters = <Future<void>>[completer!.future];
    if (cancelToken != null) {
      waiters.add(cancelToken.whenCancel.then<void>((error) => throw error));
    }
    if (timeout != null) {
      waiters.add(
        Future<void>.delayed(
          timeout,
          () => throw TimeoutException('Semaphore acquire timed out'),
        ),
      );
    }

    try {
      await Future.any<void>(waiters);
    } catch (_) {
      var slotWasGranted = false;
      await _lock.synchronized(() {
        if (!_waitQueue.remove(completer)) {
          // release() may have granted this waiter at the same time as
          // cancellation/timeout. Return that reserved slot before bubbling up.
          slotWasGranted = completer!.isCompleted;
        }
      });
      if (slotWasGranted) release();
      rethrow;
    }

    if (cancelToken?.isCancelled == true) {
      release();
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: ''),
            reason: 'Request cancelled while waiting for rate limit',
          );
    }

    return;
  }

  /// 释放信号量
  void release() {
    // 使用 synchronized 但不等待 (fire-and-forget)
    // 因为 release 通常在 finally 块中调用，需要同步语义
    _releaseInternal();
  }

  void _releaseInternal() {
    if (_currentCount <= 0) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[Semaphore] Warning: release() called but count is $_currentCount',
        );
      }
      return;
    }

    _currentCount--;

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[Semaphore] Released (current: $_currentCount/$maxConcurrent, queue: ${_waitQueue.length})',
      );
    }

    // 唤醒等待队列中的下一个
    if (_waitQueue.isNotEmpty) {
      final next = _waitQueue.removeAt(0);
      _currentCount++;
      next.complete();
    }
  }

  /// 获取当前状态
  Map<String, int> getStatus() {
    return {
      'maxConcurrent': maxConcurrent,
      'currentCount': _currentCount,
      'queueLength': _waitQueue.length,
    };
  }
}

/// 并发速率限制器
///
/// 按域名限制并发请求数，防止触发服务器限流
/// 对齐 Android Legado 的 ConcurrentRateLimiter 行为
/// 带有自动清理机制，防止内存泄漏
class ConcurrentRateLimiter {
  /// 每个域名的信号量映射
  final Map<String, Semaphore> _limiters = {};

  /// 最后访问时间映射 (用于自动清理)
  final Map<String, DateTime> _lastAccess = {};

  /// 默认的最大并发数
  final int defaultMaxConcurrent;

  /// 每个域名的自定义并发限制
  final Map<String, int> domainLimits;

  /// 同步锁 (保护 _limiters 和 _lastAccess)
  final Lock _lock = Lock();

  /// 清理定时器
  Timer? _cleanupTimer;

  /// 清理间隔 (默认10分钟)
  static const Duration _cleanupInterval = Duration(minutes: 10);

  /// 不活跃超时时间 (默认10分钟不使用则清理)
  static const Duration _inactiveTimeout = Duration(minutes: 10);

  ConcurrentRateLimiter({
    this.defaultMaxConcurrent = 3,
    this.domainLimits = const {},
  });

  /// 获取或创建指定域名的信号量
  Future<Semaphore> _getSemaphore(String domain) async {
    return await _lock.synchronized(() {
      _lastAccess[domain] = DateTime.now();

      if (!_limiters.containsKey(domain)) {
        final maxConcurrent = domainLimits[domain] ?? defaultMaxConcurrent;
        _limiters[domain] = Semaphore(maxConcurrent);
        _ensureCleanupTimer();

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[ConcurrentRateLimiter] Created limiter for $domain (max: $maxConcurrent)',
          );
        }
      }

      return _limiters[domain]!;
    });
  }

  /// 确保清理定时器已启动
  void _ensureCleanupTimer() {
    _cleanupTimer ??= Timer.periodic(_cleanupInterval, (_) {
      _cleanupInactiveDomains();
    });
  }

  /// 清理不活跃的域名限流器
  void _cleanupInactiveDomains() {
    final cutoff = DateTime.now().subtract(_inactiveTimeout);
    final toRemove = <String>[];

    for (final entry in _lastAccess.entries) {
      if (entry.value.isBefore(cutoff)) {
        // 只清理没有活跃请求的域名
        final status = _limiters[entry.key]?.getStatus();
        if (status != null &&
            status['currentCount'] == 0 &&
            status['queueLength'] == 0) {
          toRemove.add(entry.key);
        }
      }
    }

    for (final domain in toRemove) {
      _limiters.remove(domain);
      _lastAccess.remove(domain);
    }

    if (kDebugMode && toRemove.isNotEmpty) {
      AppLogger.instance.debug(
        '[ConcurrentRateLimiter] 清理了 ${toRemove.length} 个不活跃的域名限流器: $toRemove',
      );
    }
  }

  /// 在限流保护下执行操作
  ///
  /// Parameters:
  /// - [domain]: 目标域名
  /// - [operation]: 要执行的异步操作
  /// - [timeout]: 获取信号量的超时时间(可选)
  ///
  /// Returns: 操作的返回值
  Future<T> withLimit<T>(
    String domain,
    Future<T> Function() operation, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    final semaphore = await _getSemaphore(domain);

    if (kDebugMode) {
      final status = semaphore.getStatus();
      AppLogger.instance.debug(
        '[ConcurrentRateLimiter] Requesting access to $domain (current: ${status['currentCount']}/${status['maxConcurrent']}, queue: ${status['queueLength']})',
      );
    }

    // 获取信号量
    await semaphore.acquire(timeout: timeout, cancelToken: cancelToken);

    try {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[ConcurrentRateLimiter] Executing operation for $domain',
        );
      }

      // 执行操作
      final result = await operation();

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[ConcurrentRateLimiter] Operation completed for $domain',
        );
      }

      return result;
    } finally {
      // 确保释放信号量
      semaphore.release();
    }
  }

  /// 获取指定域名的当前状态
  Map<String, int>? getStatus(String domain) {
    return _limiters[domain]?.getStatus();
  }

  /// 获取所有域名的状态
  Map<String, Map<String, int>> getAllStatus() {
    return Map.fromEntries(
      _limiters.entries.map(
        (entry) => MapEntry(entry.key, entry.value.getStatus()),
      ),
    );
  }

  /// 清除指定域名的限流器
  void clearDomain(String domain) {
    _limiters.remove(domain);
    _lastAccess.remove(domain);
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[ConcurrentRateLimiter] Cleared limiter for $domain',
      );
    }
  }

  /// 清除所有限流器
  void clearAll() {
    _limiters.clear();
    _lastAccess.clear();
    if (kDebugMode) {
      AppLogger.instance.debug('[ConcurrentRateLimiter] Cleared all limiters');
    }
  }

  /// 释放资源
  void dispose() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _limiters.clear();
    _lastAccess.clear();
    if (kDebugMode) {
      AppLogger.instance.debug('[ConcurrentRateLimiter] Disposed');
    }
  }
}
