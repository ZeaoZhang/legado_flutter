import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/network_service_interface.dart';
import 'package:legado_ios/models/performance_config.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

/// Compiled script cache entry
class CompiledScript {
  final String scriptHash;
  final String script;
  final DateTime compiledAt;
  final DateTime lastAccessedAt;
  int accessCount;

  CompiledScript({
    required this.scriptHash,
    required this.script,
    required this.compiledAt,
    DateTime? lastAccessedAt,
    this.accessCount = 0,
  }) : lastAccessedAt = lastAccessedAt ?? compiledAt;

  CompiledScript copyWith({DateTime? lastAccessedAt, int? accessCount}) {
    return CompiledScript(
      scriptHash: scriptHash,
      script: script,
      compiledAt: compiledAt,
      lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
      accessCount: accessCount ?? this.accessCount,
    );
  }

  bool isExpired(int ttlSeconds) {
    return DateTime.now().difference(compiledAt).inSeconds > ttlSeconds;
  }
}

/// JavaScript context wrapper with pooling support
class JsContext {
  final String id;
  final JsEngine engine;
  bool isInUse = false;
  DateTime lastUsedAt;
  int executionCount = 0;

  JsContext({required this.id, required this.engine})
    : lastUsedAt = DateTime.now();

  void markUsed() {
    isInUse = true;
    lastUsedAt = DateTime.now();
    executionCount++;
  }

  void markAvailable() {
    isInUse = false;
    lastUsedAt = DateTime.now();
  }

  bool shouldRecycle(int thresholdCount) {
    return executionCount >= thresholdCount;
  }
}

/// Optimized JavaScript engine with context pooling and script caching
///
/// 支持依赖注入：可通过构造函数注入 [INetworkService]，
/// 用于测试时使用 MockNetworkService 实现离线测试。
class OptimizedJsEngine {
  final JsEngineConfig config;
  final INetworkService? _networkService;
  final Queue<JsContext> _contextPool = Queue<JsContext>();
  final Map<String, CompiledScript> _scriptCache = {};
  final Map<String, DateTime> _scriptAccessTimes = {};
  Timer? _gcTimer;
  int _contextIdCounter = 0;
  bool _disposed = false;

  // Performance metrics
  int _cacheHits = 0;
  int _cacheMisses = 0;
  int _contextCreations = 0;
  int _contextRecycles = 0;
  final List<Duration> _executionTimes = [];

  /// 创建 OptimizedJsEngine 实例
  ///
  /// [config] JS 引擎配置
  /// [networkService] 可选的网络服务，用于测试时注入 mock 实现
  OptimizedJsEngine({
    this.config = const JsEngineConfig(),
    INetworkService? networkService,
  }) : _networkService = networkService {
    _initializePool();
    if (config.enableAutoGc) {
      _startGarbageCollection();
    }
  }

  /// Initialize the context pool
  void _initializePool() {
    if (!config.enablePooling) return;

    for (int i = 0; i < config.poolSize; i++) {
      _contextPool.add(_createContext());
    }
  }

  /// Create a new JS context
  JsContext _createContext() {
    _contextIdCounter++;
    _contextCreations++;
    return JsContext(
      id: 'ctx_$_contextIdCounter',
      engine: JsEngine.create(networkService: _networkService),
    );
  }

  /// Acquire a context from the pool
  Future<JsContext> _acquireContext() async {
    if (!config.enablePooling) {
      return _createContext();
    }

    // Try to find an available context
    for (var context in _contextPool) {
      if (!context.isInUse) {
        context.markUsed();

        // Check if context should be recycled
        if (context.shouldRecycle(100)) {
          _contextRecycles++;
          context.engine.dispose();
          final newContext = _createContext();
          // 上下文 ID 是 final 的，无法在回收时保留原 ID
          // 池化策略使用新生成的 ID，这对功能无影响
          newContext.markUsed();
          return newContext;
        }

        return context;
      }
    }

    // All contexts are in use, create a temporary one
    final tempContext = _createContext();
    tempContext.markUsed();
    return tempContext;
  }

  /// Release a context back to the pool
  void _releaseContext(JsContext context) {
    if (!config.enablePooling) {
      context.engine.dispose();
      return;
    }

    context.markAvailable();

    // If it's not in the pool (temporary context), add it if there's space
    if (!_contextPool.contains(context) &&
        _contextPool.length < config.poolSize) {
      _contextPool.add(context);
    } else if (!_contextPool.contains(context)) {
      // Dispose temporary context
      context.engine.dispose();
    }
  }

  /// Get script hash for caching
  String _getScriptHash(String script) {
    return script.hashCode.toString();
  }

  /// Get compiled script from cache or compile new one
  CompiledScript _getCompiledScript(String script) {
    if (!config.enableScriptCache) {
      return CompiledScript(
        scriptHash: _getScriptHash(script),
        script: script,
        compiledAt: DateTime.now(),
      );
    }

    final hash = _getScriptHash(script);

    // Check cache
    if (_scriptCache.containsKey(hash)) {
      final cached = _scriptCache[hash]!;

      // Check if expired
      if (cached.isExpired(config.scriptCacheTtl)) {
        _scriptCache.remove(hash);
        _cacheMisses++;
      } else {
        // Update access time and count
        _cacheHits++;
        _scriptAccessTimes[hash] = DateTime.now();
        _scriptCache[hash] = cached.copyWith(
          lastAccessedAt: DateTime.now(),
          accessCount: cached.accessCount + 1,
        );
        return _scriptCache[hash]!;
      }
    } else {
      _cacheMisses++;
    }

    // Compile and cache
    final compiled = CompiledScript(
      scriptHash: hash,
      script: script,
      compiledAt: DateTime.now(),
    );

    // Check cache size limit
    if (_scriptCache.length >= config.scriptCacheSize) {
      _evictLeastRecentlyUsed();
    }

    _scriptCache[hash] = compiled;
    _scriptAccessTimes[hash] = DateTime.now();

    return compiled;
  }

  /// Evict least recently used script from cache
  void _evictLeastRecentlyUsed() {
    if (_scriptAccessTimes.isEmpty) return;

    // Find LRU entry
    String? oldestHash;
    DateTime? oldestTime;

    for (var entry in _scriptAccessTimes.entries) {
      if (oldestTime == null || entry.value.isBefore(oldestTime)) {
        oldestTime = entry.value;
        oldestHash = entry.key;
      }
    }

    if (oldestHash != null) {
      _scriptCache.remove(oldestHash);
      _scriptAccessTimes.remove(oldestHash);
    }
  }

  /// Execute JavaScript with optimizations
  Future<dynamic> execute(
    String script,
    List<dynamic> args, {
    Duration? timeout,
  }) async {
    if (_disposed) {
      throw StateError('OptimizedJsEngine has been disposed');
    }

    final stopwatch = Stopwatch()..start();
    JsContext? context;

    try {
      // Get compiled script
      final compiled = _getCompiledScript(script);

      // Acquire context
      context = await _acquireContext();

      // Execute with timeout
      final effectiveTimeout =
          timeout ??
          const Duration(
            seconds: 10, // Default timeout
          );

      final result = await context.engine
          .evaluate(
            compiled.script,
            jsContext: JSContext(initialVariables: {'args': args}),
          )
          .timeout(effectiveTimeout);

      stopwatch.stop();
      _recordExecutionTime(stopwatch.elapsed);

      return result;
    } catch (e) {
      stopwatch.stop();
      _recordExecutionTime(stopwatch.elapsed);
      rethrow;
    } finally {
      if (context != null) {
        _releaseContext(context);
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

  /// Start garbage collection timer
  void _startGarbageCollection() {
    _gcTimer = Timer.periodic(
      Duration(seconds: config.gcInterval),
      (_) => _runGarbageCollection(),
    );
  }

  /// Run garbage collection
  void _runGarbageCollection() {
    if (_disposed) return;

    // Clean expired scripts from cache
    final now = DateTime.now();
    final expiredKeys = <String>[];

    for (var entry in _scriptCache.entries) {
      if (entry.value.isExpired(config.scriptCacheTtl)) {
        expiredKeys.add(entry.key);
      }
    }

    for (var key in expiredKeys) {
      _scriptCache.remove(key);
      _scriptAccessTimes.remove(key);
    }

    if (kDebugMode && expiredKeys.isNotEmpty) {
      AppLogger.instance.debug(
        '[OptimizedJsEngine] GC removed ${expiredKeys.length} expired scripts',
      );
    }

    // Recycle old contexts
    // 使用快照迭代避免并发修改异常
    final contextsSnapshot = _contextPool.toList();
    for (var context in contextsSnapshot) {
      if (!context.isInUse &&
          now.difference(context.lastUsedAt).inMinutes > 10) {
        context.engine.dispose();
        _contextPool.remove(context);
        _contextPool.add(_createContext());
        _contextRecycles++;
      }
    }
  }

  /// Get performance statistics
  Map<String, dynamic> getStatistics() {
    final totalRequests = _cacheHits + _cacheMisses;
    final cacheHitRate = totalRequests > 0
        ? (_cacheHits / totalRequests * 100)
        : 0.0;

    double avgExecutionTime = 0.0;
    if (_executionTimes.isNotEmpty) {
      final totalMs = _executionTimes.fold<int>(
        0,
        (sum, d) => sum + d.inMilliseconds,
      );
      avgExecutionTime = totalMs / _executionTimes.length;
    }

    return {
      'cacheSize': _scriptCache.length,
      'cacheHits': _cacheHits,
      'cacheMisses': _cacheMisses,
      'cacheHitRate': cacheHitRate.toStringAsFixed(2),
      'poolSize': _contextPool.length,
      'contextCreations': _contextCreations,
      'contextRecycles': _contextRecycles,
      'avgExecutionTimeMs': avgExecutionTime.toStringAsFixed(2),
      'totalExecutions': _executionTimes.length,
    };
  }

  /// Clear all caches
  void clearCache() {
    _scriptCache.clear();
    _scriptAccessTimes.clear();
    _cacheHits = 0;
    _cacheMisses = 0;
    if (kDebugMode) {
      AppLogger.instance.debug('[OptimizedJsEngine] Cache cleared');
    }
  }

  /// Warm up cache with frequently used scripts
  Future<void> warmUpCache(List<String> scripts) async {
    for (var script in scripts) {
      _getCompiledScript(script);
    }
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[OptimizedJsEngine] Warmed up cache with ${scripts.length} scripts',
      );
    }
  }

  /// Dispose the engine and clean up resources
  void dispose() {
    if (_disposed) return;

    _disposed = true;
    _gcTimer?.cancel();

    // Dispose all contexts
    // 使用快照迭代避免并发修改异常
    final contextsSnapshot = _contextPool.toList();
    for (var context in contextsSnapshot) {
      context.engine.dispose();
    }
    _contextPool.clear();

    // Clear caches
    _scriptCache.clear();
    _scriptAccessTimes.clear();
    _executionTimes.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[OptimizedJsEngine] Engine disposed');
    }
  }
}
