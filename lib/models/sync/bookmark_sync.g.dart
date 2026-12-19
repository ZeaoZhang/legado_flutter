// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bookmark_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookmarkSync _$BookmarkSyncFromJson(Map<String, dynamic> json) => BookmarkSync(
  bookName: json['book_name'] as String,
  bookAuthor: json['book_author'] as String,
  bookmarks: (json['bookmarks'] as List<dynamic>)
      .map((e) => BookmarkItem.fromJson(e as Map<String, dynamic>))
      .toList(),
  lastSyncTime: (json['last_sync_time'] as num).toInt(),
  deviceId: json['device_id'] as String?,
  version: (json['version'] as num?)?.toInt() ?? 1,
);

Map<String, dynamic> _$BookmarkSyncToJson(BookmarkSync instance) =>
    <String, dynamic>{
      'book_name': instance.bookName,
      'book_author': instance.bookAuthor,
      'bookmarks': instance.bookmarks.map((e) => e.toJson()).toList(),
      'last_sync_time': instance.lastSyncTime,
      'device_id': instance.deviceId,
      'version': instance.version,
    };

BookmarkItem _$BookmarkItemFromJson(Map<String, dynamic> json) => BookmarkItem(
  time: (json['time'] as num).toInt(),
  chapterIndex: (json['chapter_index'] as num).toInt(),
  chapterPos: (json['chapter_pos'] as num).toInt(),
  chapterName: json['chapter_name'] as String,
  bookText: json['book_text'] as String,
  content: json['content'] as String,
  deleted: json['deleted'] as bool? ?? false,
);

Map<String, dynamic> _$BookmarkItemToJson(BookmarkItem instance) =>
    <String, dynamic>{
      'time': instance.time,
      'chapter_index': instance.chapterIndex,
      'chapter_pos': instance.chapterPos,
      'chapter_name': instance.chapterName,
      'book_text': instance.bookText,
      'content': instance.content,
      'deleted': instance.deleted,
    };
