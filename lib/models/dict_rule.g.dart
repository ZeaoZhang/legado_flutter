// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dict_rule.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DictRule _$DictRuleFromJson(Map<String, dynamic> json) => DictRule(
  name: json['name'] as String,
  urlRule: json['url_rule'] as String? ?? '',
  showRule: json['show_rule'] as String? ?? '',
  enabled: json['enabled'] as bool? ?? true,
  sortNumber: (json['sort_number'] as num?)?.toInt() ?? 0,
  lastUpdateTime: (json['last_update_time'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$DictRuleToJson(DictRule instance) => <String, dynamic>{
  'name': instance.name,
  'url_rule': instance.urlRule,
  'show_rule': instance.showRule,
  'enabled': instance.enabled,
  'sort_number': instance.sortNumber,
  'last_update_time': instance.lastUpdateTime,
};
