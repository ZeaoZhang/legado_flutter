import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/performance_config.dart';

/// Performance metric entry
class PerformanceMetric {
  final String operation;
  final DateTime timestamp;
  final Duration executionTime;
  final int? memoryUsedBytes;
  final int? networkBytesReceived;
  final bool success;
  final String? error;

  PerformanceMetric({
    required this.operation,
    required this.timestamp,
    required this.executionTime,
    this.memoryUsedBytes,
    this.networkBytesReceived,
    this.success = true,
    this.error,
  });

  Map<String, dynamic> toJson() => {
    'operation': operation,
    'timestamp': timestamp.toIso8601String(),
    'executionTimeMs': executionTime.inMilliseconds,
    'memoryUsedBytes': memoryUsedBytes,
    'networkBytesReceived': networkBytesReceived,
    'success': success,
    'error': error,
  };
}

/// Performance monitor for tracking metrics
class PerformanceMonitor {
  final MonitoringConfig config;
  final Queue<PerformanceMetric> _metrics = Queue<PerformanceMetric>();
  Timer? _cleanupTimer;
  bool _disposed = false;

  // Aggregated statistics
  final Map<String, List<Duration>> _operationTimes = {};
  final Map<String, int> _operationCounts = {};
  final Map<String, int> _errorCounts = {};
  int _totalMemoryBytes = 0;
  int _totalNetworkBytes = 0;

  PerformanceMonitor({this.config = const MonitoringConfig()}) {
    if (config.enabled) {
      _startCleanupTimer();
    }
  }

  /// Record a performance metric
  void recordMetric({
    required String operation,
    required Duration executionTime,
    int? memoryUsedBytes,
    int? networkBytesReceived,
    bool success = true,
    String? error,
  }) {
    if (!config.enabled) return;

    final metric = PerformanceMetric(
      operation: operation,
      timestamp: DateTime.now(),
      executionTime: executionTime,
      memoryUsedBytes: memoryUsedBytes,
      networkBytesReceived: networkBytesReceived,
      success: success,
      error: error,
    );

    _metrics.add(metric);

    // Update aggregated statistics
    if (config.trackExecutionTime) {
      _operationTimes.putIfAbsent(operation, () => []).add(executionTime);
      _operationCounts[operation] = (_operationCounts[operation] ?? 0) + 1;
    }

    if (!success) {
      _errorCounts[operation] = (_errorCounts[operation] ?? 0) + 1;
    }

    if (config.trackMemory && memoryUsedBytes != null) {
      _totalMemoryBytes += memoryUsedBytes;
    }

    if (config.trackNetwork && networkBytesReceived != null) {
      _totalNetworkBytes += networkBytesReceived;
    }

    if (config.enableDetailedLogs && kDebugMode) {
      AppLogger.instance.debug(
        '[PerformanceMonitor] $operation: ${executionTime.inMilliseconds}ms, success: $success',
      );
    }
  }

  /// Start a performance measurement
  Stopwatch startMeasurement(String operation) {
    return Stopwatch()..start();
  }

  /// End a performance measurement and record it
  void endMeasurement(
    String operation,
    Stopwatch stopwatch, {
    bool success = true,
    String? error,
    int? memoryUsedBytes,
    int? networkBytesReceived,
  }) {
    stopwatch.stop();
    recordMetric(
      operation: operation,
      executionTime: stopwatch.elapsed,
      success: success,
      error: error,
      memoryUsedBytes: memoryUsedBytes,
      networkBytesReceived: networkBytesReceived,
    );
  }

  /// Wrap an operation with automatic measurement
  Future<T> measureAsync<T>(
    String operation,
    Future<T> Function() action,
  ) async {
    final stopwatch = Stopwatch()..start();
    try {
      final result = await action();
      stopwatch.stop();
      recordMetric(
        operation: operation,
        executionTime: stopwatch.elapsed,
        success: true,
      );
      return result;
    } catch (e) {
      stopwatch.stop();
      recordMetric(
        operation: operation,
        executionTime: stopwatch.elapsed,
        success: false,
        error: e.toString(),
      );
      rethrow;
    }
  }

  /// Get statistics for an operation
  Map<String, dynamic> getOperationStats(String operation) {
    final times = _operationTimes[operation] ?? [];
    final count = _operationCounts[operation] ?? 0;
    final errors = _errorCounts[operation] ?? 0;

    if (times.isEmpty) {
      return {
        'operation': operation,
        'count': 0,
        'errors': 0,
        'avgTimeMs': 0.0,
        'minTimeMs': 0,
        'maxTimeMs': 0,
      };
    }

    final totalMs = times.fold<int>(0, (sum, d) => sum + d.inMilliseconds);
    final avgMs = totalMs / times.length;
    final minMs = times
        .map((d) => d.inMilliseconds)
        .reduce((a, b) => a < b ? a : b);
    final maxMs = times
        .map((d) => d.inMilliseconds)
        .reduce((a, b) => a > b ? a : b);

    return {
      'operation': operation,
      'count': count,
      'errors': errors,
      'successRate': count > 0
          ? ((count - errors) / count * 100).toStringAsFixed(2)
          : '0.00',
      'avgTimeMs': avgMs.toStringAsFixed(2),
      'minTimeMs': minMs,
      'maxTimeMs': maxMs,
    };
  }

  /// Get overall statistics
  Map<String, dynamic> getOverallStats() {
    final operations = _operationTimes.keys.toList();
    final operationStats = operations
        .map((op) => getOperationStats(op))
        .toList();

    final totalOperations = _operationCounts.values.fold<int>(
      0,
      (sum, count) => sum + count,
    );
    final totalErrors = _errorCounts.values.fold<int>(
      0,
      (sum, count) => sum + count,
    );

    return {
      'totalMetrics': _metrics.length,
      'totalOperations': totalOperations,
      'totalErrors': totalErrors,
      'successRate': totalOperations > 0
          ? ((totalOperations - totalErrors) / totalOperations * 100)
                .toStringAsFixed(2)
          : '0.00',
      'totalMemoryMB': (_totalMemoryBytes / (1024 * 1024)).toStringAsFixed(2),
      'totalNetworkMB': (_totalNetworkBytes / (1024 * 1024)).toStringAsFixed(2),
      'operationStats': operationStats,
    };
  }

  /// Get recent metrics
  List<PerformanceMetric> getRecentMetrics({int limit = 100}) {
    final recentMetrics = _metrics.toList();
    if (recentMetrics.length > limit) {
      return recentMetrics.sublist(recentMetrics.length - limit);
    }
    return recentMetrics;
  }

  /// Start cleanup timer
  void _startCleanupTimer() {
    _cleanupTimer = Timer.periodic(
      const Duration(hours: 1),
      (_) => _cleanupOldMetrics(),
    );
  }

  /// Clean up old metrics
  void _cleanupOldMetrics() {
    if (_disposed) return;

    final cutoffTime = DateTime.now().subtract(
      Duration(hours: config.historyRetentionHours),
    );

    while (_metrics.isNotEmpty &&
        _metrics.first.timestamp.isBefore(cutoffTime)) {
      _metrics.removeFirst();
    }

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[PerformanceMonitor] Cleaned up old metrics. Remaining: ${_metrics.length}',
      );
    }
  }

  /// Clear all metrics
  void clearMetrics() {
    _metrics.clear();
    _operationTimes.clear();
    _operationCounts.clear();
    _errorCounts.clear();
    _totalMemoryBytes = 0;
    _totalNetworkBytes = 0;

    if (kDebugMode) {
      AppLogger.instance.debug('[PerformanceMonitor] All metrics cleared');
    }
  }

  /// Export metrics to JSON
  List<Map<String, dynamic>> exportMetrics() {
    return _metrics.map((m) => m.toJson()).toList();
  }

  /// Dispose the monitor
  void dispose() {
    if (_disposed) return;

    _disposed = true;
    _cleanupTimer?.cancel();
    _metrics.clear();
    _operationTimes.clear();
    _operationCounts.clear();
    _errorCounts.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[PerformanceMonitor] Monitor disposed');
    }
  }
}
