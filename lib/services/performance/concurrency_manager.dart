import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/performance_config.dart';

/// Task request for concurrency management
class TaskRequest<T> {
  final String id;
  final String sourceId;
  final Future<T> Function() task;
  final Completer<T> completer;
  final DateTime createdAt;
  final Duration? timeout;

  TaskRequest({
    required this.id,
    required this.sourceId,
    required this.task,
    this.timeout,
  }) : completer = Completer<T>(),
       createdAt = DateTime.now();

  Future<T> get future => completer.future;

  bool isExpired(int timeoutSeconds) {
    return DateTime.now().difference(createdAt).inSeconds > timeoutSeconds;
  }
}

/// Rate limiter for controlling request rate
class RateLimiter {
  final int requestsPerSecond;
  final Queue<DateTime> _requestTimes = Queue<DateTime>();

  RateLimiter({required this.requestsPerSecond});

  /// Check if a request can be made
  bool canMakeRequest() {
    final now = DateTime.now();
    final oneSecondAgo = now.subtract(const Duration(seconds: 1));

    // Remove old timestamps
    while (_requestTimes.isNotEmpty &&
        _requestTimes.first.isBefore(oneSecondAgo)) {
      _requestTimes.removeFirst();
    }

    return _requestTimes.length < requestsPerSecond;
  }

  /// Record a request
  void recordRequest() {
    _requestTimes.add(DateTime.now());
  }

  /// Wait until a request can be made
  Future<void> waitForSlot() async {
    while (!canMakeRequest()) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    recordRequest();
  }
}

/// Per-source concurrency limiter
class SourceLimiter {
  final String sourceId;
  final int maxConcurrent;
  int _activeTasks = 0;

  SourceLimiter({required this.sourceId, required this.maxConcurrent});

  bool get canExecute => _activeTasks < maxConcurrent;

  int get activeTasks => _activeTasks;

  void incrementActive() {
    _activeTasks++;
  }

  void decrementActive() {
    if (_activeTasks > 0) {
      _activeTasks--;
    }
  }
}

/// Concurrency manager for controlling parallel execution
class ConcurrencyManager {
  final ConcurrencyConfig config;
  final Map<String, SourceLimiter> _sourceLimiters = {};
  final Queue<TaskRequest> _taskQueue = Queue<TaskRequest>();
  final RateLimiter _rateLimiter;
  int _globalActiveTasks = 0;
  Timer? _queueProcessor;
  bool _disposed = false;

  // Performance metrics
  int _totalTasksExecuted = 0;
  int _totalTasksQueued = 0;
  int _totalTasksTimeout = 0;
  int _totalTasksFailed = 0;
  final List<Duration> _executionTimes = [];

  ConcurrencyManager({this.config = const ConcurrencyConfig()})
    : _rateLimiter = RateLimiter(requestsPerSecond: config.requestsPerSecond) {
    if (config.enableQueue) {
      _startQueueProcessor();
    }
  }

  /// Get or create source limiter
  SourceLimiter _getSourceLimiter(String sourceId) {
    if (!_sourceLimiters.containsKey(sourceId)) {
      _sourceLimiters[sourceId] = SourceLimiter(
        sourceId: sourceId,
        maxConcurrent: config.perSourceMaxConcurrent,
      );
    }
    return _sourceLimiters[sourceId]!;
  }

  /// Check if can execute task immediately
  bool _canExecuteNow(String sourceId) {
    if (_globalActiveTasks >= config.globalMaxConcurrent) {
      return false;
    }

    if (!config.enableRateLimit || _rateLimiter.canMakeRequest()) {
      final sourceLimiter = _getSourceLimiter(sourceId);
      return sourceLimiter.canExecute;
    }

    return false;
  }

  /// Execute a task with concurrency control
  Future<T> execute<T>({
    required String sourceId,
    required Future<T> Function() task,
    String? taskId,
    Duration? timeout,
  }) async {
    if (_disposed) {
      throw StateError('ConcurrencyManager has been disposed');
    }

    final request = TaskRequest<T>(
      id: taskId ?? DateTime.now().millisecondsSinceEpoch.toString(),
      sourceId: sourceId,
      task: task,
      timeout: timeout,
    );

    // Check if can execute immediately
    if (_canExecuteNow(sourceId)) {
      return await _executeTask(request);
    }

    // Queue the task
    if (config.enableQueue) {
      if (_taskQueue.length >= config.maxQueueSize) {
        throw Exception('Task queue is full (${config.maxQueueSize} tasks)');
      }

      _taskQueue.add(request);
      _totalTasksQueued++;

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[ConcurrencyManager] Task ${request.id} queued (${_taskQueue.length} in queue)',
        );
      }

      return await request.future;
    } else {
      // If queue is disabled, wait and execute
      await _waitForSlot(sourceId);
      return await _executeTask(request);
    }
  }

  /// Wait for an execution slot
  Future<void> _waitForSlot(String sourceId) async {
    while (!_canExecuteNow(sourceId)) {
      await Future.delayed(const Duration(milliseconds: 100));

      // Check for queue timeout
      if (_taskQueue.isNotEmpty) {
        final firstTask = _taskQueue.first;
        if (firstTask.isExpired(config.queueTimeout)) {
          _taskQueue.removeFirst();
          firstTask.completer.completeError(
            TimeoutException('Task queue timeout'),
          );
          _totalTasksTimeout++;
        }
      }
    }
  }

  /// Execute a task
  Future<T> _executeTask<T>(TaskRequest<T> request) async {
    final sourceLimiter = _getSourceLimiter(request.sourceId);
    final stopwatch = Stopwatch()..start();

    try {
      // Increment counters
      _globalActiveTasks++;
      sourceLimiter.incrementActive();

      // Record rate limit
      if (config.enableRateLimit) {
        _rateLimiter.recordRequest();
      }

      // Execute with timeout
      final effectiveTimeout = request.timeout ?? const Duration(seconds: 30);

      final result = await request.task().timeout(effectiveTimeout);

      stopwatch.stop();
      _recordExecutionTime(stopwatch.elapsed);

      _totalTasksExecuted++;

      if (!request.completer.isCompleted) {
        request.completer.complete(result);
      }

      return result;
    } catch (e) {
      stopwatch.stop();
      _recordExecutionTime(stopwatch.elapsed);

      if (e is TimeoutException) {
        _totalTasksTimeout++;
      } else {
        _totalTasksFailed++;
      }

      if (!request.completer.isCompleted) {
        request.completer.completeError(e);
      }

      rethrow;
    } finally {
      // Decrement counters
      _globalActiveTasks--;
      sourceLimiter.decrementActive();

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[ConcurrencyManager] Task ${request.id} completed in ${stopwatch.elapsedMilliseconds}ms',
        );
      }
    }
  }

  /// Start queue processor
  void _startQueueProcessor() {
    _queueProcessor = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _processQueue(),
    );
  }

  /// Process queued tasks
  Future<void> _processQueue() async {
    if (_disposed || _taskQueue.isEmpty) return;

    // Check for expired tasks
    final expiredTasks = <TaskRequest>[];
    for (var task in _taskQueue) {
      if (task.isExpired(config.queueTimeout)) {
        expiredTasks.add(task);
      }
    }

    for (var task in expiredTasks) {
      _taskQueue.remove(task);
      if (!task.completer.isCompleted) {
        task.completer.completeError(TimeoutException('Task queue timeout'));
      }
      _totalTasksTimeout++;
    }

    // Process tasks that can execute
    while (_taskQueue.isNotEmpty) {
      final task = _taskQueue.first;

      if (_canExecuteNow(task.sourceId)) {
        _taskQueue.removeFirst();
        unawaited(_executeTask(task));
      } else {
        break;
      }
    }
  }

  /// Record execution time for metrics
  void _recordExecutionTime(Duration duration) {
    _executionTimes.add(duration);

    // Keep only recent 100 measurements
    if (_executionTimes.length > 100) {
      _executionTimes.removeAt(0);
    }
  }

  /// Get concurrency statistics
  Map<String, dynamic> getStatistics() {
    double avgExecutionTime = 0.0;
    if (_executionTimes.isNotEmpty) {
      final totalMs = _executionTimes.fold<int>(
        0,
        (sum, d) => sum + d.inMilliseconds,
      );
      avgExecutionTime = totalMs / _executionTimes.length;
    }

    final sourceStats = <String, Map<String, dynamic>>{};
    for (var entry in _sourceLimiters.entries) {
      sourceStats[entry.key] = {
        'activeTasks': entry.value.activeTasks,
        'maxConcurrent': entry.value.maxConcurrent,
      };
    }

    return {
      'globalActiveTasks': _globalActiveTasks,
      'globalMaxConcurrent': config.globalMaxConcurrent,
      'queueSize': _taskQueue.length,
      'maxQueueSize': config.maxQueueSize,
      'totalExecuted': _totalTasksExecuted,
      'totalQueued': _totalTasksQueued,
      'totalTimeout': _totalTasksTimeout,
      'totalFailed': _totalTasksFailed,
      'avgExecutionTimeMs': avgExecutionTime.toStringAsFixed(2),
      'sourceStats': sourceStats,
    };
  }

  /// Clear the task queue
  void clearQueue() {
    for (var task in _taskQueue) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(Exception('Queue cleared'));
      }
    }
    _taskQueue.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[ConcurrencyManager] Queue cleared');
    }
  }

  /// Reset statistics
  void resetStatistics() {
    _totalTasksExecuted = 0;
    _totalTasksQueued = 0;
    _totalTasksTimeout = 0;
    _totalTasksFailed = 0;
    _executionTimes.clear();
  }

  /// Dispose the manager
  void dispose() {
    if (_disposed) return;

    _disposed = true;
    _queueProcessor?.cancel();

    // Complete any pending tasks with error
    clearQueue();

    _sourceLimiters.clear();
    _executionTimes.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[ConcurrencyManager] Manager disposed');
    }
  }
}
