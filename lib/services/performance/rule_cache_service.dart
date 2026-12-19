import 'package:legado_ios/utils/logger.dart';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/performance_config.dart';

/// Cached rule entry
class CachedRule {
  final String ruleHash;
  final String originalRule;
  final String? compiledRule;
  final RuleType ruleType;
  final DateTime cachedAt;
  DateTime lastAccessedAt;
  int accessCount;

  CachedRule({
    required this.ruleHash,
    required this.originalRule,
    this.compiledRule,
    required this.ruleType,
    required this.cachedAt,
    DateTime? lastAccessedAt,
    this.accessCount = 0,
  }) : lastAccessedAt = lastAccessedAt ?? cachedAt;

  bool isExpired(int ttlSeconds) {
    return DateTime.now().difference(cachedAt).inSeconds > ttlSeconds;
  }

  CachedRule copyWith({DateTime? lastAccessedAt, int? accessCount}) {
    return CachedRule(
      ruleHash: ruleHash,
      originalRule: originalRule,
      compiledRule: compiledRule,
      ruleType: ruleType,
      cachedAt: cachedAt,
      lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
      accessCount: accessCount ?? this.accessCount,
    );
  }
}

/// Rule type enumeration
enum RuleType { search, bookInfo, toc, content, explore, custom }

/// Rule cache service with LRU eviction and precompilation
class RuleCacheService {
  final RuleCacheConfig config;
  final Map<String, CachedRule> _cache = {};
  final LinkedHashMap<String, DateTime> _accessOrder = LinkedHashMap();
  final Set<String> _precompiledHashes = {};

  // Performance metrics
  int _cacheHits = 0;
  int _cacheMisses = 0;
  int _evictions = 0;
  int _precompilations = 0;

  RuleCacheService({this.config = const RuleCacheConfig()});

  /// Get rule hash for caching
  String _getRuleHash(String rule, RuleType type) {
    return '${type.name}_${rule.hashCode}';
  }

  /// Optimize rule for better performance
  String _optimizeRule(String rule) {
    var optimized = rule;

    // Remove comments
    optimized = optimized.replaceAll(RegExp(r'//.*$', multiLine: true), '');
    optimized = optimized.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');

    // Remove excessive whitespace
    optimized = optimized.replaceAll(RegExp(r'\s+'), ' ');
    optimized = optimized.trim();

    // Remove unnecessary semicolons
    optimized = optimized.replaceAll(RegExp(r';\s*;'), ';');

    return optimized;
  }

  /// Compile rule if applicable
  String? _compileRule(String rule, RuleType type) {
    if (!config.enablePrecompile) return null;

    try {
      // Optimize the rule
      final optimized = _optimizeRule(rule);

      // Add type-specific optimizations
      switch (type) {
        case RuleType.search:
        case RuleType.explore:
          // For list-based rules, optimize array operations
          return _optimizeListRule(optimized);
        case RuleType.bookInfo:
        case RuleType.content:
          // For single-result rules, optimize property access
          return _optimizeSingleResultRule(optimized);
        case RuleType.toc:
          // For TOC rules, optimize chapter list operations
          return _optimizeChapterRule(optimized);
        case RuleType.custom:
          return optimized;
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleCacheService] Failed to compile rule: $e',
        );
      }
      return null;
    }
  }

  /// Optimize list-based rules
  String _optimizeListRule(String rule) {
    // Pre-compile common patterns
    var optimized = rule;

    // Optimize array operations
    optimized = optimized.replaceAll(
      RegExp(r'\.forEach\(function\s*\(([^)]+)\)'),
      r'.forEach(($1) =>',
    );

    // Optimize map operations
    optimized = optimized.replaceAll(
      RegExp(r'\.map\(function\s*\(([^)]+)\)'),
      r'.map(($1) =>',
    );

    return optimized;
  }

  /// Optimize single-result rules
  String _optimizeSingleResultRule(String rule) {
    // Pre-compile property access patterns
    return rule;
  }

  /// Optimize chapter list rules
  String _optimizeChapterRule(String rule) {
    // Pre-compile chapter extraction patterns
    return rule;
  }

  /// Get rule from cache or parse new one
  CachedRule getRule(String rule, RuleType type) {
    if (!config.enabled) {
      return CachedRule(
        ruleHash: _getRuleHash(rule, type),
        originalRule: rule,
        ruleType: type,
        cachedAt: DateTime.now(),
      );
    }

    final hash = _getRuleHash(rule, type);

    // Check cache
    if (_cache.containsKey(hash)) {
      final cached = _cache[hash]!;

      // Check if expired
      if (cached.isExpired(config.ttl)) {
        _cache.remove(hash);
        _accessOrder.remove(hash);
        _cacheMisses++;
      } else {
        // Update access time and order
        _cacheHits++;
        _updateAccessOrder(hash);
        _cache[hash] = cached.copyWith(
          lastAccessedAt: DateTime.now(),
          accessCount: cached.accessCount + 1,
        );
        return _cache[hash]!;
      }
    } else {
      _cacheMisses++;
    }

    // Parse and cache
    final compiled = config.enablePrecompile ? _compileRule(rule, type) : null;

    final cachedRule = CachedRule(
      ruleHash: hash,
      originalRule: rule,
      compiledRule: compiled,
      ruleType: type,
      cachedAt: DateTime.now(),
    );

    // Check cache size limit
    if (config.enableLru && _cache.length >= config.maxSize) {
      _evictLru();
    }

    _cache[hash] = cachedRule;
    _updateAccessOrder(hash);

    if (compiled != null) {
      _precompiledHashes.add(hash);
      _precompilations++;
    }

    return cachedRule;
  }

  /// Update access order for LRU
  void _updateAccessOrder(String hash) {
    _accessOrder.remove(hash);
    _accessOrder[hash] = DateTime.now();
  }

  /// Evict least recently used entry
  void _evictLru() {
    if (_accessOrder.isEmpty) return;

    final lruHash = _accessOrder.keys.first;
    _cache.remove(lruHash);
    _accessOrder.remove(lruHash);
    _precompiledHashes.remove(lruHash);
    _evictions++;

    if (kDebugMode) {
      AppLogger.instance.debug('[RuleCacheService] Evicted LRU rule: $lruHash');
    }
  }

  /// Precompile frequently used rules
  Future<void> precompileRules(Map<String, RuleType> rules) async {
    if (!config.enablePrecompile) return;

    int compiled = 0;
    for (var entry in rules.entries) {
      if (_precompiledHashes.length >= config.maxPrecompiled) {
        break;
      }

      final hash = _getRuleHash(entry.key, entry.value);
      if (!_precompiledHashes.contains(hash)) {
        getRule(entry.key, entry.value);
        compiled++;
      }
    }

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[RuleCacheService] Precompiled $compiled rules',
      );
    }
  }

  /// Warm up cache with book source rules
  Future<void> warmUpCache(Map<String, dynamic> bookSourceRules) async {
    final rules = <String, RuleType>{};

    // Extract all rules from book source
    if (bookSourceRules['ruleSearch'] != null) {
      final searchRule = bookSourceRules['ruleSearch'] as Map<String, dynamic>;
      for (var value in searchRule.values) {
        if (value is String && value.isNotEmpty) {
          rules[value] = RuleType.search;
        }
      }
    }

    if (bookSourceRules['ruleBookInfo'] != null) {
      final bookInfoRule =
          bookSourceRules['ruleBookInfo'] as Map<String, dynamic>;
      for (var value in bookInfoRule.values) {
        if (value is String && value.isNotEmpty) {
          rules[value] = RuleType.bookInfo;
        }
      }
    }

    if (bookSourceRules['ruleToc'] != null) {
      final tocRule = bookSourceRules['ruleToc'] as Map<String, dynamic>;
      for (var value in tocRule.values) {
        if (value is String && value.isNotEmpty) {
          rules[value] = RuleType.toc;
        }
      }
    }

    if (bookSourceRules['ruleContent'] != null) {
      final contentRule =
          bookSourceRules['ruleContent'] as Map<String, dynamic>;
      for (var value in contentRule.values) {
        if (value is String && value.isNotEmpty) {
          rules[value] = RuleType.content;
        }
      }
    }

    await precompileRules(rules);
  }

  /// Get cache statistics
  Map<String, dynamic> getStatistics() {
    final totalRequests = _cacheHits + _cacheMisses;
    final hitRate = totalRequests > 0
        ? (_cacheHits / totalRequests * 100)
        : 0.0;

    return {
      'cacheSize': _cache.length,
      'maxSize': config.maxSize,
      'cacheHits': _cacheHits,
      'cacheMisses': _cacheMisses,
      'hitRate': hitRate.toStringAsFixed(2),
      'evictions': _evictions,
      'precompilations': _precompilations,
      'precompiledCount': _precompiledHashes.length,
    };
  }

  /// Invalidate rule from cache
  void invalidateRule(String rule, RuleType type) {
    final hash = _getRuleHash(rule, type);
    _cache.remove(hash);
    _accessOrder.remove(hash);
    _precompiledHashes.remove(hash);
  }

  /// Clear all cached rules
  void clearCache() {
    _cache.clear();
    _accessOrder.clear();
    _precompiledHashes.clear();
    _cacheHits = 0;
    _cacheMisses = 0;
    _evictions = 0;
    _precompilations = 0;

    if (kDebugMode) {
      AppLogger.instance.debug('[RuleCacheService] Cache cleared');
    }
  }

  /// Clear expired rules
  void clearExpired() {
    final expiredHashes = <String>[];

    for (var entry in _cache.entries) {
      if (entry.value.isExpired(config.ttl)) {
        expiredHashes.add(entry.key);
      }
    }

    for (var hash in expiredHashes) {
      _cache.remove(hash);
      _accessOrder.remove(hash);
      _precompiledHashes.remove(hash);
    }

    if (kDebugMode && expiredHashes.isNotEmpty) {
      AppLogger.instance.debug(
        '[RuleCacheService] Cleared ${expiredHashes.length} expired rules',
      );
    }
  }
}
