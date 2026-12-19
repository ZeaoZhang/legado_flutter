import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:synchronized/synchronized.dart';

import 'package:legado_ios/utils/logger.dart';

/// 缓存类型
enum CacheType {
  /// 章节内容缓存
  chapterContent,

  /// 书籍封面缓存
  bookCover,

  /// 网络图片缓存
  networkImage,

  /// 搜索结果缓存
  searchResult,

  /// 书籍信息缓存
  bookInfo,

  /// 目录缓存
  tocCache,

  /// HTTP响应缓存（书源请求）
  httpResponse,
}

// ============================================================================
// 三层缓存架构说明:
// L1 热层 (Hot Cache): LRU 缓存，存储最频繁访问的数据，容量有限（默认100项）
// L2 温层 (Warm Cache): 带过期时间的内存缓存，存储近期访问的数据
// L3 冷层 (Cold Cache): 磁盘缓存，持久化存储，有大小配额限制
//
// 访问流程: L1 -> L2 -> L3
// 写入流程: 同时写入 L1 + L2，异步写入 L3
// 淘汰策略: L1 按 LRU 淘汰，L2 按过期时间淘汰，L3 按访问时间淘汰最旧的 20%
// ============================================================================

/// LRU 缓存实现
///
/// 使用 LinkedHashMap 实现访问顺序的 LRU 淘汰策略
/// 当缓存满时，淘汰最久未访问的项
class LruCache<K, V> {
  final int maxSize;
  final LinkedHashMap<K, V> _cache = LinkedHashMap<K, V>();

  LruCache({required this.maxSize});

  /// 获取缓存项，并将其移动到最近访问位置
  V? get(K key) {
    if (!_cache.containsKey(key)) return null;
    // 移动到末尾（最近访问）
    final value = _cache.remove(key);
    _cache[key] = value as V;
    return value;
  }

  /// 添加或更新缓存项
  void put(K key, V value) {
    if (_cache.containsKey(key)) {
      _cache.remove(key);
    } else if (_cache.length >= maxSize) {
      // 移除最久未访问的项（队首）
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }

  /// 检查是否包含指定键
  bool containsKey(K key) => _cache.containsKey(key);

  /// 移除指定键
  void remove(K key) => _cache.remove(key);

  /// 清空缓存
  void clear() => _cache.clear();

  /// 获取当前缓存项数量
  int get length => _cache.length;

  /// 获取所有键
  Iterable<K> get keys => _cache.keys;
}

/// 带过期时间的缓存条目
///
/// 用于 L2 温层缓存，支持 TTL（Time To Live）机制
class CacheEntry<T> {
  final T value;

  /// 过期时间戳（毫秒），0 表示永不过期
  final int deadline;

  /// 创建时间戳（毫秒）
  final int createTime;

  /// 数据大小（字节）
  final int size;

  CacheEntry(this.value, {Duration? ttl, required this.size})
    : deadline = ttl != null
          ? DateTime.now().add(ttl).millisecondsSinceEpoch
          : 0,
      createTime = DateTime.now().millisecondsSinceEpoch;

  /// 检查是否已过期
  bool get isExpired =>
      deadline > 0 && DateTime.now().millisecondsSinceEpoch > deadline;
}

/// 缓存项（兼容旧接口，用于磁盘序列化）
class CacheItem<T> {
  final String key;
  final T data;
  final DateTime createTime;
  final DateTime expireTime;
  final int size;

  const CacheItem({
    required this.key,
    required this.data,
    required this.createTime,
    required this.expireTime,
    required this.size,
  });

  bool get isExpired => DateTime.now().isAfter(expireTime);

  Map<String, dynamic> toJson() {
    return {
      'key': key,
      'data': _dataToJson(data),
      'createTime': createTime.millisecondsSinceEpoch,
      'expireTime': expireTime.millisecondsSinceEpoch,
      'size': size,
    };
  }

  dynamic _dataToJson(T data) {
    if (data is String) {
      return data;
    } else if (data is Uint8List) {
      return base64Encode(data);
    } else if (data is Map || data is List) {
      return data;
    } else {
      return data.toString();
    }
  }

  static CacheItem<T> fromJson<T>(Map<String, dynamic> json) {
    T data;
    if (T == String) {
      data = json['data'] as T;
    } else if (T == Uint8List) {
      data = base64Decode(json['data']) as T;
    } else {
      data = json['data'] as T;
    }

    return CacheItem<T>(
      key: json['key'],
      data: data,
      createTime: DateTime.fromMillisecondsSinceEpoch(json['createTime']),
      expireTime: DateTime.fromMillisecondsSinceEpoch(json['expireTime']),
      size: json['size'],
    );
  }
}

/// 缓存策略配置
class CacheConfig {
  /// 最大缓存大小（字节）- L3 磁盘层配额
  final int maxCacheSize;

  /// 默认过期时间
  final Duration defaultExpireDuration;

  /// 不同类型缓存的过期时间配置
  final Map<CacheType, Duration> typeExpireDurations;

  /// 最大缓存项数量 - L2 温层限制
  final int maxCacheCount;

  /// L1 热层最大项数
  final int hotCacheSize;

  const CacheConfig({
    this.maxCacheSize = 100 * 1024 * 1024, // 100MB
    this.defaultExpireDuration = const Duration(hours: 24),
    this.typeExpireDurations = const {
      CacheType.chapterContent: Duration(days: 30),
      CacheType.bookCover: Duration(days: 7),
      CacheType.networkImage: Duration(days: 3),
      CacheType.searchResult: Duration(hours: 2),
      CacheType.bookInfo: Duration(days: 1),
      CacheType.tocCache: Duration(days: 7),
      CacheType.httpResponse: Duration(minutes: 10), // HTTP响应缓存10分钟
    },
    this.maxCacheCount = 10000,
    this.hotCacheSize = 100, // L1 热层默认 100 项
  });
}

/// 增强缓存管理器 - 三层缓存架构
///
/// 架构:
/// - L1 热层 (Hot Cache): LRU 缓存，最频繁访问的数据
/// - L2 温层 (Warm Cache): 带 TTL 的内存缓存
/// - L3 冷层 (Cold Cache): 磁盘持久化缓存
class AdvancedCacheManager {
  static AdvancedCacheManager? _instance;
  late final CacheConfig _config;

  // ========== 三层缓存结构 ==========

  /// L1 热层: LRU 缓存，存储最频繁访问的数据
  late final LruCache<String, dynamic> _hotCache;

  /// L2 温层: 带过期时间的内存缓存
  final Map<String, CacheEntry<dynamic>> _warmCache = {};

  /// L3 冷层: 磁盘缓存目录（延迟初始化）
  String? _diskCacheDir;

  // ========== 并发控制 ==========

  /// 全局锁，保护缓存操作的线程安全
  final Lock _lock = Lock();

  // ========== 缓存统计 ==========

  /// L2 温层总大小（字节）
  int _warmCacheSize = 0;

  /// L3 冷层当前大小（字节）
  int _diskCacheSize = 0;

  /// 缓存命中次数
  int _cacheHits = 0;

  /// 缓存未命中次数
  int _cacheMisses = 0;

  /// L1 命中次数
  int _l1Hits = 0;

  /// L2 命中次数
  int _l2Hits = 0;

  /// L3 命中次数
  int _l3Hits = 0;

  AdvancedCacheManager._internal({CacheConfig? config}) {
    _config = config ?? const CacheConfig();
    _hotCache = LruCache<String, dynamic>(maxSize: _config.hotCacheSize);
    _initializeCache();
  }

  factory AdvancedCacheManager({CacheConfig? config}) {
    _instance ??= AdvancedCacheManager._internal(config: config);
    return _instance!;
  }

  Future<void> _initializeCache() async {
    try {
      // 初始化磁盘缓存目录
      final appDir = await getApplicationDocumentsDirectory();
      _diskCacheDir = path.join(appDir.path, 'cache');
      final cacheDir = Directory(_diskCacheDir!);
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }

      // 计算当前磁盘缓存大小
      await _calculateDiskCacheSize();

      // 清理过期缓存
      await _cleanExpiredCache();

      AppLogger.instance.debug(
        '[CACHE] 三层缓存初始化完成. L1: ${_hotCache.length}项, L2: ${_warmCache.length}项, '
        'L3: ${_formatSize(_diskCacheSize)}',
      );
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 缓存初始化失败: $e');
    }
  }

  /// 获取缓存 - 三层查询
  ///
  /// 查询顺序: L1 热层 -> L2 温层 -> L3 冷层
  /// 命中后会将数据提升到更高层级
  Future<T?> get<T>(String key, CacheType type) async {
    final fullKey = _buildCacheKey(key, type);

    return await _lock.synchronized(() async {
      try {
        // 1. 检查 L1 热层
        final hotValue = _hotCache.get(fullKey);
        if (hotValue != null) {
          _cacheHits++;
          _l1Hits++;
          AppLogger.instance.debug('[CACHE] L1 命中: $fullKey');
          return hotValue as T?;
        }

        // 2. 检查 L2 温层
        final warmEntry = _warmCache[fullKey];
        if (warmEntry != null) {
          if (!warmEntry.isExpired) {
            // 提升到 L1
            _hotCache.put(fullKey, warmEntry.value);
            _cacheHits++;
            _l2Hits++;
            AppLogger.instance.debug('[CACHE] L2 命中并提升到 L1: $fullKey');
            return warmEntry.value as T?;
          } else {
            // 清理过期项
            _warmCache.remove(fullKey);
            _warmCacheSize -= warmEntry.size;
            AppLogger.instance.debug('[CACHE] L2 过期清理: $fullKey');
          }
        }

        // 3. 检查 L3 冷层（磁盘）
        final diskItem = await _getDiskCache<T>(fullKey, type);
        if (diskItem != null && !diskItem.isExpired) {
          // 提升到 L1 和 L2
          _hotCache.put(fullKey, diskItem.data);
          _warmCache[fullKey] = CacheEntry<T>(
            diskItem.data,
            ttl: diskItem.expireTime.difference(DateTime.now()),
            size: diskItem.size,
          );
          _warmCacheSize += diskItem.size;
          _cacheHits++;
          _l3Hits++;
          AppLogger.instance.debug('[CACHE] L3 命中并提升到 L1/L2: $fullKey');
          return diskItem.data;
        }

        _cacheMisses++;
        return null;
      } catch (e) {
        AppLogger.instance.debug('[CACHE ERROR] 获取缓存失败: $e');
        _cacheMisses++;
        return null;
      }
    });
  }

  /// 设置缓存 - 三层写入
  ///
  /// 同步写入 L1 和 L2，异步写入 L3（不阻塞）
  Future<void> put<T>(
    String key,
    T data,
    CacheType type, {
    Duration? expireDuration,
  }) async {
    final fullKey = _buildCacheKey(key, type);
    final expire =
        expireDuration ??
        _config.typeExpireDurations[type] ??
        _config.defaultExpireDuration;
    final size = _calculateDataSize(data);

    await _lock.synchronized(() async {
      try {
        // 确保 L2 有足够空间
        await _ensureWarmCacheSpace(size);

        // 写入 L1 热层
        _hotCache.put(fullKey, data);

        // 写入 L2 温层
        final oldEntry = _warmCache[fullKey];
        if (oldEntry != null) {
          _warmCacheSize -= oldEntry.size;
        }
        _warmCache[fullKey] = CacheEntry<T>(data, ttl: expire, size: size);
        _warmCacheSize += size;

        AppLogger.instance.debug(
          '[CACHE] 写入 L1/L2: $fullKey, 大小: ${_formatSize(size)}',
        );
      } catch (e) {
        AppLogger.instance.debug('[CACHE ERROR] 写入缓存失败: $e');
      }
    });

    // 异步写入 L3 冷层（不阻塞主流程）
    _writeToDiskAsync(fullKey, data, type, expire, size);
  }

  /// 异步写入磁盘缓存
  void _writeToDiskAsync<T>(
    String fullKey,
    T data,
    CacheType type,
    Duration expire,
    int size,
  ) {
    // 使用 Future 异步执行，不等待完成
    Future(() async {
      try {
        final cacheItem = CacheItem<T>(
          key: fullKey,
          data: data,
          createTime: DateTime.now(),
          expireTime: DateTime.now().add(expire),
          size: size,
        );

        await _saveToDisk(cacheItem, type);
        _diskCacheSize += size;

        // 检查磁盘配额
        await _ensureDiskQuota();

        AppLogger.instance.debug('[CACHE] 异步写入 L3: $fullKey');
      } catch (e) {
        AppLogger.instance.debug('[CACHE ERROR] 异步写入磁盘失败: $e');
      }
    });
  }

  /// 删除缓存
  Future<void> remove(String key, CacheType type) async {
    final fullKey = _buildCacheKey(key, type);

    await _lock.synchronized(() async {
      try {
        // 从 L1 移除
        _hotCache.remove(fullKey);

        // 从 L2 移除
        final warmEntry = _warmCache.remove(fullKey);
        if (warmEntry != null) {
          _warmCacheSize -= warmEntry.size;
        }

        // 从 L3 移除
        await _removeFromDisk(fullKey, type);
        AppLogger.instance.debug('[CACHE] 已删除: $fullKey');
      } catch (e) {
        AppLogger.instance.debug('[CACHE ERROR] 删除缓存失败: $e');
      }
    });
  }

  /// 清空指定类型的缓存
  Future<void> clearType(CacheType type) async {
    await _lock.synchronized(() async {
      try {
        final prefix = '${type.name}_';

        // 清理 L1
        final l1KeysToRemove = _hotCache.keys
            .where((k) => k.startsWith(prefix))
            .toList();
        for (final key in l1KeysToRemove) {
          _hotCache.remove(key);
        }

        // 清理 L2
        final l2KeysToRemove = _warmCache.keys
            .where((k) => k.startsWith(prefix))
            .toList();
        for (final key in l2KeysToRemove) {
          final entry = _warmCache.remove(key);
          if (entry != null) {
            _warmCacheSize -= entry.size;
          }
        }

        // 清理 L3
        await _clearDiskCacheType(type);

        AppLogger.instance.debug('[CACHE] 已清空类型: ${type.name}');
      } catch (e) {
        AppLogger.instance.debug('[CACHE ERROR] 清空类型缓存失败: $e');
      }
    });
  }

  /// 清空所有缓存
  Future<void> clearAll() async {
    await _lock.synchronized(() async {
      try {
        // 清空 L1
        _hotCache.clear();

        // 清空 L2
        _warmCache.clear();
        _warmCacheSize = 0;

        // 清空 L3
        if (_diskCacheDir != null) {
          final cacheDir = Directory(_diskCacheDir!);
          if (await cacheDir.exists()) {
            await cacheDir.delete(recursive: true);
            await cacheDir.create(recursive: true);
          }
        }
        _diskCacheSize = 0;

        AppLogger.instance.debug('[CACHE] 已清空所有缓存');
      } catch (e) {
        AppLogger.instance.debug('[CACHE ERROR] 清空所有缓存失败: $e');
      }
    });
  }

  /// 释放资源
  void dispose() {
    _hotCache.clear();
    _warmCache.clear();
    _warmCacheSize = 0;
    AppLogger.instance.debug('[CACHE] 缓存管理器已释放');
  }

  /// 获取缓存统计信息
  CacheStats getStats() {
    return CacheStats(
      totalItems: _warmCache.length,
      totalSize: _warmCacheSize + _diskCacheSize,
      cacheHits: _cacheHits,
      cacheMisses: _cacheMisses,
      hitRate: _cacheHits + _cacheMisses > 0
          ? _cacheHits / (_cacheHits + _cacheMisses)
          : 0.0,
      maxSize: _config.maxCacheSize,
      l1Items: _hotCache.length,
      l2Items: _warmCache.length,
      l1Hits: _l1Hits,
      l2Hits: _l2Hits,
      l3Hits: _l3Hits,
      warmCacheSize: _warmCacheSize,
      diskCacheSize: _diskCacheSize,
    );
  }

  // ========== 私有方法 ==========

  /// 构建缓存键
  String _buildCacheKey(String key, CacheType type) {
    final hash = sha256.convert(utf8.encode(key)).toString();
    return '${type.name}_$hash';
  }

  /// 计算数据大小
  int _calculateDataSize(dynamic data) {
    if (data is String) {
      return utf8.encode(data).length;
    } else if (data is Uint8List) {
      return data.length;
    } else if (data is List || data is Map) {
      return utf8.encode(jsonEncode(data)).length;
    } else {
      return utf8.encode(data.toString()).length;
    }
  }

  /// 确保 L2 温层有足够空间
  Future<void> _ensureWarmCacheSpace(int requiredSize) async {
    // L2 温层占总配额的 30%
    while ((_warmCacheSize + requiredSize > _config.maxCacheSize * 0.3 ||
            _warmCache.length >= _config.maxCacheCount) &&
        _warmCache.isNotEmpty) {
      // 按创建时间排序，淘汰最旧的
      String? oldestKey;
      int oldestTime = DateTime.now().millisecondsSinceEpoch;

      for (final entry in _warmCache.entries) {
        if (entry.value.createTime < oldestTime) {
          oldestTime = entry.value.createTime;
          oldestKey = entry.key;
        }
      }

      if (oldestKey != null) {
        final removed = _warmCache.remove(oldestKey);
        if (removed != null) {
          _warmCacheSize -= removed.size;
          _hotCache.remove(oldestKey); // 同时从 L1 移除
        }
      } else {
        break;
      }
    }
  }

  /// 确保磁盘缓存配额
  Future<void> _ensureDiskQuota() async {
    if (_diskCacheSize <= _config.maxCacheSize) return;

    try {
      if (_diskCacheDir == null) return;

      final dir = Directory(_diskCacheDir!);
      if (!await dir.exists()) return;

      // 收集所有缓存文件
      final List<FileSystemEntity> allFiles = [];
      await for (final typeDir in dir.list()) {
        if (typeDir is Directory) {
          await for (final file in typeDir.list()) {
            if (file is File) {
              allFiles.add(file);
            }
          }
        }
      }

      // 按修改时间排序（最旧的在前）
      final filesWithTime = <MapEntry<File, DateTime>>[];
      for (final entity in allFiles) {
        if (entity is File) {
          try {
            final stat = await entity.stat();
            filesWithTime.add(MapEntry(entity, stat.modified));
          } catch (_) {
            // 忽略无法读取的文件
          }
        }
      }
      filesWithTime.sort((a, b) => a.value.compareTo(b.value));

      // 删除最旧的 20%
      final toDelete = (filesWithTime.length * 0.2).ceil();
      int deletedSize = 0;

      for (int i = 0; i < toDelete && i < filesWithTime.length; i++) {
        final file = filesWithTime[i].key;
        try {
          final fileSize = await file.length();
          await file.delete();
          deletedSize += fileSize;
        } catch (_) {
          // 忽略删除失败
        }
      }

      _diskCacheSize -= deletedSize;
      AppLogger.instance.debug(
        '[CACHE] L3 配额清理: 删除 $toDelete 个文件, 释放 ${_formatSize(deletedSize)}',
      );
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 磁盘配额清理失败: $e');
    }
  }

  /// 计算当前磁盘缓存大小
  Future<void> _calculateDiskCacheSize() async {
    if (_diskCacheDir == null) return;

    try {
      final dir = Directory(_diskCacheDir!);
      if (!await dir.exists()) return;

      int totalSize = 0;
      await for (final typeDir in dir.list()) {
        if (typeDir is Directory) {
          await for (final file in typeDir.list()) {
            if (file is File) {
              try {
                totalSize += await file.length();
              } catch (_) {
                // 忽略
              }
            }
          }
        }
      }
      _diskCacheSize = totalSize;
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 计算磁盘缓存大小失败: $e');
    }
  }

  /// 从缓存键解析缓存类型
  CacheType _parseCacheType(String cacheKey) {
    final typeName = cacheKey.split('_').first;
    return CacheType.values.firstWhere(
      (type) => type.name == typeName,
      orElse: () => CacheType.chapterContent,
    );
  }

  /// 获取磁盘缓存
  Future<CacheItem<T>?> _getDiskCache<T>(String key, CacheType type) async {
    try {
      final file = await _getCacheFile(key, type);
      if (!await file.exists()) {
        return null;
      }

      final content = await file.readAsString();
      final json = jsonDecode(content) as Map<String, dynamic>;
      return CacheItem.fromJson<T>(json);
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 读取磁盘缓存失败: $e');
      return null;
    }
  }

  /// 保存到磁盘
  Future<void> _saveToDisk(CacheItem<dynamic> cacheItem, CacheType type) async {
    try {
      final file = await _getCacheFile(cacheItem.key, type);
      final json = cacheItem.toJson();
      await file.writeAsString(jsonEncode(json));
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 保存到磁盘失败: $e');
    }
  }

  /// 从磁盘删除
  Future<void> _removeFromDisk(String key, CacheType type) async {
    try {
      final file = await _getCacheFile(key, type);
      if (await file.exists()) {
        final fileSize = await file.length();
        await file.delete();
        _diskCacheSize -= fileSize;
      }
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 从磁盘删除失败: $e');
    }
  }

  /// 清理磁盘缓存类型
  Future<void> _clearDiskCacheType(CacheType type) async {
    try {
      final typeDir = await _getCacheTypeDirectory(type);
      if (await typeDir.exists()) {
        // 先计算要删除的大小
        int sizeToDelete = 0;
        await for (final file in typeDir.list()) {
          if (file is File) {
            try {
              sizeToDelete += await file.length();
            } catch (_) {}
          }
        }

        await typeDir.delete(recursive: true);
        await typeDir.create(recursive: true);
        _diskCacheSize -= sizeToDelete;
      }
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 清理磁盘缓存类型失败: $e');
    }
  }

  /// 获取缓存文件
  Future<File> _getCacheFile(String key, CacheType type) async {
    final typeDir = await _getCacheTypeDirectory(type);
    return File(path.join(typeDir.path, '$key.cache'));
  }

  /// 获取缓存类型目录
  Future<Directory> _getCacheTypeDirectory(CacheType type) async {
    final cacheDir = await _getCacheDirectory();
    final typeDir = Directory(path.join(cacheDir.path, type.name));
    if (!await typeDir.exists()) {
      await typeDir.create(recursive: true);
    }
    return typeDir;
  }

  /// 获取缓存根目录
  Future<Directory> _getCacheDirectory() async {
    if (_diskCacheDir != null) {
      final dir = Directory(_diskCacheDir!);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }

    final appDir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory(path.join(appDir.path, 'cache'));
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    _diskCacheDir = cacheDir.path;
    return cacheDir;
  }

  /// 清理过期缓存
  Future<void> _cleanExpiredCache() async {
    try {
      // 清理 L2 过期项
      final keysToRemove = <String>[];
      for (final entry in _warmCache.entries) {
        if (entry.value.isExpired) {
          keysToRemove.add(entry.key);
        }
      }

      for (final key in keysToRemove) {
        final entry = _warmCache.remove(key);
        if (entry != null) {
          _warmCacheSize -= entry.size;
        }
        _hotCache.remove(key);

        final cacheType = _parseCacheType(key);
        await _removeFromDisk(key, cacheType);
      }

      if (keysToRemove.isNotEmpty) {
        AppLogger.instance.debug('[CACHE] 清理 ${keysToRemove.length} 个过期项');
      }
    } catch (e) {
      AppLogger.instance.debug('[CACHE ERROR] 清理过期缓存失败: $e');
    }
  }

  /// 格式化大小显示
  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

/// 缓存统计信息
class CacheStats {
  final int totalItems;
  final int totalSize;
  final int cacheHits;
  final int cacheMisses;
  final double hitRate;
  final int maxSize;

  /// L1 热层项数
  final int l1Items;

  /// L2 温层项数
  final int l2Items;

  /// L1 命中次数
  final int l1Hits;

  /// L2 命中次数
  final int l2Hits;

  /// L3 命中次数
  final int l3Hits;

  /// L2 温层大小
  final int warmCacheSize;

  /// L3 冷层大小
  final int diskCacheSize;

  const CacheStats({
    required this.totalItems,
    required this.totalSize,
    required this.cacheHits,
    required this.cacheMisses,
    required this.hitRate,
    required this.maxSize,
    this.l1Items = 0,
    this.l2Items = 0,
    this.l1Hits = 0,
    this.l2Hits = 0,
    this.l3Hits = 0,
    this.warmCacheSize = 0,
    this.diskCacheSize = 0,
  });

  String get formattedTotalSize => _formatSize(totalSize);
  String get formattedMaxSize => _formatSize(maxSize);
  String get formattedHitRate => '${(hitRate * 100).toStringAsFixed(1)}%';
  double get usagePercentage => maxSize > 0 ? totalSize / maxSize : 0.0;

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  @override
  String toString() {
    return 'CacheStats(L1: $l1Items项, L2: $l2Items项, '
        '命中率: $formattedHitRate, L1/L2/L3命中: $l1Hits/$l2Hits/$l3Hits, '
        '大小: $formattedTotalSize)';
  }
}
