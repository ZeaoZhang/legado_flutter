import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:legado_ios/services/cache/advanced_cache_manager.dart';
import 'package:legado_ios/utils/logger.dart';

/// HTTP 响应缓存服务
///
/// 为书源 HTTP 请求提供缓存支持，减少重复请求。
/// 使用 AdvancedCacheManager 实现内存+磁盘多级缓存。
///
/// 使用场景：
/// - 搜索请求缓存（短期，10分钟）
/// - 书籍详情缓存（中期，1小时）
/// - 目录请求缓存（较长，可配置）
///
/// 示例：
/// ```dart
/// final cache = HttpResponseCache.instance;
///
/// // 尝试从缓存获取
/// final cached = await cache.get(url);
/// if (cached != null) {
///   return cached;
/// }
///
/// // 发起请求
/// final response = await httpClient.get(url);
///
/// // 缓存响应
/// await cache.put(url, response.data);
/// ```
class HttpResponseCache {
  static HttpResponseCache? _instance;

  /// 单例访问
  static HttpResponseCache get instance {
    _instance ??= HttpResponseCache._();
    return _instance!;
  }

  /// 内部缓存管理器
  final AdvancedCacheManager _cacheManager;

  /// 缓存命中统计
  int _hits = 0;

  /// 缓存未命中统计
  int _misses = 0;

  HttpResponseCache._() : _cacheManager = AdvancedCacheManager() {
    if (kDebugMode) {
      AppLogger.instance.debug('[HttpResponseCache] 初始化完成');
    }
  }

  /// 生成缓存键
  ///
  /// 使用 URL + method + headers 的 MD5 哈希作为键
  String _generateKey(
    String url, {
    String method = 'GET',
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
  }) {
    final buffer = StringBuffer();
    buffer.write(method.toUpperCase());
    buffer.write(':');
    buffer.write(url);

    // 添加查询参数
    if (queryParameters != null && queryParameters.isNotEmpty) {
      final sortedParams = queryParameters.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      buffer.write('?');
      buffer.write(sortedParams.map((e) => '${e.key}=${e.value}').join('&'));
    }

    // 添加关键 headers（如果影响响应）
    if (headers != null) {
      final cacheableHeaders = ['Accept', 'Accept-Language'];
      for (final key in cacheableHeaders) {
        if (headers.containsKey(key)) {
          buffer.write('|$key:${headers[key]}');
        }
      }
    }

    // 使用 MD5 生成短键
    final bytes = utf8.encode(buffer.toString());
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  /// 获取缓存的响应
  ///
  /// [url] 请求 URL
  /// [method] HTTP 方法（默认 GET）
  /// [headers] 请求头
  /// [queryParameters] 查询参数
  ///
  /// 返回缓存的响应字符串，如果未命中返回 null
  Future<String?> get(
    String url, {
    String method = 'GET',
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
  }) async {
    final key = _generateKey(
      url,
      method: method,
      headers: headers,
      queryParameters: queryParameters,
    );

    final cached = await _cacheManager.get<String>(key, CacheType.httpResponse);

    if (cached != null) {
      _hits++;
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HttpResponseCache] ✓ 缓存命中: $url (命中率: ${hitRate.toStringAsFixed(1)}%)',
        );
      }
      return cached;
    }

    _misses++;
    if (kDebugMode) {
      AppLogger.instance.debug('[HttpResponseCache] ✗ 缓存未命中: $url');
    }
    return null;
  }

  /// 保存响应到缓存
  ///
  /// [url] 请求 URL
  /// [response] 响应内容（字符串）
  /// [method] HTTP 方法
  /// [headers] 请求头
  /// [queryParameters] 查询参数
  /// [ttl] 缓存有效期（默认使用配置的 10 分钟）
  Future<void> put(
    String url,
    String response, {
    String method = 'GET',
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
    Duration? ttl,
  }) async {
    // 跳过空响应
    if (response.isEmpty) {
      if (kDebugMode) {
        AppLogger.instance.debug('[HttpResponseCache] 跳过空响应缓存: $url');
      }
      return;
    }

    // 跳过太大的响应（>1MB）
    if (response.length > 1024 * 1024) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[HttpResponseCache] 跳过过大响应: $url (${response.length} bytes)',
        );
      }
      return;
    }

    final key = _generateKey(
      url,
      method: method,
      headers: headers,
      queryParameters: queryParameters,
    );

    await _cacheManager.put<String>(
      key,
      response,
      CacheType.httpResponse,
      expireDuration: ttl,
    );

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[HttpResponseCache] ✓ 已缓存: $url (${response.length} bytes)',
      );
    }
  }

  /// 移除指定 URL 的缓存
  Future<void> remove(
    String url, {
    String method = 'GET',
    Map<String, dynamic>? headers,
    Map<String, dynamic>? queryParameters,
  }) async {
    final key = _generateKey(
      url,
      method: method,
      headers: headers,
      queryParameters: queryParameters,
    );

    await _cacheManager.remove(key, CacheType.httpResponse);

    if (kDebugMode) {
      AppLogger.instance.debug('[HttpResponseCache] 已移除缓存: $url');
    }
  }

  /// 清除所有 HTTP 响应缓存
  Future<void> clear() async {
    await _cacheManager.clearType(CacheType.httpResponse);
    _hits = 0;
    _misses = 0;

    if (kDebugMode) {
      AppLogger.instance.debug('[HttpResponseCache] 已清除所有缓存');
    }
  }

  /// 获取缓存统计信息
  Map<String, dynamic> getStats() {
    final managerStats = _cacheManager.getStats();
    return {
      'hits': _hits,
      'misses': _misses,
      'hitRate': hitRate,
      'totalRequests': _hits + _misses,
      'cacheItems': managerStats.totalItems,
      'cacheSize': managerStats.totalSize,
      'cacheHitRate': managerStats.hitRate,
    };
  }

  /// 缓存命中率（百分比）
  double get hitRate {
    final total = _hits + _misses;
    if (total == 0) return 0.0;
    return (_hits / total) * 100;
  }

  /// 缓存命中次数
  int get hits => _hits;

  /// 缓存未命中次数
  int get misses => _misses;
}

/// 便捷扩展：为 URL 添加缓存包装
extension CachedRequest on String {
  /// 生成此 URL 的缓存键
  String get cacheKey {
    final bytes = utf8.encode(this);
    final digest = md5.convert(bytes);
    return digest.toString();
  }
}
