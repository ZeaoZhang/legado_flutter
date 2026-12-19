// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'network_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

NetworkSettings _$NetworkSettingsFromJson(
  Map<String, dynamic> json,
) => NetworkSettings(
  useCronet: json['useCronet'] as bool? ?? false,
  forceWebView: json['forceWebView'] as bool? ?? false,
  userAgent:
      json['userAgent'] as String? ??
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
);

Map<String, dynamic> _$NetworkSettingsToJson(NetworkSettings instance) =>
    <String, dynamic>{
      'useCronet': instance.useCronet,
      'forceWebView': instance.forceWebView,
      'userAgent': instance.userAgent,
    };
