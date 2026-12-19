// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_metadata.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SyncMetadata _$SyncMetadataFromJson(Map<String, dynamic> json) => SyncMetadata(
  remotePath: json['remotePath'] as String,
  localPath: json['localPath'] as String?,
  fileHash: json['fileHash'] as String,
  fileSize: (json['fileSize'] as num).toInt(),
  lastModified: DateTime.parse(json['lastModified'] as String),
  lastSynced: json['lastSynced'] == null
      ? null
      : DateTime.parse(json['lastSynced'] as String),
  remoteModified: json['remoteModified'] == null
      ? null
      : DateTime.parse(json['remoteModified'] as String),
  status:
      $enumDecodeNullable(_$SyncStatusEnumMap, json['status']) ??
      SyncStatus.pending,
  error: json['error'] as String?,
  retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
  metadata: json['metadata'] as Map<String, dynamic>?,
);

Map<String, dynamic> _$SyncMetadataToJson(SyncMetadata instance) =>
    <String, dynamic>{
      'remotePath': instance.remotePath,
      'localPath': instance.localPath,
      'fileHash': instance.fileHash,
      'fileSize': instance.fileSize,
      'lastModified': instance.lastModified.toIso8601String(),
      'lastSynced': instance.lastSynced?.toIso8601String(),
      'remoteModified': instance.remoteModified?.toIso8601String(),
      'status': _$SyncStatusEnumMap[instance.status]!,
      'error': instance.error,
      'retryCount': instance.retryCount,
      'metadata': instance.metadata,
    };

const _$SyncStatusEnumMap = {
  SyncStatus.pending: 'pending',
  SyncStatus.syncing: 'syncing',
  SyncStatus.synced: 'synced',
  SyncStatus.failed: 'failed',
  SyncStatus.conflict: 'conflict',
  SyncStatus.skipped: 'skipped',
};
