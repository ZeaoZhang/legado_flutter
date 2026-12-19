// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rule_sub.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RuleSub _$RuleSubFromJson(Map<String, dynamic> json) => RuleSub(
  id: (json['id'] as num).toInt(),
  name: json['name'] as String? ?? '',
  url: json['url'] as String? ?? '',
  type: (json['type'] as num?)?.toInt() ?? 0,
  customOrder: (json['custom_order'] as num?)?.toInt() ?? 0,
  autoUpdate: json['auto_update'] as bool? ?? false,
  update: (json['update'] as num).toInt(),
);

Map<String, dynamic> _$RuleSubToJson(RuleSub instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'url': instance.url,
  'type': instance.type,
  'custom_order': instance.customOrder,
  'auto_update': instance.autoUpdate,
  'update': instance.update,
};
