// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auto_scroll_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AutoScrollConfig _$AutoScrollConfigFromJson(Map<String, dynamic> json) =>
    AutoScrollConfig(
      enabled: json['enabled'] as bool? ?? false,
      speed: (json['speed'] as num?)?.toDouble() ?? 5.0,
      mode: (json['mode'] as num?)?.toInt() ?? 0,
      autoNextChapter: json['auto_next_chapter'] as bool? ?? true,
      pauseDuration: (json['pause_duration'] as num?)?.toDouble() ?? 1.0,
    );

Map<String, dynamic> _$AutoScrollConfigToJson(AutoScrollConfig instance) =>
    <String, dynamic>{
      'enabled': instance.enabled,
      'speed': instance.speed,
      'mode': instance.mode,
      'auto_next_chapter': instance.autoNextChapter,
      'pause_duration': instance.pauseDuration,
    };
