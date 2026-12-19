// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'explore_kind.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ExploreKind _$ExploreKindFromJson(Map<String, dynamic> json) => ExploreKind(
  title: json['title'] as String,
  url: json['url'] as String,
  style: (json['style'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$ExploreKindToJson(ExploreKind instance) =>
    <String, dynamic>{
      'title': instance.title,
      'url': instance.url,
      'style': instance.style,
    };
