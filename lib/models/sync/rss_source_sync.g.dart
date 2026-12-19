// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rss_source_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RssSourceSync _$RssSourceSyncFromJson(Map<String, dynamic> json) =>
    RssSourceSync(
      syncVersion: (json['sync_version'] as num?)?.toInt() ?? 1,
      syncTime: (json['sync_time'] as num).toInt(),
      deviceId: json['device_id'] as String?,
      deviceName: json['device_name'] as String?,
      rssSources: (json['rss_sources'] as List<dynamic>)
          .map((e) => RssSource.fromJson(e as Map<String, dynamic>))
          .toList(),
      totalCount: (json['total_count'] as num).toInt(),
      enabledCount: (json['enabled_count'] as num).toInt(),
    );

Map<String, dynamic> _$RssSourceSyncToJson(RssSourceSync instance) =>
    <String, dynamic>{
      'sync_version': instance.syncVersion,
      'sync_time': instance.syncTime,
      'device_id': instance.deviceId,
      'device_name': instance.deviceName,
      'rss_sources': instance.rssSources.map((e) => e.toJson()).toList(),
      'total_count': instance.totalCount,
      'enabled_count': instance.enabledCount,
    };

RssSourceSyncConflict _$RssSourceSyncConflictFromJson(
  Map<String, dynamic> json,
) => RssSourceSyncConflict(
  sourceUrl: json['source_url'] as String,
  localSource: json['local_source'] == null
      ? null
      : RssSource.fromJson(json['local_source'] as Map<String, dynamic>),
  remoteSource: json['remote_source'] == null
      ? null
      : RssSource.fromJson(json['remote_source'] as Map<String, dynamic>),
  conflictType: $enumDecode(_$RssConflictTypeEnumMap, json['conflict_type']),
  resolution: $enumDecodeNullable(
    _$RssConflictResolutionEnumMap,
    json['resolution'],
  ),
);

Map<String, dynamic> _$RssSourceSyncConflictToJson(
  RssSourceSyncConflict instance,
) => <String, dynamic>{
  'source_url': instance.sourceUrl,
  'local_source': instance.localSource?.toJson(),
  'remote_source': instance.remoteSource?.toJson(),
  'conflict_type': _$RssConflictTypeEnumMap[instance.conflictType]!,
  'resolution': _$RssConflictResolutionEnumMap[instance.resolution],
};

const _$RssConflictTypeEnumMap = {
  RssConflictType.bothModified: 'both_modified',
  RssConflictType.localOnly: 'local_only',
  RssConflictType.remoteOnly: 'remote_only',
  RssConflictType.versionMismatch: 'version_mismatch',
};

const _$RssConflictResolutionEnumMap = {
  RssConflictResolution.useLocal: 'use_local',
  RssConflictResolution.useRemote: 'use_remote',
  RssConflictResolution.useNewer: 'use_newer',
  RssConflictResolution.skip: 'skip',
};
