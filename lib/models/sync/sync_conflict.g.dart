// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_conflict.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SyncConflict _$SyncConflictFromJson(Map<String, dynamic> json) => SyncConflict(
  id: json['id'] as String,
  remotePath: json['remotePath'] as String,
  localPath: json['localPath'] as String?,
  type: $enumDecode(_$ConflictTypeEnumMap, json['type']),
  localHash: json['localHash'] as String?,
  remoteHash: json['remoteHash'] as String?,
  localModified: json['localModified'] == null
      ? null
      : DateTime.parse(json['localModified'] as String),
  remoteModified: json['remoteModified'] == null
      ? null
      : DateTime.parse(json['remoteModified'] as String),
  localSize: (json['localSize'] as num?)?.toInt(),
  remoteSize: (json['remoteSize'] as num?)?.toInt(),
  detectedAt: DateTime.parse(json['detectedAt'] as String),
  resolution: $enumDecodeNullable(
    _$ConflictResolutionEnumMap,
    json['resolution'],
  ),
  resolvedAt: json['resolvedAt'] == null
      ? null
      : DateTime.parse(json['resolvedAt'] as String),
  metadata: json['metadata'] as Map<String, dynamic>?,
);

Map<String, dynamic> _$SyncConflictToJson(SyncConflict instance) =>
    <String, dynamic>{
      'id': instance.id,
      'remotePath': instance.remotePath,
      'localPath': instance.localPath,
      'type': _$ConflictTypeEnumMap[instance.type]!,
      'localHash': instance.localHash,
      'remoteHash': instance.remoteHash,
      'localModified': instance.localModified?.toIso8601String(),
      'remoteModified': instance.remoteModified?.toIso8601String(),
      'localSize': instance.localSize,
      'remoteSize': instance.remoteSize,
      'detectedAt': instance.detectedAt.toIso8601String(),
      'resolution': _$ConflictResolutionEnumMap[instance.resolution],
      'resolvedAt': instance.resolvedAt?.toIso8601String(),
      'metadata': instance.metadata,
    };

const _$ConflictTypeEnumMap = {
  ConflictType.modifiedBoth: 'modifiedBoth',
  ConflictType.deletedLocal: 'deletedLocal',
  ConflictType.deletedRemote: 'deletedRemote',
  ConflictType.typeChanged: 'typeChanged',
  ConflictType.hashMismatch: 'hashMismatch',
};

const _$ConflictResolutionEnumMap = {
  ConflictResolution.useLocal: 'useLocal',
  ConflictResolution.useRemote: 'useRemote',
  ConflictResolution.keepBoth: 'keepBoth',
  ConflictResolution.merge: 'merge',
  ConflictResolution.askUser: 'askUser',
  ConflictResolution.useNewer: 'useNewer',
};
