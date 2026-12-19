/// 缓存策略配置
/// 用于配置章节内容和图片的缓存行为
class CachePolicy {
  /// 预加载窗口大小（当前章节前后各多少章）
  final int preloadWindowBefore;
  final int preloadWindowAfter;

  /// 最大缓存章节数
  final int maxCachedChapters;

  /// 图片缓存最大大小（MB）
  final int maxImageCacheSizeMB;

  /// 缓存过期时间（天）
  final int cacheExpirationDays;

  /// 是否启用预加载
  final bool enablePreload;

  /// 是否仅在 WiFi 下预加载
  final bool preloadOnWifiOnly;

  /// 是否缓存图片
  final bool cacheImages;

  /// 是否启用智能预加载（根据阅读速度动态调整）
  final bool enableSmartPreload;

  /// 阅读速度阈值（字/分钟），超过此值增加预加载窗口
  final int smartPreloadSpeedThreshold;

  const CachePolicy({
    this.preloadWindowBefore = 2,
    this.preloadWindowAfter = 5,
    this.maxCachedChapters = 50,
    this.maxImageCacheSizeMB = 200,
    this.cacheExpirationDays = 7,
    this.enablePreload = true,
    this.preloadOnWifiOnly = false,
    this.cacheImages = true,
    this.enableSmartPreload = true,
    this.smartPreloadSpeedThreshold = 500,
  });

  /// 默认策略
  static const CachePolicy defaultPolicy = CachePolicy();

  /// 省流量策略（最小预加载）
  static const CachePolicy dataSaver = CachePolicy(
    preloadWindowBefore: 1,
    preloadWindowAfter: 2,
    maxCachedChapters: 20,
    maxImageCacheSizeMB: 50,
    cacheExpirationDays: 3,
    preloadOnWifiOnly: true,
    enableSmartPreload: false,
  );

  /// 激进策略（最大预加载）
  static const CachePolicy aggressive = CachePolicy(
    preloadWindowBefore: 5,
    preloadWindowAfter: 10,
    maxCachedChapters: 100,
    maxImageCacheSizeMB: 500,
    cacheExpirationDays: 14,
    enableSmartPreload: true,
  );

  /// 离线阅读策略
  static const CachePolicy offline = CachePolicy(
    preloadWindowBefore: 10,
    preloadWindowAfter: 20,
    maxCachedChapters: 200,
    maxImageCacheSizeMB: 1000,
    cacheExpirationDays: 30,
    cacheImages: true,
    enableSmartPreload: false,
  );

  /// 计算实际预加载窗口（考虑智能预加载）
  int getActualPreloadAfter(double readingSpeed) {
    if (!enableSmartPreload) return preloadWindowAfter;

    if (readingSpeed > smartPreloadSpeedThreshold) {
      // 快速阅读，增加预加载窗口
      final multiplier = (readingSpeed / smartPreloadSpeedThreshold).clamp(
        1.0,
        2.0,
      );
      return (preloadWindowAfter * multiplier).round();
    }
    return preloadWindowAfter;
  }

  /// 获取预加载范围
  List<int> getPreloadRange(
    int currentIndex,
    int totalChapters, {
    double? readingSpeed,
  }) {
    final actualAfter = readingSpeed != null
        ? getActualPreloadAfter(readingSpeed)
        : preloadWindowAfter;

    final start = (currentIndex - preloadWindowBefore).clamp(
      0,
      totalChapters - 1,
    );
    final end = (currentIndex + actualAfter).clamp(0, totalChapters - 1);

    final range = <int>[];
    for (int i = start; i <= end; i++) {
      if (i != currentIndex) {
        range.add(i);
      }
    }
    return range;
  }

  /// 复制并修改
  CachePolicy copyWith({
    int? preloadWindowBefore,
    int? preloadWindowAfter,
    int? maxCachedChapters,
    int? maxImageCacheSizeMB,
    int? cacheExpirationDays,
    bool? enablePreload,
    bool? preloadOnWifiOnly,
    bool? cacheImages,
    bool? enableSmartPreload,
    int? smartPreloadSpeedThreshold,
  }) {
    return CachePolicy(
      preloadWindowBefore: preloadWindowBefore ?? this.preloadWindowBefore,
      preloadWindowAfter: preloadWindowAfter ?? this.preloadWindowAfter,
      maxCachedChapters: maxCachedChapters ?? this.maxCachedChapters,
      maxImageCacheSizeMB: maxImageCacheSizeMB ?? this.maxImageCacheSizeMB,
      cacheExpirationDays: cacheExpirationDays ?? this.cacheExpirationDays,
      enablePreload: enablePreload ?? this.enablePreload,
      preloadOnWifiOnly: preloadOnWifiOnly ?? this.preloadOnWifiOnly,
      cacheImages: cacheImages ?? this.cacheImages,
      enableSmartPreload: enableSmartPreload ?? this.enableSmartPreload,
      smartPreloadSpeedThreshold:
          smartPreloadSpeedThreshold ?? this.smartPreloadSpeedThreshold,
    );
  }

  /// 序列化为 JSON
  Map<String, dynamic> toJson() {
    return {
      'preloadWindowBefore': preloadWindowBefore,
      'preloadWindowAfter': preloadWindowAfter,
      'maxCachedChapters': maxCachedChapters,
      'maxImageCacheSizeMB': maxImageCacheSizeMB,
      'cacheExpirationDays': cacheExpirationDays,
      'enablePreload': enablePreload,
      'preloadOnWifiOnly': preloadOnWifiOnly,
      'cacheImages': cacheImages,
      'enableSmartPreload': enableSmartPreload,
      'smartPreloadSpeedThreshold': smartPreloadSpeedThreshold,
    };
  }

  /// 从 JSON 反序列化
  factory CachePolicy.fromJson(Map<String, dynamic> json) {
    return CachePolicy(
      preloadWindowBefore: json['preloadWindowBefore'] as int? ?? 2,
      preloadWindowAfter: json['preloadWindowAfter'] as int? ?? 5,
      maxCachedChapters: json['maxCachedChapters'] as int? ?? 50,
      maxImageCacheSizeMB: json['maxImageCacheSizeMB'] as int? ?? 200,
      cacheExpirationDays: json['cacheExpirationDays'] as int? ?? 7,
      enablePreload: json['enablePreload'] as bool? ?? true,
      preloadOnWifiOnly: json['preloadOnWifiOnly'] as bool? ?? false,
      cacheImages: json['cacheImages'] as bool? ?? true,
      enableSmartPreload: json['enableSmartPreload'] as bool? ?? true,
      smartPreloadSpeedThreshold:
          json['smartPreloadSpeedThreshold'] as int? ?? 500,
    );
  }

  @override
  String toString() {
    return 'CachePolicy(preload: $preloadWindowBefore/$preloadWindowAfter, '
        'maxChapters: $maxCachedChapters, maxImageMB: $maxImageCacheSizeMB)';
  }
}

/// 缓存类型枚举
enum CacheType {
  /// 章节内容缓存
  chapter,

  /// 图片缓存
  image,

  /// 书籍信息缓存
  bookInfo,
}

/// 缓存统计信息
class CacheStats {
  final int chapterCount;
  final int imageCount;
  final int totalSizeBytes;
  final DateTime? oldestCacheTime;
  final DateTime? newestCacheTime;

  const CacheStats({
    this.chapterCount = 0,
    this.imageCount = 0,
    this.totalSizeBytes = 0,
    this.oldestCacheTime,
    this.newestCacheTime,
  });

  /// 获取总大小（MB）
  double get totalSizeMB => totalSizeBytes / (1024 * 1024);

  /// 获取格式化的大小字符串
  String get formattedSize {
    if (totalSizeBytes < 1024) {
      return '$totalSizeBytes B';
    } else if (totalSizeBytes < 1024 * 1024) {
      return '${(totalSizeBytes / 1024).toStringAsFixed(1)} KB';
    } else if (totalSizeBytes < 1024 * 1024 * 1024) {
      return '${(totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else {
      return '${(totalSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
  }

  @override
  String toString() {
    return 'CacheStats(chapters: $chapterCount, images: $imageCount, size: $formattedSize)';
  }
}
