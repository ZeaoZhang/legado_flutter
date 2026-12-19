// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AppConfig _$AppConfigFromJson(Map<String, dynamic> json) => AppConfig(
  general: json['general'] == null
      ? null
      : GeneralSettings.fromJson(json['general'] as Map<String, dynamic>),
  source: json['source'] == null
      ? null
      : SourceSettings.fromJson(json['source'] as Map<String, dynamic>),
  reading: json['reading'] == null
      ? null
      : ReadingSettings.fromJson(json['reading'] as Map<String, dynamic>),
  interface: json['interface'] == null
      ? null
      : InterfaceSettings.fromJson(json['interface'] as Map<String, dynamic>),
  backup: json['backup'] == null
      ? null
      : BackupSettings.fromJson(json['backup'] as Map<String, dynamic>),
  webService: json['webService'] == null
      ? null
      : WebServiceSettings.fromJson(json['webService'] as Map<String, dynamic>),
  network: json['network'] == null
      ? null
      : NetworkSettings.fromJson(json['network'] as Map<String, dynamic>),
  cache: json['cache'] == null
      ? null
      : CacheSettings.fromJson(json['cache'] as Map<String, dynamic>),
  performance: json['performance'] == null
      ? null
      : PerformanceSettings.fromJson(
          json['performance'] as Map<String, dynamic>,
        ),
  privacy: json['privacy'] == null
      ? null
      : PrivacySettings.fromJson(json['privacy'] as Map<String, dynamic>),
  configVersion: json['configVersion'] as String?,
  lastModified: json['lastModified'] == null
      ? null
      : DateTime.parse(json['lastModified'] as String),
);

Map<String, dynamic> _$AppConfigToJson(AppConfig instance) => <String, dynamic>{
  'general': instance.general.toJson(),
  'source': instance.source.toJson(),
  'reading': instance.reading.toJson(),
  'interface': instance.interface.toJson(),
  'backup': instance.backup.toJson(),
  'webService': instance.webService.toJson(),
  'network': instance.network.toJson(),
  'cache': instance.cache.toJson(),
  'performance': instance.performance.toJson(),
  'privacy': instance.privacy.toJson(),
  'configVersion': instance.configVersion,
  'lastModified': instance.lastModified?.toIso8601String(),
};
