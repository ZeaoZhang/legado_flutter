import 'package:json_annotation/json_annotation.dart';

part 'preload_config.g.dart';

/// 预加载策略
enum PreloadStrategy {
  /// 顺序预加载：按章节顺序预加载下N章
  sequential,

  /// 智能预加载：基于阅读速度和模式智能预加载
  smart,

  /// 激进预加载：为快速阅读者更激进地预加载
  aggressive,
}

/// 预加载配置
/// 控制章节和图片的预加载行为
@JsonSerializable()
class PreloadConfig {
  /// 构造函数
  const PreloadConfig({
    this.enabled = true,
    this.chapterCount = 3,
    this.imageCount = 10,
    this.strategy = PreloadStrategy.sequential,
    this.wifiOnly = false,
    this.pauseOnLowBattery = true,
    this.lowBatteryThreshold = 20,
    this.memoryLimitMB = 100,
    this.preloadImages = true,
    this.maxConcurrentDownloads = 2,
    this.enableIdlePreload = true,
    this.idleDelaySeconds = 3,
  });

  /// 是否启用预加载
  final bool enabled;

  /// 预加载章节数量（向后）
  final int chapterCount;

  /// 预加载图片数量（每章）
  final int imageCount;

  /// 预加载策略
  final PreloadStrategy strategy;

  /// 仅在WiFi下预加载
  final bool wifiOnly;

  /// 低电量时暂停预加载
  final bool pauseOnLowBattery;

  /// 低电量阈值（百分比）
  final int lowBatteryThreshold;

  /// 内存限制（MB）
  final int memoryLimitMB;

  /// 是否预加载图片
  final bool preloadImages;

  /// 最大并发下载数
  final int maxConcurrentDownloads;

  /// 启用空闲时间预加载
  final bool enableIdlePreload;

  /// 空闲延迟时间（秒）
  final int idleDelaySeconds;

  /// 从 JSON 创建
  factory PreloadConfig.fromJson(Map<String, dynamic> json) =>
      _$PreloadConfigFromJson(json);

  /// 转换为 JSON
  Map<String, dynamic> toJson() => _$PreloadConfigToJson(this);

  /// 复制并修改
  PreloadConfig copyWith({
    bool? enabled,
    int? chapterCount,
    int? imageCount,
    PreloadStrategy? strategy,
    bool? wifiOnly,
    bool? pauseOnLowBattery,
    int? lowBatteryThreshold,
    int? memoryLimitMB,
    bool? preloadImages,
    int? maxConcurrentDownloads,
    bool? enableIdlePreload,
    int? idleDelaySeconds,
  }) {
    return PreloadConfig(
      enabled: enabled ?? this.enabled,
      chapterCount: chapterCount ?? this.chapterCount,
      imageCount: imageCount ?? this.imageCount,
      strategy: strategy ?? this.strategy,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      pauseOnLowBattery: pauseOnLowBattery ?? this.pauseOnLowBattery,
      lowBatteryThreshold: lowBatteryThreshold ?? this.lowBatteryThreshold,
      memoryLimitMB: memoryLimitMB ?? this.memoryLimitMB,
      preloadImages: preloadImages ?? this.preloadImages,
      maxConcurrentDownloads:
          maxConcurrentDownloads ?? this.maxConcurrentDownloads,
      enableIdlePreload: enableIdlePreload ?? this.enableIdlePreload,
      idleDelaySeconds: idleDelaySeconds ?? this.idleDelaySeconds,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is PreloadConfig &&
        other.enabled == enabled &&
        other.chapterCount == chapterCount &&
        other.imageCount == imageCount &&
        other.strategy == strategy &&
        other.wifiOnly == wifiOnly &&
        other.pauseOnLowBattery == pauseOnLowBattery &&
        other.lowBatteryThreshold == lowBatteryThreshold &&
        other.memoryLimitMB == memoryLimitMB &&
        other.preloadImages == preloadImages &&
        other.maxConcurrentDownloads == maxConcurrentDownloads &&
        other.enableIdlePreload == enableIdlePreload &&
        other.idleDelaySeconds == idleDelaySeconds;
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    chapterCount,
    imageCount,
    strategy,
    wifiOnly,
    pauseOnLowBattery,
    lowBatteryThreshold,
    memoryLimitMB,
    preloadImages,
    maxConcurrentDownloads,
    enableIdlePreload,
    idleDelaySeconds,
  );

  @override
  String toString() {
    return 'PreloadConfig('
        'enabled: $enabled, '
        'chapterCount: $chapterCount, '
        'imageCount: $imageCount, '
        'strategy: $strategy, '
        'wifiOnly: $wifiOnly, '
        'pauseOnLowBattery: $pauseOnLowBattery, '
        'lowBatteryThreshold: $lowBatteryThreshold, '
        'memoryLimitMB: $memoryLimitMB, '
        'preloadImages: $preloadImages, '
        'maxConcurrentDownloads: $maxConcurrentDownloads, '
        'enableIdlePreload: $enableIdlePreload, '
        'idleDelaySeconds: $idleDelaySeconds'
        ')';
  }
}
