// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'proxy_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ProxyConfig _$ProxyConfigFromJson(Map<String, dynamic> json) => ProxyConfig(
  id: json['id'] as String,
  host: json['host'] as String,
  port: (json['port'] as num).toInt(),
  type: $enumDecodeNullable(_$ProxyTypeEnumMap, json['type']) ?? ProxyType.http,
  username: json['username'] as String?,
  password: json['password'] as String?,
  enabled: json['enabled'] as bool? ?? true,
  description: json['description'] as String?,
);

Map<String, dynamic> _$ProxyConfigToJson(ProxyConfig instance) =>
    <String, dynamic>{
      'id': instance.id,
      'host': instance.host,
      'port': instance.port,
      'type': _$ProxyTypeEnumMap[instance.type]!,
      'username': instance.username,
      'password': instance.password,
      'enabled': instance.enabled,
      'description': instance.description,
    };

const _$ProxyTypeEnumMap = {
  ProxyType.http: 'http',
  ProxyType.https: 'https',
  ProxyType.socks5: 'socks5',
};

ProxyHealth _$ProxyHealthFromJson(Map<String, dynamic> json) => ProxyHealth(
  proxyId: json['proxyId'] as String,
  isHealthy: json['isHealthy'] as bool? ?? true,
  failureCount: (json['failureCount'] as num?)?.toInt() ?? 0,
  lastCheckTime: DateTime.parse(json['lastCheckTime'] as String),
  lastSuccessTime: json['lastSuccessTime'] == null
      ? null
      : DateTime.parse(json['lastSuccessTime'] as String),
  lastFailureTime: json['lastFailureTime'] == null
      ? null
      : DateTime.parse(json['lastFailureTime'] as String),
  lastErrorMessage: json['lastErrorMessage'] as String?,
  averageResponseTime: (json['averageResponseTime'] as num?)?.toInt(),
  successCount: (json['successCount'] as num?)?.toInt() ?? 0,
  totalFailureCount: (json['totalFailureCount'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$ProxyHealthToJson(ProxyHealth instance) =>
    <String, dynamic>{
      'proxyId': instance.proxyId,
      'isHealthy': instance.isHealthy,
      'failureCount': instance.failureCount,
      'lastCheckTime': instance.lastCheckTime.toIso8601String(),
      'lastSuccessTime': instance.lastSuccessTime?.toIso8601String(),
      'lastFailureTime': instance.lastFailureTime?.toIso8601String(),
      'lastErrorMessage': instance.lastErrorMessage,
      'averageResponseTime': instance.averageResponseTime,
      'successCount': instance.successCount,
      'totalFailureCount': instance.totalFailureCount,
    };
