import 'package:json_annotation/json_annotation.dart';

part 'epub_chapter.g.dart';

/// EPUB章节扩展数据模型
///
/// 存储EPUB特有的章节元数据和资源信息
@JsonSerializable()
class EpubChapterData {
  // 章节完整href (包含fragment)
  @JsonKey(name: 'complete_href')
  final String completeHref;

  // Fragment ID (锚点)
  @JsonKey(name: 'fragment_id')
  final String? fragmentId;

  // 起始Fragment ID
  @JsonKey(name: 'start_fragment_id')
  final String? startFragmentId;

  // 结束Fragment ID
  @JsonKey(name: 'end_fragment_id')
  final String? endFragmentId;

  // 下一章节URL (用于内容截取)
  @JsonKey(name: 'next_url')
  final String? nextUrl;

  // 资源href (去除fragment)
  @JsonKey(name: 'resource_href')
  final String resourceHref;

  // HTML内容 (缓存)
  @JsonKey(name: 'html_content', includeIfNull: false)
  final String? htmlContent;

  // CSS样式 (内联或引用)
  @JsonKey(name: 'css_styles')
  final List<String>? cssStyles;

  // 图片资源列表
  @JsonKey(name: 'image_resources')
  final List<String>? imageResources;

  // 字体资源列表
  @JsonKey(name: 'font_resources')
  final List<String>? fontResources;

  // 是否为卷标题
  @JsonKey(name: 'is_volume')
  final bool isVolume;

  // 嵌套层级
  @JsonKey(name: 'level')
  final int level;

  // 原始标题（未处理）
  @JsonKey(name: 'raw_title')
  final String? rawTitle;

  // 内容长度估算
  @JsonKey(name: 'estimated_length')
  final int? estimatedLength;

  EpubChapterData({
    required this.completeHref,
    this.fragmentId,
    this.startFragmentId,
    this.endFragmentId,
    this.nextUrl,
    required this.resourceHref,
    this.htmlContent,
    this.cssStyles,
    this.imageResources,
    this.fontResources,
    this.isVolume = false,
    this.level = 0,
    this.rawTitle,
    this.estimatedLength,
  });

  factory EpubChapterData.fromJson(Map<String, dynamic> json) =>
      _$EpubChapterDataFromJson(json);

  Map<String, dynamic> toJson() => _$EpubChapterDataToJson(this);

  EpubChapterData copyWith({
    String? completeHref,
    String? fragmentId,
    String? startFragmentId,
    String? endFragmentId,
    String? nextUrl,
    String? resourceHref,
    String? htmlContent,
    List<String>? cssStyles,
    List<String>? imageResources,
    List<String>? fontResources,
    bool? isVolume,
    int? level,
    String? rawTitle,
    int? estimatedLength,
  }) {
    return EpubChapterData(
      completeHref: completeHref ?? this.completeHref,
      fragmentId: fragmentId ?? this.fragmentId,
      startFragmentId: startFragmentId ?? this.startFragmentId,
      endFragmentId: endFragmentId ?? this.endFragmentId,
      nextUrl: nextUrl ?? this.nextUrl,
      resourceHref: resourceHref ?? this.resourceHref,
      htmlContent: htmlContent ?? this.htmlContent,
      cssStyles: cssStyles ?? this.cssStyles,
      imageResources: imageResources ?? this.imageResources,
      fontResources: fontResources ?? this.fontResources,
      isVolume: isVolume ?? this.isVolume,
      level: level ?? this.level,
      rawTitle: rawTitle ?? this.rawTitle,
      estimatedLength: estimatedLength ?? this.estimatedLength,
    );
  }

  /// 判断是否包含HTML内容缓存
  bool get hasHtmlCache => htmlContent != null && htmlContent!.isNotEmpty;

  /// 判断是否有图片资源
  bool get hasImages => imageResources != null && imageResources!.isNotEmpty;

  /// 判断是否有字体资源
  bool get hasFonts => fontResources != null && fontResources!.isNotEmpty;

  /// 判断是否有CSS样式
  bool get hasStyles => cssStyles != null && cssStyles!.isNotEmpty;
}

/// EPUB资源类型
enum EpubResourceType { html, css, image, font, audio, video, other }

/// EPUB资源信息
class EpubResource {
  final String href;
  final String mediaType;
  final EpubResourceType type;
  final List<int>? data;
  final String? base64Data;

  EpubResource({
    required this.href,
    required this.mediaType,
    required this.type,
    this.data,
    this.base64Data,
  });

  /// 从MIME类型判断资源类型
  static EpubResourceType getTypeFromMime(String mediaType) {
    if (mediaType.contains('html') || mediaType.contains('xhtml')) {
      return EpubResourceType.html;
    } else if (mediaType.contains('css')) {
      return EpubResourceType.css;
    } else if (mediaType.startsWith('image/')) {
      return EpubResourceType.image;
    } else if (mediaType.contains('font') ||
        mediaType.contains('ttf') ||
        mediaType.contains('otf') ||
        mediaType.contains('woff')) {
      return EpubResourceType.font;
    } else if (mediaType.startsWith('audio/')) {
      return EpubResourceType.audio;
    } else if (mediaType.startsWith('video/')) {
      return EpubResourceType.video;
    }
    return EpubResourceType.other;
  }

  /// 判断是否为图片
  bool get isImage => type == EpubResourceType.image;

  /// 判断是否为字体
  bool get isFont => type == EpubResourceType.font;

  /// 判断是否为HTML
  bool get isHtml => type == EpubResourceType.html;

  /// 判断是否为CSS
  bool get isCss => type == EpubResourceType.css;
}

/// EPUB内嵌字体信息
class EpubEmbeddedFont {
  final String fontFamily;
  final String href;
  final String format; // ttf, otf, woff, woff2
  final List<int> data;

  EpubEmbeddedFont({
    required this.fontFamily,
    required this.href,
    required this.format,
    required this.data,
  });

  /// 获取字体格式（从href推断）
  static String inferFormat(String href) {
    final extension = href.split('.').last.toLowerCase();
    switch (extension) {
      case 'ttf':
        return 'truetype';
      case 'otf':
        return 'opentype';
      case 'woff':
        return 'woff';
      case 'woff2':
        return 'woff2';
      default:
        return 'truetype';
    }
  }
}
