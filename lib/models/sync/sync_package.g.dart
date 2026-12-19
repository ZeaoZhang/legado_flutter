// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_package.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SyncPackage _$SyncPackageFromJson(Map<String, dynamic> json) => SyncPackage(
  version: json['version'] as String,
  createdAt: (json['created_at'] as num).toInt(),
  deviceId: json['device_id'] as String,
  readingProgress: (json['reading_progress'] as List<dynamic>?)
      ?.map((e) => ReadingProgressSync.fromJson(e as Map<String, dynamic>))
      .toList(),
  bookmarks: (json['bookmarks'] as List<dynamic>?)
      ?.map((e) => BookmarkSync.fromJson(e as Map<String, dynamic>))
      .toList(),
  config: json['config'] == null
      ? null
      : ConfigSync.fromJson(json['config'] as Map<String, dynamic>),
  metadata: json['metadata'] as Map<String, dynamic>?,
);

Map<String, dynamic> _$SyncPackageToJson(
  SyncPackage instance,
) => <String, dynamic>{
  'version': instance.version,
  'created_at': instance.createdAt,
  'device_id': instance.deviceId,
  'reading_progress': instance.readingProgress?.map((e) => e.toJson()).toList(),
  'bookmarks': instance.bookmarks?.map((e) => e.toJson()).toList(),
  'config': instance.config?.toJson(),
  'metadata': instance.metadata,
};
