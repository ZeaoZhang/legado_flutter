// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'txt_toc_rule.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TxtTocRule _$TxtTocRuleFromJson(Map<String, dynamic> json) => TxtTocRule(
  id: (json['id'] as num).toInt(),
  name: json['name'] as String? ?? '',
  rule: json['rule'] as String? ?? '',
  enable: json['enable'] as bool? ?? true,
  serialNumber: (json['serial_number'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$TxtTocRuleToJson(TxtTocRule instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'rule': instance.rule,
      'enable': instance.enable,
      'serial_number': instance.serialNumber,
    };
