import 'package:legado_ios/models/cache.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 缓存仓储类
/// 管理应用缓存数据
class CacheRepository extends BaseRepository {
  static const String tableName = 'caches';

  /// Constructor
  CacheRepository({super.databaseService});

  // ===== 基础缓存方法 =====

  /// 获取缓存
  Future<Cache?> getCache(String key) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    // 先清理过期缓存
    await _clearExpiredCaches();

    final maps = await query(
      tableName,
      where: 'key = ? AND (deadline = 0 OR deadline > ?)',
      whereArgs: [key, now],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Cache.fromJson(_convertFromDb(maps.first));
  }

  /// 获取缓存值（仅返回value字段）
  Future<String?> getCacheValue(String key) async {
    final cache = await getCache(key);
    return cache?.value;
  }

  /// 设置缓存
  Future<void> putCache(Cache cache) async {
    await insert(tableName, _convertToDb(cache.toJson()));
  }

  /// 设置缓存（便捷方法）
  Future<void> putCacheValue(String key, String value, {Duration? ttl}) async {
    final cache = Cache.create(key: key, value: value, ttl: ttl);
    await putCache(cache);
  }

  /// 删除缓存
  Future<int> deleteCache(String key) async {
    return await delete(tableName, where: 'key = ?', whereArgs: [key]);
  }

  /// 检查缓存是否存在且未过期
  Future<bool> hasValidCache(String key) async {
    final cache = await getCache(key);
    return cache != null && cache.isValid;
  }

  /// 获取所有缓存
  Future<List<Cache>> getAllCaches() async {
    await _clearExpiredCaches();

    final maps = await query(tableName);
    return maps.map((map) => Cache.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取所有缓存（包括过期的）
  Future<List<Cache>> getAllCachesIncludingExpired() async {
    final maps = await query(tableName);
    return maps.map((map) => Cache.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取缓存数量
  Future<int> getCacheCount() async {
    return await count(tableName);
  }

  /// 获取有效缓存数量
  Future<int> getValidCacheCount() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return await count(
      tableName,
      where: 'deadline = 0 OR deadline > ?',
      whereArgs: [now],
    );
  }

  // ===== 批量操作 =====

  /// 批量设置缓存
  Future<void> putCaches(List<Cache> caches) async {
    await insertBatch(
      tableName,
      caches.map((cache) => _convertToDb(cache.toJson())).toList(),
    );
  }

  /// 批量删除缓存
  Future<int> deleteCaches(List<String> keys) async {
    if (keys.isEmpty) return 0;

    final placeholders = List.filled(keys.length, '?').join(',');
    return await delete(
      tableName,
      where: 'key IN ($placeholders)',
      whereArgs: keys,
    );
  }

  // ===== 清理操作 =====

  /// 清理过期缓存
  Future<int> _clearExpiredCaches() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return await delete(
      tableName,
      where: 'deadline > 0 AND deadline < ?',
      whereArgs: [now],
    );
  }

  /// 手动清理过期缓存（公开方法）
  Future<int> clearExpiredCaches() async {
    return await _clearExpiredCaches();
  }

  /// 清空所有缓存
  Future<int> clearAllCaches() async {
    return await truncate(tableName);
  }

  /// 清理指定前缀的缓存
  Future<int> clearCachesByPrefix(String prefix) async {
    return await delete(
      tableName,
      where: 'key LIKE ?',
      whereArgs: ['$prefix%'],
    );
  }

  /// 清理指定模式的缓存
  Future<int> clearCachesByPattern(String pattern) async {
    return await delete(tableName, where: 'key LIKE ?', whereArgs: [pattern]);
  }

  // ===== 源变量缓存 =====

  /// 删除源相关的变量缓存
  Future<int> deleteSourceVariables(String sourceKey) async {
    // 删除与源相关的所有缓存变量
    final keys = [
      'v_${sourceKey}_%',
      'userInfo_$sourceKey',
      'loginHeader_$sourceKey',
      'sourceVariable_$sourceKey',
    ];

    int count = 0;
    for (final key in keys) {
      count += await delete(tableName, where: 'key LIKE ?', whereArgs: [key]);
    }

    return count;
  }

  /// 获取源变量
  Future<String?> getSourceVariable(
    String sourceUrl,
    String variableName,
  ) async {
    final key = 'v_${sourceUrl}_$variableName';
    return await getCacheValue(key);
  }

  /// 设置源变量
  Future<void> setSourceVariable(
    String sourceUrl,
    String variableName,
    String value, {
    Duration? ttl,
  }) async {
    final key = 'v_${sourceUrl}_$variableName';
    await putCacheValue(key, value, ttl: ttl);
  }

  /// 获取用户信息缓存
  Future<String?> getUserInfo(String sourceUrl) async {
    final key = 'userInfo_$sourceUrl';
    return await getCacheValue(key);
  }

  /// 设置用户信息缓存
  Future<void> setUserInfo(
    String sourceUrl,
    String userInfo, {
    Duration? ttl,
  }) async {
    final key = 'userInfo_$sourceUrl';
    await putCacheValue(key, userInfo, ttl: ttl);
  }

  /// 获取登录头缓存
  Future<String?> getLoginHeader(String sourceUrl) async {
    final key = 'loginHeader_$sourceUrl';
    return await getCacheValue(key);
  }

  /// 设置登录头缓存
  Future<void> setLoginHeader(
    String sourceUrl,
    String header, {
    Duration? ttl,
  }) async {
    final key = 'loginHeader_$sourceUrl';
    await putCacheValue(key, header, ttl: ttl);
  }

  /// 获取源变量配置
  Future<String?> getSourceVariableConfig(String sourceUrl) async {
    final key = 'sourceVariable_$sourceUrl';
    return await getCacheValue(key);
  }

  /// 设置源变量配置
  Future<void> setSourceVariableConfig(
    String sourceUrl,
    String config, {
    Duration? ttl,
  }) async {
    final key = 'sourceVariable_$sourceUrl';
    await putCacheValue(key, config, ttl: ttl);
  }

  // ===== 搜索缓存 =====

  /// 获取搜索结果缓存
  Future<String?> getSearchCache(String query, String sourceUrl) async {
    final key = 'search_${sourceUrl}_$query';
    return await getCacheValue(key);
  }

  /// 设置搜索结果缓存
  Future<void> setSearchCache(
    String query,
    String sourceUrl,
    String result, {
    Duration? ttl,
  }) async {
    final key = 'search_${sourceUrl}_$query';
    await putCacheValue(key, result, ttl: ttl ?? const Duration(hours: 1));
  }

  /// 清理搜索缓存
  Future<int> clearSearchCaches() async {
    return await clearCachesByPrefix('search_');
  }

  // ===== 章节内容缓存 =====

  /// 获取章节内容缓存
  Future<String?> getChapterCache(String bookUrl, String chapterUrl) async {
    final key = 'chapter_${bookUrl}_$chapterUrl';
    return await getCacheValue(key);
  }

  /// 设置章节内容缓存
  Future<void> setChapterCache(
    String bookUrl,
    String chapterUrl,
    String content, {
    Duration? ttl,
  }) async {
    final key = 'chapter_${bookUrl}_$chapterUrl';
    await putCacheValue(key, content, ttl: ttl);
  }

  /// 删除书籍的所有章节缓存
  Future<int> deleteBookChapterCaches(String bookUrl) async {
    return await clearCachesByPrefix('chapter_${bookUrl}_');
  }

  /// 清理所有章节缓存
  Future<int> clearChapterCaches() async {
    return await clearCachesByPrefix('chapter_');
  }

  // ===== 图片缓存 =====

  /// 获取图片URL缓存
  Future<String?> getImageCache(String imageUrl) async {
    final key = 'image_$imageUrl';
    return await getCacheValue(key);
  }

  /// 设置图片URL缓存
  Future<void> setImageCache(
    String imageUrl,
    String cachedPath, {
    Duration? ttl,
  }) async {
    final key = 'image_$imageUrl';
    await putCacheValue(key, cachedPath, ttl: ttl ?? const Duration(days: 7));
  }

  /// 清理图片缓存
  Future<int> clearImageCaches() async {
    return await clearCachesByPrefix('image_');
  }

  // ===== 网络请求缓存 =====

  /// 获取HTTP响应缓存
  Future<String?> getHttpCache(String url) async {
    final key = 'http_$url';
    return await getCacheValue(key);
  }

  /// 设置HTTP响应缓存
  Future<void> setHttpCache(
    String url,
    String response, {
    Duration? ttl,
  }) async {
    final key = 'http_$url';
    await putCacheValue(key, response, ttl: ttl ?? const Duration(minutes: 30));
  }

  /// 清理HTTP缓存
  Future<int> clearHttpCaches() async {
    return await clearCachesByPrefix('http_');
  }

  // ===== 统计信息 =====

  /// 获取缓存统计信息
  Future<Map<String, dynamic>> getCacheStatistics() async {
    final all = await getAllCachesIncludingExpired();

    int validCount = 0;
    int expiredCount = 0;
    int permanentCount = 0;
    int totalSize = 0;

    for (final cache in all) {
      if (cache.deadline == 0) {
        permanentCount++;
        validCount++;
      } else if (cache.isExpired) {
        expiredCount++;
      } else {
        validCount++;
      }

      totalSize += (cache.value?.length ?? 0);
    }

    return {
      'total_count': all.length,
      'valid_count': validCount,
      'expired_count': expiredCount,
      'permanent_count': permanentCount,
      'total_size_bytes': totalSize,
      'total_size_kb': (totalSize / 1024).toStringAsFixed(2),
      'total_size_mb': (totalSize / 1024 / 1024).toStringAsFixed(2),
    };
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'key': dbMap['key'],
      'value': dbMap['value'],
      'create_time':
          DateTime.now().millisecondsSinceEpoch, // 数据库中没有存储创建时间，使用当前时间
      'deadline': dbMap['deadline'] ?? 0,
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> cacheMap) {
    return {
      'key': cacheMap['key'],
      'value': cacheMap['value'] ?? '',
      'deadline': cacheMap['deadline'] ?? 0,
    };
  }

  // ===== 维护方法 =====

  /// 优化缓存（清理过期+压缩数据库）
  Future<void> optimizeCache() async {
    await clearExpiredCaches();
    await execute('VACUUM');
  }

  /// 获取缓存大小限制建议
  Future<Map<String, dynamic>> getCacheSizeRecommendation() async {
    final stats = await getCacheStatistics();
    final totalSizeMB = double.parse(stats['total_size_mb']);

    String recommendation;
    if (totalSizeMB < 10) {
      recommendation = '缓存大小正常';
    } else if (totalSizeMB < 50) {
      recommendation = '缓存较大，建议定期清理';
    } else if (totalSizeMB < 100) {
      recommendation = '缓存偏大，建议清理过期和无用缓存';
    } else {
      recommendation = '缓存过大，强烈建议清理';
    }

    return {
      'total_size_mb': totalSizeMB,
      'recommendation': recommendation,
      'should_clean': totalSizeMB > 50,
    };
  }
}
