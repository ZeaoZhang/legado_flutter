// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'anti_crawler_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AntiCrawlerConfig _$AntiCrawlerConfigFromJson(Map<String, dynamic> json) =>
    AntiCrawlerConfig(
      requestsPerMinute: (json['requestsPerMinute'] as num?)?.toInt() ?? 30,
      enableProxy: json['enableProxy'] as bool? ?? false,
      rotateUserAgent: json['rotateUserAgent'] as bool? ?? false,
      minDelayMs: (json['minDelayMs'] as num?)?.toInt(),
      maxDelayMs: (json['maxDelayMs'] as num?)?.toInt(),
      enableAdaptiveDelay: json['enableAdaptiveDelay'] as bool?,
      customHeaders: (json['customHeaders'] as Map<String, dynamic>?)?.map(
        (k, e) => MapEntry(k, e as String),
      ),
    );

Map<String, dynamic> _$AntiCrawlerConfigToJson(AntiCrawlerConfig instance) =>
    <String, dynamic>{
      'requestsPerMinute': instance.requestsPerMinute,
      'enableProxy': instance.enableProxy,
      'rotateUserAgent': instance.rotateUserAgent,
      'minDelayMs': instance.minDelayMs,
      'maxDelayMs': instance.maxDelayMs,
      'enableAdaptiveDelay': instance.enableAdaptiveDelay,
      'customHeaders': instance.customHeaders,
    };
