import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/book_chapter.dart';

/// 页面缓存管理器
///
/// 负责缓存已经分页的章节页面，避免重复计算
/// 参考 Android 版本的 TextPageFactory 缓存策略
class PageCacheManager {
  /// 构造函数
  PageCacheManager({this.maxCacheSize = 10});

  /// 最大缓存章节数（默认10章）
  final int maxCacheSize;

  /// 缓存键（章节唯一标识）
  /// 格式: "bookUrl_chapterIndex_configHash"
  final Map<String, List<TextPage>> _cache = <String, List<TextPage>>{};

  /// 缓存访问时间记录（用于 LRU 淘汰）
  final Map<String, DateTime> _accessTime = <String, DateTime>{};

  /// 缓存大小记录（用于内存管理）
  final Map<String, int> _cacheSize = <String, int>{};

  /// 总缓存大小（字节）
  int _totalCacheSize = 0;

  /// 最大总缓存大小（默认 50MB）
  static const int maxTotalCacheSize = 50 * 1024 * 1024;

  /// 生成缓存键
  ///
  /// 参数:
  /// - [chapter]: 章节信息
  /// - [configHash]: 配置哈希值（包括字体、大小、行距等影响分页的因素）
  ///
  /// 返回: 缓存键字符串
  String _generateCacheKey(BookChapter chapter, int configHash) {
    return '${chapter.bookUrl}_${chapter.index}_$configHash';
  }

  /// 获取缓存的页面列表
  ///
  /// 参数:
  /// - [chapter]: 章节信息
  /// - [configHash]: 配置哈希值
  ///
  /// 返回: 缓存的页面列表，如果不存在返回 null
  List<TextPage>? getCachedPages(BookChapter chapter, int configHash) {
    final String key = _generateCacheKey(chapter, configHash);

    if (_cache.containsKey(key)) {
      // 更新访问时间
      _accessTime[key] = DateTime.now();

      AppLogger.instance.debug('页面缓存命中: $key, 页数: ${_cache[key]!.length}');
      return _cache[key];
    }

    AppLogger.instance.debug('页面缓存未命中: $key');
    return null;
  }

  /// 缓存页面列表
  ///
  /// 参数:
  /// - [chapter]: 章节信息
  /// - [configHash]: 配置哈希值
  /// - [pages]: 页面列表
  void cachePages(BookChapter chapter, int configHash, List<TextPage> pages) {
    final String key = _generateCacheKey(chapter, configHash);

    // 估算缓存大小（粗略计算：每页约 2KB）
    final int estimatedSize = pages.length * 2048;

    // 检查是否需要清理缓存
    if (_cache.length >= maxCacheSize ||
        _totalCacheSize + estimatedSize > maxTotalCacheSize) {
      _evictOldestCache();
    }

    // 添加到缓存
    _cache[key] = pages;
    _accessTime[key] = DateTime.now();
    _cacheSize[key] = estimatedSize;
    _totalCacheSize += estimatedSize;

    AppLogger.instance.debug(
      '页面已缓存: $key, 页数: ${pages.length}, 大小: ${estimatedSize}B, 总大小: ${_totalCacheSize}B',
    );
  }

  /// 淘汰最旧的缓存（LRU 策略）
  void _evictOldestCache() {
    if (_cache.isEmpty) return;

    // 找到最旧的缓存键
    String? oldestKey;
    DateTime? oldestTime;

    _accessTime.forEach((String key, DateTime time) {
      if (oldestTime == null || time.isBefore(oldestTime!)) {
        oldestTime = time;
        oldestKey = key;
      }
    });

    if (oldestKey != null) {
      removeCacheByKey(oldestKey!);
      AppLogger.instance.debug('淘汰最旧缓存: $oldestKey');
    }
  }

  /// 移除指定键的缓存
  ///
  /// 参数:
  /// - [key]: 缓存键
  void removeCacheByKey(String key) {
    if (_cache.containsKey(key)) {
      _cache.remove(key);
      _accessTime.remove(key);

      final int size = _cacheSize.remove(key) ?? 0;
      _totalCacheSize -= size;

      AppLogger.instance.debug('移除缓存: $key, 释放: ${size}B');
    }
  }

  /// 移除指定章节的所有缓存
  ///
  /// 参数:
  /// - [chapter]: 章节信息
  void removeCacheByChapter(BookChapter chapter) {
    final String prefix = '${chapter.bookUrl}_${chapter.index}_';
    final List<String> keysToRemove = _cache.keys
        .where((String key) => key.startsWith(prefix))
        .toList();

    for (final String key in keysToRemove) {
      removeCacheByKey(key);
    }
  }

  /// 清空所有缓存
  void clearAll() {
    _cache.clear();
    _accessTime.clear();
    _cacheSize.clear();
    _totalCacheSize = 0;

    AppLogger.instance.debug('清空所有页面缓存');
  }

  /// 获取缓存统计信息
  ///
  /// 返回: Map 包含缓存统计数据
  Map<String, dynamic> getStats() {
    return <String, dynamic>{
      'cachedChapters': _cache.length,
      'totalPages': _cache.values.fold<int>(
        0,
        (int sum, List<TextPage> pages) => sum + pages.length,
      ),
      'totalCacheSize': _totalCacheSize,
      'totalCacheSizeMB': _totalCacheSize / (1024 * 1024),
      'maxCacheSize': maxCacheSize,
      'maxTotalCacheSizeMB': maxTotalCacheSize / (1024 * 1024),
    };
  }

  /// 打印缓存统计信息
  void printStats() {
    final Map<String, dynamic> stats = getStats();
    AppLogger.instance.debug('===== 页面缓存统计 =====');
    AppLogger.instance.debug('缓存章节数: ${stats['cachedChapters']}');
    AppLogger.instance.debug('总页面数: ${stats['totalPages']}');
    AppLogger.instance.debug(
      '总缓存大小: ${stats['totalCacheSizeMB'].toStringAsFixed(2)} MB',
    );
    AppLogger.instance.debug('最大缓存章节数: ${stats['maxCacheSize']}');
    AppLogger.instance.debug(
      '最大缓存大小: ${stats['maxTotalCacheSizeMB'].toStringAsFixed(2)} MB',
    );
    AppLogger.instance.debug('=======================');
  }

  /// 释放资源
  void dispose() {
    clearAll();
  }
}
