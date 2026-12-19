// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'keyboard_assist.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

KeyboardAssist _$KeyboardAssistFromJson(Map<String, dynamic> json) =>
    KeyboardAssist(
      id: (json['id'] as num).toInt(),
      type: json['type'] as String? ?? '',
      key: json['key'] as String? ?? '',
      value: json['value'] as String? ?? '',
      serialNumber: (json['serial_number'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$KeyboardAssistToJson(KeyboardAssist instance) =>
    <String, dynamic>{
      'id': instance.id,
      'type': instance.type,
      'key': instance.key,
      'value': instance.value,
      'serial_number': instance.serialNumber,
    };
