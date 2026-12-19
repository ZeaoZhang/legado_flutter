// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'annotation_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AnnotationSync _$AnnotationSyncFromJson(Map<String, dynamic> json) =>
    AnnotationSync(
      bookUrl: json['bookUrl'] as String,
      deviceId: json['deviceId'] as String,
      lastSyncTime: DateTime.parse(json['lastSyncTime'] as String),
      annotations: (json['annotations'] as List<dynamic>)
          .map((e) => AnnotationSyncItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );

Map<String, dynamic> _$AnnotationSyncToJson(AnnotationSync instance) =>
    <String, dynamic>{
      'bookUrl': instance.bookUrl,
      'deviceId': instance.deviceId,
      'lastSyncTime': instance.lastSyncTime.toIso8601String(),
      'annotations': instance.annotations.map((e) => e.toJson()).toList(),
    };

AnnotationSyncItem _$AnnotationSyncItemFromJson(Map<String, dynamic> json) =>
    AnnotationSyncItem(
      id: (json['id'] as num).toInt(),
      chapterIndex: (json['chapterIndex'] as num).toInt(),
      chapterName: json['chapterName'] as String,
      startOffset: (json['startOffset'] as num).toInt(),
      endOffset: (json['endOffset'] as num).toInt(),
      selectedText: json['selectedText'] as String,
      note: json['note'] as String,
      annotationType: json['annotationType'] as String,
      color: json['color'] as String,
      createTime: DateTime.parse(json['createTime'] as String),
      updateTime: DateTime.parse(json['updateTime'] as String),
      deleted: json['deleted'] as bool? ?? false,
    );

Map<String, dynamic> _$AnnotationSyncItemToJson(AnnotationSyncItem instance) =>
    <String, dynamic>{
      'deleted': instance.deleted,
      'id': instance.id,
      'chapterIndex': instance.chapterIndex,
      'chapterName': instance.chapterName,
      'startOffset': instance.startOffset,
      'endOffset': instance.endOffset,
      'selectedText': instance.selectedText,
      'note': instance.note,
      'annotationType': instance.annotationType,
      'color': instance.color,
      'createTime': instance.createTime.toIso8601String(),
      'updateTime': instance.updateTime.toIso8601String(),
    };
