import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:dio/dio.dart' show CancelToken, DioException, RequestOptions;

/// WebView 并发控制器
///
/// 限制同时运行的 WebView 实例数量，避免移动设备资源耗尽。
/// 使用队列机制管理等待的任务。
///
/// 参考：mihonapp/mihon 的 WebView 并发控制实现
class WebViewConcurrencyController {
  static final WebViewConcurrencyController _instance =
      WebViewConcurrencyController._internal();

  /// 单例访问
  static WebViewConcurrencyController get instance => _instance;

  /// 最大并发数（iOS 内存限制，建议 2 个）
  static const int maxConcurrent = 2;

  /// 当前活跃的 WebView 数量
  int _activeCount = 0;

  /// 等待队列
  final Queue<Completer<void>> _queue = Queue<Completer<void>>();

  WebViewConcurrencyController._internal();

  /// 获取当前活跃数量
  int get activeCount => _activeCount;

  /// 获取等待队列长度
  int get queueLength => _queue.length;

  /// 执行受并发控制的任务
  ///
  /// 如果当前活跃数达到上限，任务会排队等待。
  /// 任务完成后自动释放槽位，唤醒等待的任务。
  ///
  /// [task] 要执行的异步任务
  /// 返回任务的执行结果
  Future<T> execute<T>(
    Future<T> Function() task, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw cancelToken?.cancelError ??
          DioException.requestCancelled(
            requestOptions: RequestOptions(path: ''),
            reason: 'Request cancelled before WebView queue',
          );
    }

    Completer<void>? queuedTask;
    // 等待空闲槽位
    if (_activeCount >= maxConcurrent) {
      developer.log(
        '[WebViewConcurrency] 已达并发上限($_activeCount/$maxConcurrent)，任务排队等待',
        name: 'WebViewConcurrencyController',
      );

      queuedTask = Completer<void>();
      _queue.add(queuedTask);

      // 等待被唤醒
      try {
        final waiters = <Future<void>>[queuedTask.future];
        if (cancelToken != null) {
          waiters.add(
            cancelToken.whenCancel.then<void>((error) => throw error),
          );
        }
        await Future.any<void>(waiters);
      } catch (_) {
        if (!_queue.remove(queuedTask)) {
          // A release already handed this waiter the free slot. Since it has
          // not incremented _activeCount yet, hand that slot to the next waiter.
          _wakeNext();
        }
        rethrow;
      }

      if (cancelToken?.isCancelled == true) {
        if (!_queue.remove(queuedTask)) _wakeNext();
        throw cancelToken?.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: ''),
              reason: 'Request cancelled in WebView queue',
            );
      }

      developer.log(
        '[WebViewConcurrency] 任务从队列中唤醒，开始执行',
        name: 'WebViewConcurrencyController',
      );
    }

    // 占用槽位
    _activeCount++;
    developer.log(
      '[WebViewConcurrency] 任务开始执行($_activeCount/$maxConcurrent)，队列长度: ${_queue.length}',
      name: 'WebViewConcurrencyController',
    );

    try {
      return await task();
    } finally {
      // 释放槽位
      _activeCount--;

      developer.log(
        '[WebViewConcurrency] 任务完成($_activeCount/$maxConcurrent)，队列长度: ${_queue.length}',
        name: 'WebViewConcurrencyController',
      );

      // 唤醒等待的任务
      if (_queue.isNotEmpty) {
        final waiting = _queue.removeFirst();
        waiting.complete();
      }
    }
  }

  /// 重置控制器状态（用于测试）
  void reset() {
    _activeCount = 0;
    while (_queue.isNotEmpty) {
      _queue.removeFirst().completeError(
        StateError('WebViewConcurrencyController was reset'),
      );
    }
  }

  void _wakeNext() {
    if (_queue.isNotEmpty) {
      _queue.removeFirst().complete();
    }
  }
}
