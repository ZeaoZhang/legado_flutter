// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reading_progress_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ReadingProgressSync _$ReadingProgressSyncFromJson(Map<String, dynamic> json) =>
    ReadingProgressSync(
      name: json['name'] as String,
      author: json['author'] as String,
      durChapterIndex: (json['dur_chapter_index'] as num).toInt(),
      durChapterPos: (json['dur_chapter_pos'] as num).toInt(),
      durChapterTitle: json['dur_chapter_title'] as String?,
      durChapterTime: (json['dur_chapter_time'] as num).toInt(),
      lastSyncTime: (json['last_sync_time'] as num).toInt(),
      deviceId: json['device_id'] as String?,
      totalReadTime: (json['total_read_time'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 1,
    );

Map<String, dynamic> _$ReadingProgressSyncToJson(
  ReadingProgressSync instance,
) => <String, dynamic>{
  'name': instance.name,
  'author': instance.author,
  'dur_chapter_index': instance.durChapterIndex,
  'dur_chapter_pos': instance.durChapterPos,
  'dur_chapter_title': instance.durChapterTitle,
  'dur_chapter_time': instance.durChapterTime,
  'last_sync_time': instance.lastSyncTime,
  'device_id': instance.deviceId,
  'total_read_time': instance.totalReadTime,
  'version': instance.version,
};
