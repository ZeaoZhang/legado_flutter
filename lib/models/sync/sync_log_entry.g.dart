// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_log_entry.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SyncLogEntry _$SyncLogEntryFromJson(Map<String, dynamic> json) => SyncLogEntry(
  id: json['id'] as String,
  timestamp: DateTime.parse(json['timestamp'] as String),
  operation: $enumDecode(_$SyncOperationEnumMap, json['operation']),
  direction: $enumDecode(_$SyncDirectionEnumMap, json['direction']),
  strategy: $enumDecode(_$SyncStrategyEnumMap, json['strategy']),
  filePath: json['filePath'] as String?,
  status: $enumDecode(_$SyncLogStatusEnumMap, json['status']),
  message: json['message'] as String?,
  error: json['error'] as String?,
  fileSize: (json['fileSize'] as num?)?.toInt(),
  durationMs: (json['durationMs'] as num?)?.toInt(),
  filesCount: (json['filesCount'] as num?)?.toInt(),
  conflictsCount: (json['conflictsCount'] as num?)?.toInt(),
  metadata: json['metadata'] as Map<String, dynamic>?,
);

Map<String, dynamic> _$SyncLogEntryToJson(SyncLogEntry instance) =>
    <String, dynamic>{
      'id': instance.id,
      'timestamp': instance.timestamp.toIso8601String(),
      'operation': _$SyncOperationEnumMap[instance.operation]!,
      'direction': _$SyncDirectionEnumMap[instance.direction]!,
      'strategy': _$SyncStrategyEnumMap[instance.strategy]!,
      'filePath': instance.filePath,
      'status': _$SyncLogStatusEnumMap[instance.status]!,
      'message': instance.message,
      'error': instance.error,
      'fileSize': instance.fileSize,
      'durationMs': instance.durationMs,
      'filesCount': instance.filesCount,
      'conflictsCount': instance.conflictsCount,
      'metadata': instance.metadata,
    };

const _$SyncOperationEnumMap = {
  SyncOperation.backup: 'backup',
  SyncOperation.restore: 'restore',
  SyncOperation.upload: 'upload',
  SyncOperation.download: 'download',
  SyncOperation.sync: 'sync',
  SyncOperation.delete: 'delete',
  SyncOperation.test: 'test',
};

const _$SyncDirectionEnumMap = {
  SyncDirection.upload: 'upload',
  SyncDirection.download: 'download',
  SyncDirection.bidirectional: 'bidirectional',
};

const _$SyncStrategyEnumMap = {
  SyncStrategy.full: 'full',
  SyncStrategy.incremental: 'incremental',
  SyncStrategy.timeBased: 'timeBased',
  SyncStrategy.manual: 'manual',
  SyncStrategy.auto: 'auto',
};

const _$SyncLogStatusEnumMap = {
  SyncLogStatus.started: 'started',
  SyncLogStatus.inProgress: 'inProgress',
  SyncLogStatus.success: 'success',
  SyncLogStatus.failed: 'failed',
  SyncLogStatus.cancelled: 'cancelled',
  SyncLogStatus.partial: 'partial',
};
