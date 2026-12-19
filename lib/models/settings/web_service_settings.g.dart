// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'web_service_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WebServiceSettings _$WebServiceSettingsFromJson(Map<String, dynamic> json) =>
    WebServiceSettings(
      webPort: (json['webPort'] as num?)?.toInt() ?? 1122,
      remoteServerId: (json['remoteServerId'] as num?)?.toInt() ?? 0,
      keepScreenOn: json['keepScreenOn'] as bool? ?? false,
      autoStart: json['autoStart'] as bool? ?? false,
    );

Map<String, dynamic> _$WebServiceSettingsToJson(WebServiceSettings instance) =>
    <String, dynamic>{
      'webPort': instance.webPort,
      'remoteServerId': instance.remoteServerId,
      'keepScreenOn': instance.keepScreenOn,
      'autoStart': instance.autoStart,
    };
