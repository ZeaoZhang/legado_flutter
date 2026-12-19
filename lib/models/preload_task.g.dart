// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'preload_task.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PreloadTask _$PreloadTaskFromJson(Map<String, dynamic> json) => PreloadTask(
  id: json['id'] as String,
  bookUrl: json['bookUrl'] as String,
  chapterIndex: (json['chapterIndex'] as num).toInt(),
  chapterTitle: json['chapterTitle'] as String,
  status:
      $enumDecodeNullable(_$PreloadTaskStatusEnumMap, json['status']) ??
      PreloadTaskStatus.pending,
  priority:
      $enumDecodeNullable(_$PreloadPriorityEnumMap, json['priority']) ??
      PreloadPriority.normal,
  progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
  errorMessage: json['errorMessage'] as String?,
  createdAt: json['createdAt'] == null
      ? null
      : DateTime.parse(json['createdAt'] as String),
  startedAt: json['startedAt'] == null
      ? null
      : DateTime.parse(json['startedAt'] as String),
  completedAt: json['completedAt'] == null
      ? null
      : DateTime.parse(json['completedAt'] as String),
  retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
  contentSize: (json['contentSize'] as num?)?.toInt() ?? 0,
  imageCount: (json['imageCount'] as num?)?.toInt() ?? 0,
  downloadedImages: (json['downloadedImages'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$PreloadTaskToJson(PreloadTask instance) =>
    <String, dynamic>{
      'id': instance.id,
      'bookUrl': instance.bookUrl,
      'chapterIndex': instance.chapterIndex,
      'chapterTitle': instance.chapterTitle,
      'status': _$PreloadTaskStatusEnumMap[instance.status]!,
      'priority': _$PreloadPriorityEnumMap[instance.priority]!,
      'progress': instance.progress,
      'errorMessage': instance.errorMessage,
      'createdAt': instance.createdAt?.toIso8601String(),
      'startedAt': instance.startedAt?.toIso8601String(),
      'completedAt': instance.completedAt?.toIso8601String(),
      'retryCount': instance.retryCount,
      'contentSize': instance.contentSize,
      'imageCount': instance.imageCount,
      'downloadedImages': instance.downloadedImages,
    };

const _$PreloadTaskStatusEnumMap = {
  PreloadTaskStatus.pending: 'pending',
  PreloadTaskStatus.inProgress: 'inProgress',
  PreloadTaskStatus.completed: 'completed',
  PreloadTaskStatus.failed: 'failed',
  PreloadTaskStatus.canceled: 'canceled',
};

const _$PreloadPriorityEnumMap = {
  PreloadPriority.low: 'low',
  PreloadPriority.normal: 'normal',
  PreloadPriority.high: 'high',
  PreloadPriority.urgent: 'urgent',
};
