// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'book_chapter.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookChapter _$BookChapterFromJson(Map<String, dynamic> json) => BookChapter(
  bookUrl: json['book_url'] as String,
  url: json['url'] as String,
  title: json['title'] as String,
  index: (json['index'] as num).toInt(),
  chapterSize: (json['chapter_size'] as num?)?.toInt() ?? 0,
  isCached: json['is_cached'] as bool? ?? false,
  isVip: json['is_vip'] as bool? ?? false,
  isPay: json['is_pay'] as bool? ?? false,
  tag: json['tag'] as String?,
  time: (json['time'] as num?)?.toInt(),
  isVolume: json['is_volume'] as bool? ?? false,
  baseUrl: json['base_url'] as String? ?? '',
  resourceUrl: json['resource_url'] as String?,
  wordCount: json['word_count'] as String?,
  start: (json['start'] as num?)?.toInt(),
  end: (json['end'] as num?)?.toInt(),
  startFragmentId: json['start_fragment_id'] as String?,
  endFragmentId: json['end_fragment_id'] as String?,
  variable: json['variable'] as String?,
  updateTime: (json['update_time'] as num?)?.toInt(),
  bookName: json['bookName'] as String?,
  bookAuthor: json['bookAuthor'] as String?,
);

Map<String, dynamic> _$BookChapterToJson(BookChapter instance) =>
    <String, dynamic>{
      'book_url': instance.bookUrl,
      'url': instance.url,
      'title': instance.title,
      'index': instance.index,
      'chapter_size': instance.chapterSize,
      'is_cached': instance.isCached,
      'is_vip': instance.isVip,
      'is_pay': instance.isPay,
      'tag': instance.tag,
      'time': instance.time,
      'is_volume': instance.isVolume,
      'base_url': instance.baseUrl,
      'resource_url': instance.resourceUrl,
      'word_count': instance.wordCount,
      'start': instance.start,
      'end': instance.end,
      'start_fragment_id': instance.startFragmentId,
      'end_fragment_id': instance.endFragmentId,
      'variable': instance.variable,
      'update_time': instance.updateTime,
      'bookName': instance.bookName,
      'bookAuthor': instance.bookAuthor,
    };
