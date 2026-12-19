// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_content_result.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SearchContentResult _$SearchContentResultFromJson(Map<String, dynamic> json) =>
    SearchContentResult(
      bookName: json['bookName'] as String,
      bookUrl: json['book_url'] as String,
      chapterIndex: (json['chapter_index'] as num).toInt(),
      chapterTitle: json['chapter_title'] as String,
      position: (json['position'] as num).toInt(),
      context: json['context'] as String,
      keyword: json['keyword'] as String,
      matchPosition: (json['match_position'] as num).toInt(),
      resultIndex: (json['result_index'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$SearchContentResultToJson(
  SearchContentResult instance,
) => <String, dynamic>{
  'bookName': instance.bookName,
  'book_url': instance.bookUrl,
  'chapter_index': instance.chapterIndex,
  'chapter_title': instance.chapterTitle,
  'position': instance.position,
  'context': instance.context,
  'keyword': instance.keyword,
  'match_position': instance.matchPosition,
  'result_index': instance.resultIndex,
};
