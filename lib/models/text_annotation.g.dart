// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'text_annotation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TextAnnotation _$TextAnnotationFromJson(Map<String, dynamic> json) =>
    TextAnnotation(
      id: (json['id'] as num).toInt(),
      bookUrl: json['book_url'] as String,
      bookName: json['book_name'] as String,
      bookAuthor: json['book_author'] as String? ?? '',
      chapterIndex: (json['chapter_index'] as num).toInt(),
      chapterName: json['chapter_name'] as String,
      startOffset: (json['start_offset'] as num).toInt(),
      endOffset: (json['end_offset'] as num).toInt(),
      selectedText: json['selected_text'] as String,
      note: json['note'] as String? ?? '',
      annotationType:
          $enumDecodeNullable(
            _$AnnotationTypeEnumMap,
            json['annotation_type'],
          ) ??
          AnnotationType.underline,
      color: json['color'] as String? ?? '#FF5722',
      createTime: (json['create_time'] as num).toInt(),
      updateTime: (json['update_time'] as num).toInt(),
    );

Map<String, dynamic> _$TextAnnotationToJson(TextAnnotation instance) =>
    <String, dynamic>{
      'id': instance.id,
      'book_url': instance.bookUrl,
      'book_name': instance.bookName,
      'book_author': instance.bookAuthor,
      'chapter_index': instance.chapterIndex,
      'chapter_name': instance.chapterName,
      'start_offset': instance.startOffset,
      'end_offset': instance.endOffset,
      'selected_text': instance.selectedText,
      'note': instance.note,
      'annotation_type': _$AnnotationTypeEnumMap[instance.annotationType]!,
      'color': instance.color,
      'create_time': instance.createTime,
      'update_time': instance.updateTime,
    };

const _$AnnotationTypeEnumMap = {
  AnnotationType.underline: 0,
  AnnotationType.wavy: 1,
  AnnotationType.highlight: 2,
};
