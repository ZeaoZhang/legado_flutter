import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

/// 全局图片缓存管理器
///
/// 提供统一的图片缓存配置和管理，优化内存缓存策略
class ImageCacheManager {
  ImageCacheManager._();

  static final ImageCacheManager _instance = ImageCacheManager._();
  static ImageCacheManager get instance => _instance;

  /// 初始化图片缓存配置
  ///
  /// 应在应用启动时调用，优化 Flutter 内存中的图片缓存
  /// - 最大缓存对象数：1000张图片
  /// - 最大缓存大小：100MB
  void initialize() {
    // 配置 Flutter 内存图片缓存
    final imageCache = PaintingBinding.instance.imageCache;

    imageCache.maximumSize = 1000; // 最多缓存1000张图片
    imageCache.maximumSizeBytes = 100 * 1024 * 1024; // 100MB
  }

  /// 清除所有图片缓存
  Future<void> clearAllCache() async {
    // 清除内存缓存
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();

    // 清除 CachedNetworkImage 的磁盘缓存
    await CachedNetworkImage.evictFromCache('');
  }

  /// 获取缓存统计信息
  Map<String, dynamic> getCacheStats() {
    final imageCache = PaintingBinding.instance.imageCache;

    return {
      'memoryCurrentSize': imageCache.currentSize,
      'memoryMaximumSize': imageCache.maximumSize,
      'memoryCurrentSizeBytes': imageCache.currentSizeBytes,
      'memoryMaximumSizeBytes': imageCache.maximumSizeBytes,
      'liveImageCount': imageCache.liveImageCount,
      'pendingImageCount': imageCache.pendingImageCount,
    };
  }

  /// 预缓存图片列表
  ///
  /// [context] BuildContext
  /// [imageUrls] 图片URL列表
  Future<void> precacheImages(
    BuildContext context,
    List<String> imageUrls,
  ) async {
    for (final url in imageUrls) {
      if (url.isEmpty) continue;

      try {
        await precacheImage(CachedNetworkImageProvider(url), context);
      } catch (e) {
        // 忽略预缓存错误，不影响主流程
        debugPrint('[ImageCacheManager] 预缓存失败: $url, $e');
      }
    }
  }

  /// 清除单个图片的缓存
  Future<void> evictImage(String url) async {
    if (url.isEmpty) return;

    try {
      await CachedNetworkImage.evictFromCache(url);
    } catch (e) {
      debugPrint('[ImageCacheManager] 清除缓存失败: $url, $e');
    }
  }
}
