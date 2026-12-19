import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/models/cache_policy.dart';

/// 图片缓存服务
/// 负责管理书籍封面和章节内图片的缓存
class ImageCacheService {
  static const String _cacheSubDir = 'image_cache';

  Directory? _cacheDir;
  bool _initialized = false;

  /// 初始化缓存服务
  Future<void> initialize() async {
    if (_initialized) return;

    final appDir = await getApplicationDocumentsDirectory();
    _cacheDir = Directory('${appDir.path}/cache/$_cacheSubDir');

    if (!await _cacheDir!.exists()) {
      await _cacheDir!.create(recursive: true);
    }

    _initialized = true;
  }

  /// 确保已初始化
  Future<Directory> _ensureInitialized() async {
    if (!_initialized) {
      await initialize();
    }
    return _cacheDir!;
  }

  /// 生成缓存键
  String _generateCacheKey(String url) {
    final bytes = utf8.encode(url);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  /// 获取图片缓存路径
  Future<String> _getCachePath(String url) async {
    final dir = await _ensureInitialized();
    final key = _generateCacheKey(url);
    // 从URL提取扩展名
    final ext = _getExtensionFromUrl(url);
    return '${dir.path}/$key$ext';
  }

  /// 从URL提取扩展名
  String _getExtensionFromUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final path = uri.path.toLowerCase();
      if (path.endsWith('.jpg') || path.endsWith('.jpeg')) return '.jpg';
      if (path.endsWith('.png')) return '.png';
      if (path.endsWith('.gif')) return '.gif';
      if (path.endsWith('.webp')) return '.webp';
    } catch (_) {}
    return '.jpg'; // 默认扩展名
  }

  /// 检查图片是否已缓存
  Future<bool> isCached(String url) async {
    final path = await _getCachePath(url);
    return File(path).exists();
  }

  /// 获取缓存的图片路径
  Future<String?> getCachedImagePath(String url) async {
    final path = await _getCachePath(url);
    final file = File(path);
    if (await file.exists()) {
      return path;
    }
    return null;
  }

  /// 获取缓存的图片数据
  Future<Uint8List?> getCachedImage(String url) async {
    final path = await _getCachePath(url);
    final file = File(path);
    if (await file.exists()) {
      return file.readAsBytes();
    }
    return null;
  }

  /// 缓存图片数据
  Future<bool> cacheImage(String url, Uint8List data) async {
    try {
      final path = await _getCachePath(url);
      final file = File(path);
      await file.writeAsBytes(data);
      return true;
    } catch (e) {
      AppLogger.instance.debug('[ImageCacheService] 缓存图片失败: $url, $e');
      return false;
    }
  }

  /// 删除单个图片缓存
  Future<bool> removeCache(String url) async {
    try {
      final path = await _getCachePath(url);
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
      return true;
    } catch (e) {
      AppLogger.instance.debug('[ImageCacheService] 删除图片缓存失败: $url, $e');
      return false;
    }
  }

  /// 清除所有图片缓存
  Future<int> clearAllCache() async {
    try {
      final dir = await _ensureInitialized();
      if (!await dir.exists()) {
        return 0;
      }

      final files = await dir.list().toList();
      int count = 0;
      for (final file in files) {
        if (file is File) {
          await file.delete();
          count++;
        }
      }
      return count;
    } catch (e) {
      AppLogger.instance.debug('[ImageCacheService] 清除所有缓存失败: $e');
      return 0;
    }
  }

  /// 获取缓存统计
  Future<CacheStats> getCacheStats() async {
    try {
      final dir = await _ensureInitialized();
      if (!await dir.exists()) {
        return const CacheStats();
      }

      int imageCount = 0;
      int totalSize = 0;
      DateTime? oldest;
      DateTime? newest;

      final files = await dir.list().toList();
      for (final file in files) {
        if (file is File) {
          final stat = await file.stat();
          imageCount++;
          totalSize += stat.size;

          if (oldest == null || stat.modified.isBefore(oldest)) {
            oldest = stat.modified;
          }
          if (newest == null || stat.modified.isAfter(newest)) {
            newest = stat.modified;
          }
        }
      }

      return CacheStats(
        imageCount: imageCount,
        totalSizeBytes: totalSize,
        oldestCacheTime: oldest,
        newestCacheTime: newest,
      );
    } catch (e) {
      AppLogger.instance.debug('[ImageCacheService] 获取缓存统计失败: $e');
      return const CacheStats();
    }
  }

  /// 执行 LRU 清理
  ///
  /// 当缓存大小超过限制时��删除最旧的缓存
  Future<int> performLRUCleanup({
    CachePolicy policy = const CachePolicy(),
  }) async {
    try {
      final dir = await _ensureInitialized();
      if (!await dir.exists()) {
        return 0;
      }

      final maxSizeBytes = policy.maxImageCacheSizeMB * 1024 * 1024;

      // 收集文件信息
      final fileStats = <File, FileStat>{};
      int totalSize = 0;

      final files = await dir.list().toList();
      for (final file in files) {
        if (file is File) {
          final stat = await file.stat();
          fileStats[file] = stat;
          totalSize += stat.size;
        }
      }

      // 如果未超过限制，不需要清理
      if (totalSize <= maxSizeBytes) {
        return 0;
      }

      // 按修改时间排序（旧的在前）
      final sortedFiles = fileStats.entries.toList()
        ..sort((a, b) => a.value.modified.compareTo(b.value.modified));

      int removedCount = 0;
      int currentSize = totalSize;

      // 删除最旧的文件直到低于限制
      for (final entry in sortedFiles) {
        if (currentSize <= maxSizeBytes) {
          break;
        }

        await entry.key.delete();
        currentSize -= entry.value.size;
        removedCount++;
      }

      return removedCount;
    } catch (e) {
      AppLogger.instance.debug('[ImageCacheService] LRU清理失败: $e');
      return 0;
    }
  }

  /// 清理过期缓存
  Future<int> cleanExpiredCache({
    CachePolicy policy = const CachePolicy(),
  }) async {
    try {
      final dir = await _ensureInitialized();
      if (!await dir.exists()) {
        return 0;
      }

      final expirationDate = DateTime.now().subtract(
        Duration(days: policy.cacheExpirationDays),
      );

      int cleanedCount = 0;
      final files = await dir.list().toList();

      for (final file in files) {
        if (file is File) {
          final stat = await file.stat();
          if (stat.modified.isBefore(expirationDate)) {
            await file.delete();
            cleanedCount++;
          }
        }
      }

      return cleanedCount;
    } catch (e) {
      AppLogger.instance.debug('[ImageCacheService] 清理过期缓存失败: $e');
      return 0;
    }
  }
}
