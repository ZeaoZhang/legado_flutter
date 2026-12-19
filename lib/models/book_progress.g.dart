// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'book_progress.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookProgress _$BookProgressFromJson(Map<String, dynamic> json) => BookProgress(
  name: json['name'] as String,
  author: json['author'] as String,
  durChapterIndex: (json['dur_chapter_index'] as num).toInt(),
  durChapterPos: (json['dur_chapter_pos'] as num?)?.toInt() ?? 0,
  durChapterTitle: json['dur_chapter_title'] as String?,
  durChapterTime: (json['dur_chapter_time'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$BookProgressToJson(BookProgress instance) =>
    <String, dynamic>{
      'name': instance.name,
      'author': instance.author,
      'dur_chapter_index': instance.durChapterIndex,
      'dur_chapter_pos': instance.durChapterPos,
      'dur_chapter_title': instance.durChapterTitle,
      'dur_chapter_time': instance.durChapterTime,
    };
