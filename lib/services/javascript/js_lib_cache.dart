import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/network_service.dart';
import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/services/javascript/js_lib_preprocessor.dart';

/// JavaScript library cache for book sources
///
/// This class manages the loading, caching, and injection of JavaScript libraries
/// defined in book source jsLib fields, matching Android's SharedJsScope functionality.
class JsLibCache {
  static JsLibCache? _instance;

  final NetworkService _networkService;
  final CacheRepository? _cacheRepository;
  final JsLibPreprocessor _preprocessor;

  /// In-memory cache of loaded jsLib scripts
  final Map<String, String> _memoryCache = {};

  /// Track which jsLib keys have been loaded
  final Set<String> _loadedKeys = {};

  /// Get singleton instance
  static JsLibCache get instance {
    _instance ??= JsLibCache._();
    return _instance!;
  }

  /// Create cache with custom dependencies
  factory JsLibCache({
    NetworkService? networkService,
    CacheRepository? cacheRepository,
  }) {
    _instance = JsLibCache._(
      networkService: networkService,
      cacheRepository: cacheRepository,
    );
    return _instance!;
  }

  JsLibCache._({
    NetworkService? networkService,
    CacheRepository? cacheRepository,
    JsLibPreprocessor? preprocessor,
  }) : _networkService = networkService ?? NetworkService(),
       _cacheRepository = cacheRepository,
       _preprocessor = preprocessor ?? JsLibPreprocessor.instance;

  /// Generate cache key from jsLib content
  String _getCacheKey(String jsLib) {
    final bytes = utf8.encode(jsLib);
    final digest = md5.convert(bytes);
    // Bump when preprocessing changes so persisted transformed code is rebuilt.
    return 'jslib_v2_${digest.toString()}';
  }

  /// Check if a jsLib is already loaded
  bool isLoaded(String jsLib) {
    final key = _getCacheKey(jsLib);
    return _loadedKeys.contains(key);
  }

  /// Load and cache a jsLib
  ///
  /// This method supports three jsLib formats:
  /// 1. Direct JavaScript code (string)
  /// 2. Remote URL (http://, https://)
  /// 3. JSON map with multiple remote scripts
  ///
  /// Returns the combined JavaScript code ready for injection
  Future<String> load(String jsLib, {CancelToken? cancelToken}) async {
    if (cancelToken?.cancelError case final error?) throw error;
    if (jsLib.isEmpty) {
      return '';
    }

    // Generate cache key
    final cacheKey = _getCacheKey(jsLib);

    // Check memory cache first
    if (_memoryCache.containsKey(cacheKey)) {
      _loadedKeys.add(cacheKey);
      if (kDebugMode) {
        AppLogger.instance.debug('[JsLibCache] Hit memory cache: $cacheKey');
      }
      return _memoryCache[cacheKey]!;
    }

    // Check persistent cache
    if (_cacheRepository != null) {
      final cached = await _cacheRepository.getCacheValue(cacheKey);
      if (cancelToken?.cancelError case final error?) throw error;
      if (cached != null && cached.isNotEmpty) {
        _memoryCache[cacheKey] = cached;
        _loadedKeys.add(cacheKey);
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[JsLibCache] Hit persistent cache: $cacheKey',
          );
        }
        return cached;
      }
    }

    // Load jsLib
    String jsCode;

    try {
      if (_isUrl(jsLib)) {
        // Format 1: Direct URL
        jsCode = await _loadFromUrl(jsLib, cancelToken);
      } else if (_isJson(jsLib)) {
        // Format 2: JSON map with multiple URLs
        jsCode = await _loadFromJsonMap(jsLib, cancelToken);
      } else {
        // Format 3: Direct JavaScript code
        jsCode = jsLib;
      }

      if (cancelToken?.cancelError case final error?) throw error;

      // 预处理 jsLib（处理 Android 特有代码）
      jsCode = _preprocessor.preprocess(jsCode);

      // Cache the loaded code (缓存预处理后的代码)
      _memoryCache[cacheKey] = jsCode;
      _loadedKeys.add(cacheKey);

      // Persist to disk if repository available
      if (_cacheRepository != null && jsCode.isNotEmpty) {
        await _cacheRepository.putCacheValue(
          cacheKey,
          jsCode,
          ttl: const Duration(days: 7), // Cache for 7 days
        );
      }

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[JsLibCache] Loaded and cached: $cacheKey (${jsCode.length} chars)',
        );
      }

      return jsCode;
    } catch (e) {
      if (cancelToken?.cancelError case final error?) throw error;
      if (kDebugMode) {
        AppLogger.instance.debug('[JsLibCache] Failed to load jsLib: $e');
      }
      // Return empty string on error to prevent breaking the source
      return '';
    }
  }

  /// Load JavaScript from a remote URL
  Future<String> _loadFromUrl(String url, CancelToken? cancelToken) async {
    if (cancelToken?.cancelError case final error?) throw error;
    final response = await _networkService.request(url, cancelToken: cancelToken);
    if (cancelToken?.cancelError case final error?) throw error;
    if (!response.isSuccess) {
      throw Exception('Failed to load jsLib from $url: ${response.statusCode}');
    }
    return response.data.toString();
  }

  /// Load JavaScript from a JSON map of URLs
  ///
  /// Expected format: {"lib1": "http://...", "lib2": "http://..."}
  Future<String> _loadFromJsonMap(
    String jsonString,
    CancelToken? cancelToken,
  ) async {
    try {
      final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
      final buffer = StringBuffer();

      for (var entry in jsonMap.entries) {
        final key = entry.key;
        final value = entry.value.toString();

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[JsLibCache] Loading jsLib[$key] from $value',
          );
        }

        if (_isUrl(value)) {
          final code = await _loadFromUrl(value, cancelToken);
          buffer.writeln('// jsLib[$key]');
          buffer.writeln(code);
          buffer.writeln();
        } else {
          // Value is direct code
          buffer.writeln('// jsLib[$key]');
          buffer.writeln(value);
          buffer.writeln();
        }
      }

      return buffer.toString();
    } catch (e) {
      throw Exception('Failed to parse jsLib JSON map: $e');
    }
  }

  /// Check if a string is a URL
  bool _isUrl(String str) {
    return str.startsWith('http://') || str.startsWith('https://');
  }

  /// Check if a string is JSON
  bool _isJson(String str) {
    if (!str.trim().startsWith('{')) {
      return false;
    }
    try {
      jsonDecode(str);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Clear a specific jsLib from cache
  Future<void> clear(String jsLib) async {
    final cacheKey = _getCacheKey(jsLib);
    _memoryCache.remove(cacheKey);
    _loadedKeys.remove(cacheKey);

    if (_cacheRepository != null) {
      await _cacheRepository.deleteCache(cacheKey);
    }

    if (kDebugMode) {
      AppLogger.instance.debug('[JsLibCache] Cleared cache: $cacheKey');
    }
  }

  /// Clear all jsLib caches
  Future<void> clearAll() async {
    _memoryCache.clear();
    _loadedKeys.clear();

    if (_cacheRepository != null) {
      await _cacheRepository.clearCachesByPrefix('jslib_');
    }

    if (kDebugMode) {
      AppLogger.instance.debug('[JsLibCache] Cleared all jsLib caches');
    }
  }

  /// Get cache statistics
  Map<String, dynamic> getStatistics() {
    return {
      'memory_cache_size': _memoryCache.length,
      'loaded_keys': _loadedKeys.length,
      'total_chars': _memoryCache.values.fold<int>(
        0,
        (sum, code) => sum + code.length,
      ),
    };
  }

  /// Preload jsLibs for frequently used sources
  Future<void> preload(List<String> jsLibs) async {
    for (final jsLib in jsLibs) {
      if (jsLib.isEmpty || isLoaded(jsLib)) {
        continue;
      }

      try {
        await load(jsLib);
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.debug('[JsLibCache] Failed to preload jsLib: $e');
        }
        // Continue with other jsLibs on error
      }
    }
  }
}
