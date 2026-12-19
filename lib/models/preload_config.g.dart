// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'preload_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PreloadConfig _$PreloadConfigFromJson(Map<String, dynamic> json) =>
    PreloadConfig(
      enabled: json['enabled'] as bool? ?? true,
      chapterCount: (json['chapterCount'] as num?)?.toInt() ?? 3,
      imageCount: (json['imageCount'] as num?)?.toInt() ?? 10,
      strategy:
          $enumDecodeNullable(_$PreloadStrategyEnumMap, json['strategy']) ??
          PreloadStrategy.sequential,
      wifiOnly: json['wifiOnly'] as bool? ?? false,
      pauseOnLowBattery: json['pauseOnLowBattery'] as bool? ?? true,
      lowBatteryThreshold: (json['lowBatteryThreshold'] as num?)?.toInt() ?? 20,
      memoryLimitMB: (json['memoryLimitMB'] as num?)?.toInt() ?? 100,
      preloadImages: json['preloadImages'] as bool? ?? true,
      maxConcurrentDownloads:
          (json['maxConcurrentDownloads'] as num?)?.toInt() ?? 2,
      enableIdlePreload: json['enableIdlePreload'] as bool? ?? true,
      idleDelaySeconds: (json['idleDelaySeconds'] as num?)?.toInt() ?? 3,
    );

Map<String, dynamic> _$PreloadConfigToJson(PreloadConfig instance) =>
    <String, dynamic>{
      'enabled': instance.enabled,
      'chapterCount': instance.chapterCount,
      'imageCount': instance.imageCount,
      'strategy': _$PreloadStrategyEnumMap[instance.strategy]!,
      'wifiOnly': instance.wifiOnly,
      'pauseOnLowBattery': instance.pauseOnLowBattery,
      'lowBatteryThreshold': instance.lowBatteryThreshold,
      'memoryLimitMB': instance.memoryLimitMB,
      'preloadImages': instance.preloadImages,
      'maxConcurrentDownloads': instance.maxConcurrentDownloads,
      'enableIdlePreload': instance.enableIdlePreload,
      'idleDelaySeconds': instance.idleDelaySeconds,
    };

const _$PreloadStrategyEnumMap = {
  PreloadStrategy.sequential: 'sequential',
  PreloadStrategy.smart: 'smart',
  PreloadStrategy.aggressive: 'aggressive',
};
