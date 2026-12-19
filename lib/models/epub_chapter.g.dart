// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'epub_chapter.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

EpubChapterData _$EpubChapterDataFromJson(Map<String, dynamic> json) =>
    EpubChapterData(
      completeHref: json['complete_href'] as String,
      fragmentId: json['fragment_id'] as String?,
      startFragmentId: json['start_fragment_id'] as String?,
      endFragmentId: json['end_fragment_id'] as String?,
      nextUrl: json['next_url'] as String?,
      resourceHref: json['resource_href'] as String,
      htmlContent: json['html_content'] as String?,
      cssStyles: (json['css_styles'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
      imageResources: (json['image_resources'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
      fontResources: (json['font_resources'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
      isVolume: json['is_volume'] as bool? ?? false,
      level: (json['level'] as num?)?.toInt() ?? 0,
      rawTitle: json['raw_title'] as String?,
      estimatedLength: (json['estimated_length'] as num?)?.toInt(),
    );

Map<String, dynamic> _$EpubChapterDataToJson(EpubChapterData instance) =>
    <String, dynamic>{
      'complete_href': instance.completeHref,
      'fragment_id': instance.fragmentId,
      'start_fragment_id': instance.startFragmentId,
      'end_fragment_id': instance.endFragmentId,
      'next_url': instance.nextUrl,
      'resource_href': instance.resourceHref,
      'html_content': ?instance.htmlContent,
      'css_styles': instance.cssStyles,
      'image_resources': instance.imageResources,
      'font_resources': instance.fontResources,
      'is_volume': instance.isVolume,
      'level': instance.level,
      'raw_title': instance.rawTitle,
      'estimated_length': instance.estimatedLength,
    };
