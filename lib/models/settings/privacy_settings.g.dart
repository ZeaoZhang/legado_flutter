// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'privacy_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PrivacySettings _$PrivacySettingsFromJson(Map<String, dynamic> json) =>
    PrivacySettings(
      recordLog: json['recordLog'] as bool? ?? false,
      recordHeapDump: json['recordHeapDump'] as bool? ?? false,
    );

Map<String, dynamic> _$PrivacySettingsToJson(PrivacySettings instance) =>
    <String, dynamic>{
      'recordLog': instance.recordLog,
      'recordHeapDump': instance.recordHeapDump,
    };
