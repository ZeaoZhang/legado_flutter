// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dict_query_history.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DictQueryHistory _$DictQueryHistoryFromJson(Map<String, dynamic> json) =>
    DictQueryHistory(
      word: json['word'] as String,
      queryTime: (json['query_time'] as num).toInt(),
      queryCount: (json['query_count'] as num?)?.toInt() ?? 1,
      dictName: json['dict_name'] as String? ?? '',
    );

Map<String, dynamic> _$DictQueryHistoryToJson(DictQueryHistory instance) =>
    <String, dynamic>{
      'word': instance.word,
      'query_time': instance.queryTime,
      'query_count': instance.queryCount,
      'dict_name': instance.dictName,
    };
