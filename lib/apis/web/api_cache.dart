import 'dart:collection';
import 'package:crypto/crypto.dart';
import 'dart:convert';

/// API response cache entry
class CacheEntry<T> {
  final T data;
  final DateTime timestamp;
  final Duration ttl;
  final Map<String, String>? headers;

  CacheEntry({
    required this.data,
    required this.timestamp,
    required this.ttl,
    this.headers,
  });

  bool get isExpired {
    return DateTime.now().difference(timestamp) > ttl;
  }

  Duration get remainingTime {
    final elapsed = DateTime.now().difference(timestamp);
    final remaining = ttl - elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }
}

/// API response caching service
class ApiCache {
  final int _maxSize;
  final Duration _defaultTtl;
  final LinkedHashMap<String, CacheEntry<dynamic>> _cache = LinkedHashMap();

  int _hits = 0;
  int _misses = 0;

  ApiCache({
    int maxSize = 100,
    Duration defaultTtl = const Duration(minutes: 5),
  }) : _maxSize = maxSize,
       _defaultTtl = defaultTtl;

  /// Get cached data
  T? get<T>(String key) {
    final entry = _cache[key];

    if (entry == null) {
      _misses++;
      return null;
    }

    if (entry.isExpired) {
      _cache.remove(key);
      _misses++;
      return null;
    }

    _hits++;
    return entry.data as T;
  }

  /// Set cache data
  void set(
    String key,
    dynamic data, {
    Duration? ttl,
    Map<String, String>? headers,
  }) {
    // Evict oldest entry if cache is full
    if (_cache.length >= _maxSize) {
      final firstKey = _cache.keys.first;
      _cache.remove(firstKey);
    }

    _cache[key] = CacheEntry(
      data: data,
      timestamp: DateTime.now(),
      ttl: ttl ?? _defaultTtl,
      headers: headers,
    );
  }

  /// Check if key exists and is not expired
  bool has(String key) {
    final entry = _cache[key];
    if (entry == null) return false;

    if (entry.isExpired) {
      _cache.remove(key);
      return false;
    }

    return true;
  }

  /// Remove cached data
  void remove(String key) {
    _cache.remove(key);
  }

  /// Clear all cache
  void clear() {
    _cache.clear();
    _hits = 0;
    _misses = 0;
  }

  /// Clear expired entries
  void clearExpired() {
    _cache.removeWhere((key, entry) => entry.isExpired);
  }

  /// Generate cache key from request
  static String generateKey(
    String method,
    String path,
    Map<String, String>? params,
  ) {
    final buffer = StringBuffer()
      ..write(method)
      ..write(':')
      ..write(path);

    if (params != null && params.isNotEmpty) {
      final sortedParams = params.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));

      buffer.write('?');
      buffer.write(sortedParams.map((e) => '${e.key}=${e.value}').join('&'));
    }

    final keyString = buffer.toString();
    final bytes = utf8.encode(keyString);
    final digest = sha256.convert(bytes);

    return digest.toString();
  }

  /// Get cache statistics
  Map<String, dynamic> getStats() {
    final total = _hits + _misses;
    final hitRate = total > 0
        ? (_hits / total * 100).toStringAsFixed(2)
        : '0.00';

    return {
      'size': _cache.length,
      'maxSize': _maxSize,
      'hits': _hits,
      'misses': _misses,
      'hitRate': '$hitRate%',
      'entries': _cache.length,
    };
  }

  /// Get cache info for a specific key
  Map<String, dynamic>? getInfo(String key) {
    final entry = _cache[key];
    if (entry == null) return null;

    return {
      'key': key,
      'timestamp': entry.timestamp.toIso8601String(),
      'ttl': entry.ttl.inSeconds,
      'remainingTime': entry.remainingTime.inSeconds,
      'expired': entry.isExpired,
      'headers': entry.headers,
    };
  }

  /// Get all cache keys
  List<String> getKeys() {
    return _cache.keys.toList();
  }

  /// Get cache size in entries
  int get size => _cache.length;

  /// Get hit rate
  double get hitRate {
    final total = _hits + _misses;
    return total > 0 ? _hits / total : 0.0;
  }
}

/// Cache configuration for different endpoint types
class CacheConfig {
  static const Duration noCache = Duration.zero;
  static const Duration short = Duration(minutes: 1);
  static const Duration medium = Duration(minutes: 5);
  static const Duration long = Duration(minutes: 30);
  static const Duration veryLong = Duration(hours: 1);

  /// Get cache duration for an endpoint
  static Duration getDuration(String path) {
    // Static data that rarely changes
    if (path.startsWith('/api/config') || path.startsWith('/api/system')) {
      return long;
    }

    // Book sources and search results
    if (path.startsWith('/api/sources') || path.startsWith('/api/search')) {
      return medium;
    }

    // Book list and chapter list
    if (path.startsWith('/api/books') || path.startsWith('/api/chapters')) {
      return short;
    }

    // Real-time data - no cache
    if (path.startsWith('/api/reading/progress')) {
      return noCache;
    }

    return noCache; // Default: no cache
  }

  /// Check if endpoint should be cached
  static bool shouldCache(String method, String path) {
    // Only cache GET requests
    if (method != 'GET') return false;

    // Don't cache auth endpoints
    if (path.startsWith('/api/auth')) return false;

    // Don't cache real-time data
    if (path.startsWith('/api/reading/progress')) return false;

    return true;
  }
}
