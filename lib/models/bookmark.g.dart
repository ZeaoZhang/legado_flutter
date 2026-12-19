// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bookmark.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Bookmark _$BookmarkFromJson(Map<String, dynamic> json) => Bookmark(
  time: (json['time'] as num).toInt(),
  bookUrl: json['book_url'] as String?,
  bookName: json['book_name'] as String? ?? '',
  bookAuthor: json['book_author'] as String? ?? '',
  chapterIndex: (json['chapter_index'] as num?)?.toInt() ?? 0,
  chapterPos: (json['chapter_pos'] as num?)?.toInt() ?? 0,
  chapterName: json['chapter_name'] as String? ?? '',
  bookText: json['book_text'] as String? ?? '',
  content: json['content'] as String? ?? '',
);

Map<String, dynamic> _$BookmarkToJson(Bookmark instance) => <String, dynamic>{
  'time': instance.time,
  'book_url': instance.bookUrl,
  'book_name': instance.bookName,
  'book_author': instance.bookAuthor,
  'chapter_index': instance.chapterIndex,
  'chapter_pos': instance.chapterPos,
  'chapter_name': instance.chapterName,
  'book_text': instance.bookText,
  'content': instance.content,
};
