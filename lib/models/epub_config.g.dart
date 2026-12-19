// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'epub_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EpubConfig _$EpubConfigFromJson(Map<String, dynamic> json) => EpubConfig(
  preserveOriginalStyle: json['preserve_original_style'] as bool? ?? true,
  useEmbeddedFonts: json['use_embedded_fonts'] as bool? ?? false,
  showImages: json['show_images'] as bool? ?? true,
  imageMaxWidthRatio:
      (json['image_max_width_ratio'] as num?)?.toDouble() ?? 1.0,
  lazyLoadImages: json['lazy_load_images'] as bool? ?? true,
  renderEngine: json['render_engine'] as String? ?? 'native',
  cssPriority: json['css_priority'] as String? ?? 'mixed',
  removeHTags: json['remove_h_tags'] as bool? ?? false,
  removeRuby: json['remove_ruby'] as bool? ?? false,
  customCss: json['custom_css'] as String?,
  cacheStrategy: json['cache_strategy'] as String? ?? 'hybrid',
  preloadChapters: (json['preload_chapters'] as num?)?.toInt() ?? 2,
  performanceMode: json['performance_mode'] as bool? ?? true,
  maxMemoryCacheMb: (json['max_memory_cache_mb'] as num?)?.toInt() ?? 100,
);

Map<String, dynamic> _$EpubConfigToJson(EpubConfig instance) =>
    <String, dynamic>{
      'preserve_original_style': instance.preserveOriginalStyle,
      'use_embedded_fonts': instance.useEmbeddedFonts,
      'show_images': instance.showImages,
      'image_max_width_ratio': instance.imageMaxWidthRatio,
      'lazy_load_images': instance.lazyLoadImages,
      'render_engine': instance.renderEngine,
      'css_priority': instance.cssPriority,
      'remove_h_tags': instance.removeHTags,
      'remove_ruby': instance.removeRuby,
      'custom_css': instance.customCss,
      'cache_strategy': instance.cacheStrategy,
      'preload_chapters': instance.preloadChapters,
      'performance_mode': instance.performanceMode,
      'max_memory_cache_mb': instance.maxMemoryCacheMb,
    };
