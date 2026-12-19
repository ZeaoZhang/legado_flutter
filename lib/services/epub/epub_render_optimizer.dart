import 'dart:typed_data';
import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:collection';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/epub_config.dart';
import 'package:legado_ios/services/cache/preload_service.dart'; // Import PreloadService

/// EPUB渲染优化器
///
/// 提供分页优化、缓存管理和性能优化功能
class EpubRenderOptimizer {
  final PreloadService?
  _preloadService; // Add PreloadService dependency (nullable)

  // 内存缓存（LRU）
  final LinkedHashMap<String, CachedChapter> _memoryCache = LinkedHashMap();

  // 最大缓存章节数
  int _maxCacheSize = 5;

  // 当前内存使用量（估算，单位：字节）
  int _currentMemoryUsage = 0;

  // 最大内存使用量（字节）
  int _maxMemoryUsage = 100 * 1024 * 1024; // 100MB

  EpubRenderOptimizer(
    this._preloadService,
  ); // Constructor injection (accepts nullable)

  /// 配置缓存大小
  void configure(EpubConfig config) {
    _maxCacheSize = config.preloadChapters + 2;
    _maxMemoryUsage = config.maxMemoryCacheMb * 1024 * 1024;
  }

  /// 缓存章节内容
  void cacheChapter(
    String chapterKey,
    String htmlContent, {
    Map<String, Uint8List>? images,
  }) {
    final contentSize = htmlContent.length * 2; // UTF-16估算
    final imagesSize =
        images?.values.fold<int>(0, (sum, img) => sum + img.length) ?? 0;
    final totalSize = contentSize + imagesSize;

    // 内存检查
    if (_currentMemoryUsage + totalSize > _maxMemoryUsage) {
      _evictOldest();
    }

    // 移除旧的缓存（如果存在）
    if (_memoryCache.containsKey(chapterKey)) {
      _currentMemoryUsage -= _memoryCache[chapterKey]!.size;
      _memoryCache.remove(chapterKey);
    }

    // 添加新缓存
    _memoryCache[chapterKey] = CachedChapter(
      htmlContent: htmlContent,
      images: images,
      size: totalSize,
      timestamp: DateTime.now(),
    );
    _currentMemoryUsage += totalSize;

    // 维护缓存大小
    while (_memoryCache.length > _maxCacheSize) {
      _evictOldest();
    }

    AppLogger.instance.debug(
      'EPUB缓存: 已缓存章节 $chapterKey, 大小: ${(totalSize / 1024).toStringAsFixed(2)}KB, '
      '总缓存: ${(_currentMemoryUsage / 1024 / 1024).toStringAsFixed(2)}MB',
    );

    // Preload images if configured
    // config.preloadImages is not directly available here, it should be passed or accessed via _preloadService.config
    // For now, assume PreloadService handles its own config
    final imageUrls = _extractImageUrls(htmlContent);
    if (imageUrls.isNotEmpty) {
      _preloadService?.preloadImages(imageUrls);
    }
  }

  /// 获取缓存的章节
  CachedChapter? getCachedChapter(String chapterKey) {
    if (!_memoryCache.containsKey(chapterKey)) {
      return null;
    }

    // 移到最后（LRU）
    final cached = _memoryCache.remove(chapterKey)!;
    _memoryCache[chapterKey] = cached;

    return cached;
  }

  /// 驱逐最旧的缓存
  void _evictOldest() {
    if (_memoryCache.isEmpty) return;

    final oldestKey = _memoryCache.keys.first;
    final oldest = _memoryCache.remove(oldestKey)!;
    _currentMemoryUsage -= oldest.size;

    AppLogger.instance.debug('EPUB缓存: 驱逐章节 $oldestKey');
  }

  /// 清除所有缓存
  void clearCache() {
    _memoryCache.clear();
    _currentMemoryUsage = 0;
    AppLogger.instance.debug('EPUB缓存: 已清空所有缓存');
  }

  /// 预加载章节
  Future<void> preloadChapters(
    List<BookChapter> chapters,
    int currentIndex,
    Future<String> Function(BookChapter) loadChapter,
  ) async {
    final preloadCount = _maxCacheSize ~/ 2;

    // 预加载前后章节
    final indicesToPreload = <int>{};

    // 当前章节前后各preloadCount章
    for (int i = -preloadCount; i <= preloadCount; i++) {
      final index = currentIndex + i;
      if (index >= 0 && index < chapters.length) {
        indicesToPreload.add(index);
      }
    }

    // 异步预加载
    for (final index in indicesToPreload) {
      final chapter = chapters[index];
      final chapterKey = _getChapterKey(chapter);

      if (!_memoryCache.containsKey(chapterKey)) {
        // 不等待，后台加载
        loadChapter(chapter)
            .then((content) {
              cacheChapter(chapterKey, content);
            })
            .catchError((e) {
              AppLogger.instance.debug('预加载章节 $index 失败: $e');
            });
      }
    }
  }

  /// 优化HTML内容（减少大小）
  String optimizeHtmlContent(String html, EpubConfig config) {
    var optimized = html;

    if (config.performanceMode) {
      // 移除注释
      optimized = optimized.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

      // 移除多余空白
      optimized = optimized.replaceAll(RegExp(r'\s+'), ' ');
      optimized = optimized.replaceAll(RegExp(r'>\s+<'), '><');

      // 移除空属性
      optimized = optimized.replaceAll(RegExp(r'\s+\w+=""'), '');
    }

    return optimized.trim();
  }

  /// 分析HTML复杂度（用于选择渲染策略）
  HtmlComplexity analyzeHtmlComplexity(String html) {
    final imageCount = RegExp(
      r'<img[^>]*>',
      caseSensitive: false,
    ).allMatches(html).length;
    final tableCount = RegExp(
      r'<table[^>]*>',
      caseSensitive: false,
    ).allMatches(html).length;
    final listCount = RegExp(
      r'<(ul|ol)[^>]*>',
      caseSensitive: false,
    ).allMatches(html).length;
    final elementCount = RegExp(
      r'<[^>]+>',
      caseSensitive: false,
    ).allMatches(html).length;

    return HtmlComplexity(
      imageCount: imageCount,
      tableCount: tableCount,
      listCount: listCount,
      totalElements: elementCount,
      contentLength: html.length,
    );
  }

  /// 判断是否应该使用WebView渲染
  bool shouldUseWebView(HtmlComplexity complexity) {
    // 复杂内容使用WebView
    return complexity.imageCount > 10 ||
        complexity.tableCount > 5 ||
        complexity.totalElements > 500;
  }

  /// 获取章节缓存键
  String _getChapterKey(BookChapter chapter) {
    return '${chapter.bookUrl}_${chapter.index}';
  }

  /// 获取缓存统计信息
  CacheStats getCacheStats() {
    return CacheStats(
      cachedChapterCount: _memoryCache.length,
      totalMemoryUsage: _currentMemoryUsage,
      maxMemoryUsage: _maxMemoryUsage,
      cacheHitRate: 0.0, // 缓存命中率统计功能已移除（非核心功能）
    );
  }

  /// 图片懒加载优化
  String applyLazyLoadingToImages(String html) {
    // 将src替换为data-src，添加loading="lazy"
    return html.replaceAllMapped(
      RegExp(r'<img\s+([^>]*?)src="([^\"]+)"([^>]*?)>', caseSensitive: false),
      (match) {
        final before = match.group(1) ?? '';
        final src = match.group(2) ?? '';
        final after = match.group(3) ?? '';
        return '<img ${before}data-src="$src" loading="lazy"$after>';
      },
    );
  }

  /// 提取HTML内容中的图片URL
  List<String> _extractImageUrls(String htmlContent) {
    final imageUrls = <String>[];
    final imgRegex = RegExp(
      r'<img[^>]+src="([^">]+)"' // img tags
      r'''|url\(['"]?([^'"]*?)['"]?\)''', // CSS background images
      caseSensitive: false,
    );
    imgRegex.allMatches(htmlContent).forEach((match) {
      String? url = match.group(1) ?? match.group(2);
      if (url != null && url.isNotEmpty) {
        // Basic URL validation (can be improved)
        if (url.startsWith('http') || url.startsWith('https')) {
          imageUrls.add(url);
        }
      }
    });
    return imageUrls;
  }

  /// 估算渲染时间
  Duration estimateRenderTime(HtmlComplexity complexity) {
    // 简单估算：基础时间 + 元素数量影响
    const baseMs = 50;
    final elementMs = complexity.totalElements * 0.1;
    final imageMs = complexity.imageCount * 10;

    return Duration(milliseconds: (baseMs + elementMs + imageMs).toInt());
  }
}

/// 缓存的章节数据
class CachedChapter {
  final String htmlContent;
  final Map<String, Uint8List>? images;
  final int size;
  final DateTime timestamp;

  CachedChapter({
    required this.htmlContent,
    this.images,
    required this.size,
    required this.timestamp,
  });
}

/// HTML复杂度分析结果
class HtmlComplexity {
  final int imageCount;
  final int tableCount;
  final int listCount;
  final int totalElements;
  final int contentLength;

  HtmlComplexity({
    required this.imageCount,
    required this.tableCount,
    required this.listCount,
    required this.totalElements,
    required this.contentLength,
  });

  /// 复杂度评分（0-100）
  int get complexityScore {
    var score = 0;
    score += (imageCount * 5).clamp(0, 30);
    score += (tableCount * 3).clamp(0, 20);
    score += (listCount * 2).clamp(0, 15);
    score += ((totalElements / 10).toInt()).clamp(0, 25);
    score += ((contentLength / 10000).toInt()).clamp(0, 10);
    return score.clamp(0, 100);
  }

  /// 是否为简单内容
  bool get isSimple => complexityScore < 30;

  /// 是否为中等复杂度
  bool get isMedium => complexityScore >= 30 && complexityScore < 60;

  /// 是否为复杂内容
  bool get isComplex => complexityScore >= 60;

  @override
  String toString() {
    return 'HtmlComplexity(images: $imageCount, tables: $tableCount, '
        'elements: $totalElements, score: $complexityScore)';
  }
}

/// 缓存统计信息
class CacheStats {
  final int cachedChapterCount;
  final int totalMemoryUsage;
  final int maxMemoryUsage;
  final double cacheHitRate;

  CacheStats({
    required this.cachedChapterCount,
    required this.totalMemoryUsage,
    required this.maxMemoryUsage,
    required this.cacheHitRate,
  });

  /// 内存使用率
  double get memoryUsageRatio => totalMemoryUsage / maxMemoryUsage;

  /// 格式化内存使用
  String get formattedMemoryUsage {
    final mb = totalMemoryUsage / 1024 / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  /// 格式化最大内存
  String get formattedMaxMemory {
    final mb = maxMemoryUsage / 1024 / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  @override
  String toString() {
    return 'CacheStats(chapters: $cachedChapterCount, '
        'memory: $formattedMemoryUsage / $formattedMaxMemory, '
        'hit rate: ${(cacheHitRate * 100).toStringAsFixed(1)}%)';
  }
}
