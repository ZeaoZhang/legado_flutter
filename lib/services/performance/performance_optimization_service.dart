import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/performance_config.dart';
import 'package:legado_ios/services/performance/optimized_js_engine.dart';
import 'package:legado_ios/services/performance/rule_cache_service.dart';
import 'package:legado_ios/services/performance/concurrency_manager.dart';
import 'package:legado_ios/services/performance/timeout_controller.dart';
import 'package:legado_ios/services/performance/performance_monitor.dart';

/// Main performance optimization service
/// Integrates all performance optimization components
class PerformanceOptimizationService {
  static PerformanceOptimizationService? _instance;

  PerformanceConfig _config;
  late OptimizedJsEngine _jsEngine;
  late RuleCacheService _ruleCache;
  late ConcurrencyManager _concurrencyManager;
  late TimeoutController _timeoutController;
  late PerformanceMonitor _monitor;

  bool _initialized = false;

  PerformanceOptimizationService._({PerformanceConfig? config})
    : _config = config ?? PerformanceConfig.balanced();

  static PerformanceOptimizationService get instance {
    _instance ??= PerformanceOptimizationService._();
    return _instance!;
  }

  /// Initialize the service
  Future<void> initialize({PerformanceConfig? config}) async {
    if (_initialized) return;

    // Load config from storage if not provided
    if (config == null) {
      _config = await _loadConfig();
    } else {
      _config = config;
    }

    // Initialize all components
    _jsEngine = OptimizedJsEngine(config: _config.jsEngine);
    _ruleCache = RuleCacheService(config: _config.ruleCache);
    _concurrencyManager = ConcurrencyManager(config: _config.concurrency);
    _timeoutController = TimeoutController(config: _config.timeout);
    _monitor = PerformanceMonitor(config: _config.monitoring);

    _initialized = true;

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[PerformanceOptimization] Service initialized with ${_config.toString()}',
      );
    }
  }

  /// Execute JavaScript with all optimizations
  Future<T> executeJs<T>({
    required String script,
    required List<dynamic> args,
    String? sourceId,
    String? operation,
  }) async {
    _ensureInitialized();

    final stopwatch = _monitor.startMeasurement(operation ?? 'js_execution');

    try {
      // Use concurrency manager if source ID is provided
      if (sourceId != null) {
        return await _concurrencyManager.execute<T>(
          sourceId: sourceId,
          task: () async {
            return await _timeoutController.executeJs<T>(
              operation: () async {
                return await _jsEngine.execute(script, args) as T;
              },
              operationName: operation,
            );
          },
        );
      } else {
        return await _timeoutController.executeJs<T>(
          operation: () async {
            return await _jsEngine.execute(script, args) as T;
          },
          operationName: operation,
        );
      }
    } catch (e) {
      _monitor.endMeasurement(
        operation ?? 'js_execution',
        stopwatch,
        success: false,
        error: e.toString(),
      );
      rethrow;
    } finally {
      if (!stopwatch.isRunning) {
        _monitor.endMeasurement(
          operation ?? 'js_execution',
          stopwatch,
          success: true,
        );
      }
    }
  }

  /// Execute network request with optimizations
  Future<T> executeNetwork<T>({
    required Future<T> Function() operation,
    required String sourceId,
    String? operationName,
  }) async {
    _ensureInitialized();

    return await _concurrencyManager.execute<T>(
      sourceId: sourceId,
      task: () async {
        return await _monitor.measureAsync(
          operationName ?? 'network_request',
          () async {
            return await _timeoutController.executeNetwork<T>(
              operation: operation,
              operationName: operationName,
            );
          },
        );
      },
    );
  }

  /// Get cached rule
  CachedRule getRule(String rule, RuleType type) {
    _ensureInitialized();
    return _ruleCache.getRule(rule, type);
  }

  /// Warm up caches with book source
  Future<void> warmUpCaches({
    required Map<String, dynamic> bookSourceRules,
    List<String>? commonScripts,
  }) async {
    _ensureInitialized();

    final stopwatch = _monitor.startMeasurement('cache_warmup');

    try {
      // Warm up rule cache
      await _ruleCache.warmUpCache(bookSourceRules);

      // Warm up script cache
      if (commonScripts != null && commonScripts.isNotEmpty) {
        await _jsEngine.warmUpCache(commonScripts);
      }

      _monitor.endMeasurement('cache_warmup', stopwatch, success: true);
    } catch (e) {
      _monitor.endMeasurement(
        'cache_warmup',
        stopwatch,
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Update configuration
  Future<void> updateConfig(PerformanceConfig config) async {
    _config = config;

    // Reinitialize components with new config
    _jsEngine.dispose();
    _jsEngine = OptimizedJsEngine(config: _config.jsEngine);

    _ruleCache.clearCache();
    _ruleCache = RuleCacheService(config: _config.ruleCache);

    _concurrencyManager.dispose();
    _concurrencyManager = ConcurrencyManager(config: _config.concurrency);

    _timeoutController = TimeoutController(config: _config.timeout);

    _monitor.dispose();
    _monitor = PerformanceMonitor(config: _config.monitoring);

    // Save config to storage
    await _saveConfig(config);

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[PerformanceOptimization] Configuration updated',
      );
    }
  }

  /// Get current configuration
  PerformanceConfig get config => _config;

  /// Get comprehensive performance statistics
  Map<String, dynamic> getStatistics() {
    _ensureInitialized();

    return {
      'jsEngine': _jsEngine.getStatistics(),
      'ruleCache': _ruleCache.getStatistics(),
      'concurrency': _concurrencyManager.getStatistics(),
      'timeout': _timeoutController.getStatistics(),
      'monitor': _monitor.getOverallStats(),
      'timestamp': DateTime.now().toIso8601String(),
    };
  }

  /// Get performance report
  Map<String, dynamic> getPerformanceReport() {
    _ensureInitialized();

    final stats = getStatistics();
    final jsStats = stats['jsEngine'] as Map<String, dynamic>;
    final cacheStats = stats['ruleCache'] as Map<String, dynamic>;
    final concurrencyStats = stats['concurrency'] as Map<String, dynamic>;
    final monitorStats = stats['monitor'] as Map<String, dynamic>;

    return {
      'summary': {
        'cacheEfficiency': {
          'jsCache': jsStats['cacheHitRate'],
          'ruleCache': cacheStats['hitRate'],
        },
        'performance': {
          'avgExecutionTime': jsStats['avgExecutionTimeMs'],
          'totalExecutions': monitorStats['totalOperations'],
          'successRate': monitorStats['successRate'],
        },
        'concurrency': {
          'activeTasks': concurrencyStats['globalActiveTasks'],
          'queuedTasks': concurrencyStats['queueSize'],
          'totalExecuted': concurrencyStats['totalExecuted'],
        },
        'resources': {
          'memoryUsedMB': monitorStats['totalMemoryMB'],
          'networkUsedMB': monitorStats['totalNetworkMB'],
        },
      },
      'details': stats,
      'recommendations': _generateRecommendations(stats),
    };
  }

  /// Generate performance recommendations
  List<String> _generateRecommendations(Map<String, dynamic> stats) {
    final recommendations = <String>[];

    // Check JS cache hit rate
    final jsStats = stats['jsEngine'] as Map<String, dynamic>;
    final jsHitRate = double.tryParse(jsStats['cacheHitRate'] ?? '0') ?? 0.0;
    if (jsHitRate < 50.0) {
      recommendations.add(
        'JS cache hit rate is low ($jsHitRate%). Consider increasing cache size.',
      );
    }

    // Check rule cache hit rate
    final cacheStats = stats['ruleCache'] as Map<String, dynamic>;
    final cacheHitRate = double.tryParse(cacheStats['hitRate'] ?? '0') ?? 0.0;
    if (cacheHitRate < 50.0) {
      recommendations.add(
        'Rule cache hit rate is low ($cacheHitRate%). Consider enabling precompilation.',
      );
    }

    // Check concurrency
    final concurrencyStats = stats['concurrency'] as Map<String, dynamic>;
    final queueSize = concurrencyStats['queueSize'] as int;
    final maxQueue = _config.concurrency.maxQueueSize;
    if (queueSize > maxQueue * 0.8) {
      recommendations.add(
        'Task queue is filling up ($queueSize/$maxQueue). Consider increasing concurrent limit.',
      );
    }

    // Check success rate
    final monitorStats = stats['monitor'] as Map<String, dynamic>;
    final successRate =
        double.tryParse(monitorStats['successRate'] ?? '100') ?? 100.0;
    if (successRate < 90.0) {
      recommendations.add(
        'Success rate is low ($successRate%). Check timeout and retry settings.',
      );
    }

    if (recommendations.isEmpty) {
      recommendations.add('Performance is optimal. No adjustments needed.');
    }

    return recommendations;
  }

  /// Clear all caches
  void clearAllCaches() {
    _ensureInitialized();
    _jsEngine.clearCache();
    _ruleCache.clearCache();
    _monitor.clearMetrics();

    if (kDebugMode) {
      AppLogger.instance.debug('[PerformanceOptimization] All caches cleared');
    }
  }

  /// Reset statistics
  void resetStatistics() {
    _ensureInitialized();
    _concurrencyManager.resetStatistics();
    _timeoutController.resetStatistics();
    _monitor.clearMetrics();

    if (kDebugMode) {
      AppLogger.instance.debug('[PerformanceOptimization] Statistics reset');
    }
  }

  /// Load configuration from storage
  Future<PerformanceConfig> _loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final configJson = prefs.getString('performance_config');

      if (configJson != null) {
        // Parse and return stored config
        // For now, return default balanced config
        return PerformanceConfig.balanced();
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[PerformanceOptimization] Failed to load config: $e',
        );
      }
    }

    return PerformanceConfig.balanced();
  }

  /// Save configuration to storage
  Future<void> _saveConfig(PerformanceConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Save config as JSON
      // For now, just store a marker
      await prefs.setString('performance_config', 'saved');
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[PerformanceOptimization] Failed to save config: $e',
        );
      }
    }
  }

  /// Ensure service is initialized
  void _ensureInitialized() {
    if (!_initialized) {
      throw StateError(
        'PerformanceOptimizationService not initialized. Call initialize() first.',
      );
    }
  }

  /// Dispose the service
  void dispose() {
    if (!_initialized) return;

    _jsEngine.dispose();
    _ruleCache.clearCache();
    _concurrencyManager.dispose();
    _monitor.dispose();

    _initialized = false;

    if (kDebugMode) {
      AppLogger.instance.debug('[PerformanceOptimization] Service disposed');
    }
  }
}
