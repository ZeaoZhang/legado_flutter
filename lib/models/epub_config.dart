import 'package:json_annotation/json_annotation.dart';

part 'epub_config.g.dart';

/// EPUB阅读器配置模型
///
/// 提供EPUB特有的样式和渲染配置选项
@JsonSerializable()
class EpubConfig {
  // 是否保留原书样式
  @JsonKey(name: 'preserve_original_style')
  final bool preserveOriginalStyle;

  // 是否使用内置字体
  @JsonKey(name: 'use_embedded_fonts')
  final bool useEmbeddedFonts;

  // 是否显示图片
  @JsonKey(name: 'show_images')
  final bool showImages;

  // 图片最大宽度比例 (0.0-1.0)
  @JsonKey(name: 'image_max_width_ratio')
  final double imageMaxWidthRatio;

  // 是否懒加载图片
  @JsonKey(name: 'lazy_load_images')
  final bool lazyLoadImages;

  // 渲染引擎类型 (webview, native)
  @JsonKey(name: 'render_engine')
  final String renderEngine;

  // CSS样式优先级 (user, author, mixed)
  @JsonKey(name: 'css_priority')
  final String cssPriority;

  // 是否移除H标签
  @JsonKey(name: 'remove_h_tags')
  final bool removeHTags;

  // 是否移除Ruby注音
  @JsonKey(name: 'remove_ruby')
  final bool removeRuby;

  // 自定义CSS
  @JsonKey(name: 'custom_css')
  final String? customCss;

  // 内容缓存策略 (memory, disk, hybrid)
  @JsonKey(name: 'cache_strategy')
  final String cacheStrategy;

  // 预加载章节数
  @JsonKey(name: 'preload_chapters')
  final int preloadChapters;

  // 是否启用性能优化
  @JsonKey(name: 'performance_mode')
  final bool performanceMode;

  // 最大内存缓存大小 (MB)
  @JsonKey(name: 'max_memory_cache_mb')
  final int maxMemoryCacheMb;

  EpubConfig({
    this.preserveOriginalStyle = true,
    this.useEmbeddedFonts = false,
    this.showImages = true,
    this.imageMaxWidthRatio = 1.0,
    this.lazyLoadImages = true,
    this.renderEngine = 'native',
    this.cssPriority = 'mixed',
    this.removeHTags = false,
    this.removeRuby = false,
    this.customCss,
    this.cacheStrategy = 'hybrid',
    this.preloadChapters = 2,
    this.performanceMode = true,
    this.maxMemoryCacheMb = 100,
  });

  factory EpubConfig.fromJson(Map<String, dynamic> json) =>
      _$EpubConfigFromJson(json);

  Map<String, dynamic> toJson() => _$EpubConfigToJson(this);

  EpubConfig copyWith({
    bool? preserveOriginalStyle,
    bool? useEmbeddedFonts,
    bool? showImages,
    double? imageMaxWidthRatio,
    bool? lazyLoadImages,
    String? renderEngine,
    String? cssPriority,
    bool? removeHTags,
    bool? removeRuby,
    String? customCss,
    String? cacheStrategy,
    int? preloadChapters,
    bool? performanceMode,
    int? maxMemoryCacheMb,
  }) {
    return EpubConfig(
      preserveOriginalStyle:
          preserveOriginalStyle ?? this.preserveOriginalStyle,
      useEmbeddedFonts: useEmbeddedFonts ?? this.useEmbeddedFonts,
      showImages: showImages ?? this.showImages,
      imageMaxWidthRatio: imageMaxWidthRatio ?? this.imageMaxWidthRatio,
      lazyLoadImages: lazyLoadImages ?? this.lazyLoadImages,
      renderEngine: renderEngine ?? this.renderEngine,
      cssPriority: cssPriority ?? this.cssPriority,
      removeHTags: removeHTags ?? this.removeHTags,
      removeRuby: removeRuby ?? this.removeRuby,
      customCss: customCss ?? this.customCss,
      cacheStrategy: cacheStrategy ?? this.cacheStrategy,
      preloadChapters: preloadChapters ?? this.preloadChapters,
      performanceMode: performanceMode ?? this.performanceMode,
      maxMemoryCacheMb: maxMemoryCacheMb ?? this.maxMemoryCacheMb,
    );
  }

  /// 获取默认配置
  static EpubConfig get defaultConfig => EpubConfig();

  /// 获取高性能配置（适合大文件）
  static EpubConfig get performanceConfig => EpubConfig(
    preserveOriginalStyle: false,
    useEmbeddedFonts: false,
    lazyLoadImages: true,
    renderEngine: 'native',
    cacheStrategy: 'disk',
    preloadChapters: 1,
    performanceMode: true,
    maxMemoryCacheMb: 50,
  );

  /// 获取高质量配置（适合小文件）
  static EpubConfig get qualityConfig => EpubConfig(
    preserveOriginalStyle: true,
    useEmbeddedFonts: true,
    showImages: true,
    imageMaxWidthRatio: 1.0,
    lazyLoadImages: false,
    renderEngine: 'native',
    cacheStrategy: 'hybrid',
    preloadChapters: 3,
    performanceMode: false,
    maxMemoryCacheMb: 150,
  );
}

/// EPUB章节渲染配置
class EpubChapterRenderConfig {
  final String chapterHtml;
  final String? chapterCss;
  final Map<String, String> imageUrls;
  final List<String> embeddedFonts;
  final bool preserveStyle;

  EpubChapterRenderConfig({
    required this.chapterHtml,
    this.chapterCss,
    this.imageUrls = const {},
    this.embeddedFonts = const [],
    this.preserveStyle = true,
  });
}

/// EPUB样式合并策略
enum EpubStyleMergeStrategy {
  /// 仅用户样式
  userOnly,

  /// 仅原书样式
  authorOnly,

  /// 混合模式（用户样式优先）
  userPriority,

  /// 混合模式（原书样式优先）
  authorPriority,
}

extension EpubStyleMergeStrategyExtension on EpubStyleMergeStrategy {
  String get name {
    switch (this) {
      case EpubStyleMergeStrategy.userOnly:
        return '仅用户样式';
      case EpubStyleMergeStrategy.authorOnly:
        return '仅原书样式';
      case EpubStyleMergeStrategy.userPriority:
        return '混合（用户优先）';
      case EpubStyleMergeStrategy.authorPriority:
        return '混合（原书优先）';
    }
  }

  static EpubStyleMergeStrategy fromString(String value) {
    switch (value) {
      case 'user':
        return EpubStyleMergeStrategy.userOnly;
      case 'author':
        return EpubStyleMergeStrategy.authorOnly;
      case 'mixed':
      default:
        return EpubStyleMergeStrategy.userPriority;
    }
  }
}
