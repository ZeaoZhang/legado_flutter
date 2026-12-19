// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'content_edit_record.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ContentEditRecord _$ContentEditRecordFromJson(Map<String, dynamic> json) =>
    ContentEditRecord(
      id: json['id'] as String,
      bookUrl: json['bookUrl'] as String,
      bookName: json['bookName'] as String,
      chapterIndex: (json['chapterIndex'] as num).toInt(),
      chapterName: json['chapterName'] as String,
      originalContent: json['originalContent'] as String,
      editedContent: json['editedContent'] as String,
      editType: $enumDecode(_$ContentEditTypeEnumMap, json['editType']),
      reason: json['reason'] as String? ?? '',
      createTime: DateTime.parse(json['createTime'] as String),
      isApplied: json['isApplied'] as bool? ?? false,
      startOffset: (json['startOffset'] as num?)?.toInt() ?? 0,
      endOffset: (json['endOffset'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$ContentEditRecordToJson(ContentEditRecord instance) =>
    <String, dynamic>{
      'id': instance.id,
      'bookUrl': instance.bookUrl,
      'bookName': instance.bookName,
      'chapterIndex': instance.chapterIndex,
      'chapterName': instance.chapterName,
      'originalContent': instance.originalContent,
      'editedContent': instance.editedContent,
      'editType': _$ContentEditTypeEnumMap[instance.editType]!,
      'reason': instance.reason,
      'createTime': instance.createTime.toIso8601String(),
      'isApplied': instance.isApplied,
      'startOffset': instance.startOffset,
      'endOffset': instance.endOffset,
    };

const _$ContentEditTypeEnumMap = {
  ContentEditType.correction: 'correction',
  ContentEditType.addition: 'addition',
  ContentEditType.deletion: 'deletion',
  ContentEditType.replacement: 'replacement',
};
