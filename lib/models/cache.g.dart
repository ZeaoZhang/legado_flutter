// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cache.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Cache _$CacheFromJson(Map<String, dynamic> json) => Cache(
  key: json['key'] as String,
  value: json['value'] as String?,
  createTime: (json['create_time'] as num).toInt(),
  deadline: (json['deadline'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$CacheToJson(Cache instance) => <String, dynamic>{
  'key': instance.key,
  'value': instance.value,
  'create_time': instance.createTime,
  'deadline': instance.deadline,
};
