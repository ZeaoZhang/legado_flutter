// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cache_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CacheSettings _$CacheSettingsFromJson(Map<String, dynamic> json) =>
    CacheSettings(
      preDownloadNum: (json['preDownloadNum'] as num?)?.toInt() ?? 10,
      bitmapCacheSize: (json['bitmapCacheSize'] as num?)?.toInt() ?? 50,
      imageRetainNum: (json['imageRetainNum'] as num?)?.toInt() ?? 0,
      mangaPreDownloadNum: (json['mangaPreDownloadNum'] as num?)?.toInt() ?? 10,
    );

Map<String, dynamic> _$CacheSettingsToJson(CacheSettings instance) =>
    <String, dynamic>{
      'preDownloadNum': instance.preDownloadNum,
      'bitmapCacheSize': instance.bitmapCacheSize,
      'imageRetainNum': instance.imageRetainNum,
      'mangaPreDownloadNum': instance.mangaPreDownloadNum,
    };
