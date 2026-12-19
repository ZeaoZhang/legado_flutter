// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'book_source_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookSourceSync _$BookSourceSyncFromJson(Map<String, dynamic> json) =>
    BookSourceSync(
      syncVersion: (json['sync_version'] as num?)?.toInt() ?? 1,
      syncTime: (json['sync_time'] as num).toInt(),
      deviceId: json['device_id'] as String?,
      deviceName: json['device_name'] as String?,
      bookSources: (json['book_sources'] as List<dynamic>)
          .map((e) => BookSource.fromJson(e as Map<String, dynamic>))
          .toList(),
      totalCount: (json['total_count'] as num).toInt(),
      enabledCount: (json['enabled_count'] as num).toInt(),
    );

Map<String, dynamic> _$BookSourceSyncToJson(BookSourceSync instance) =>
    <String, dynamic>{
      'sync_version': instance.syncVersion,
      'sync_time': instance.syncTime,
      'device_id': instance.deviceId,
      'device_name': instance.deviceName,
      'book_sources': instance.bookSources.map((e) => e.toJson()).toList(),
      'total_count': instance.totalCount,
      'enabled_count': instance.enabledCount,
    };

BookSourceSyncConflict _$BookSourceSyncConflictFromJson(
  Map<String, dynamic> json,
) => BookSourceSyncConflict(
  sourceUrl: json['source_url'] as String,
  localSource: json['local_source'] == null
      ? null
      : BookSource.fromJson(json['local_source'] as Map<String, dynamic>),
  remoteSource: json['remote_source'] == null
      ? null
      : BookSource.fromJson(json['remote_source'] as Map<String, dynamic>),
  conflictType: $enumDecode(_$SourceConflictTypeEnumMap, json['conflict_type']),
  resolution: $enumDecodeNullable(
    _$SourceConflictResolutionEnumMap,
    json['resolution'],
  ),
);

Map<String, dynamic> _$BookSourceSyncConflictToJson(
  BookSourceSyncConflict instance,
) => <String, dynamic>{
  'source_url': instance.sourceUrl,
  'local_source': instance.localSource?.toJson(),
  'remote_source': instance.remoteSource?.toJson(),
  'conflict_type': _$SourceConflictTypeEnumMap[instance.conflictType]!,
  'resolution': _$SourceConflictResolutionEnumMap[instance.resolution],
};

const _$SourceConflictTypeEnumMap = {
  SourceConflictType.bothModified: 'both_modified',
  SourceConflictType.localOnly: 'local_only',
  SourceConflictType.remoteOnly: 'remote_only',
  SourceConflictType.versionMismatch: 'version_mismatch',
};

const _$SourceConflictResolutionEnumMap = {
  SourceConflictResolution.useLocal: 'use_local',
  SourceConflictResolution.useRemote: 'use_remote',
  SourceConflictResolution.useNewer: 'use_newer',
  SourceConflictResolution.skip: 'skip',
};
