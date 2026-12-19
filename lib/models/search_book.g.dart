// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_book.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SearchBook _$SearchBookFromJson(Map<String, dynamic> json) => SearchBook(
  bookUrl: json['book_url'] as String,
  name: json['name'] as String? ?? '',
  author: json['author'] as String? ?? '',
  kind: json['kind'] as String?,
  originName: json['origin_name'] as String? ?? '',
  origin: json['origin'] as String? ?? '',
  coverUrl: json['cover_url'] as String?,
  intro: json['intro'] as String?,
  wordCount: json['word_count'] as String?,
  latestChapterTitle: json['latest_chapter_title'] as String?,
  latestChapterTime: (json['latest_chapter_time'] as num?)?.toInt(),
  tocUrl: json['toc_url'] as String?,
  time: (json['time'] as num?)?.toInt(),
  type: (json['type'] as num?)?.toInt() ?? 0,
  originOrder: (json['origin_order'] as num?)?.toInt() ?? 0,
  variable: json['variable'] as String?,
);

Map<String, dynamic> _$SearchBookToJson(SearchBook instance) =>
    <String, dynamic>{
      'book_url': instance.bookUrl,
      'name': instance.name,
      'author': instance.author,
      'kind': instance.kind,
      'origin_name': instance.originName,
      'origin': instance.origin,
      'cover_url': instance.coverUrl,
      'intro': instance.intro,
      'word_count': instance.wordCount,
      'latest_chapter_title': instance.latestChapterTitle,
      'latest_chapter_time': instance.latestChapterTime,
      'toc_url': instance.tocUrl,
      'time': instance.time,
      'type': instance.type,
      'origin_order': instance.originOrder,
      'variable': instance.variable,
    };
