// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'server.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Server _$ServerFromJson(Map<String, dynamic> json) => Server(
  id: (json['id'] as num).toInt(),
  name: json['name'] as String? ?? '',
  host: json['host'] as String? ?? '',
  port: (json['port'] as num?)?.toInt() ?? 8080,
  enableHttps: json['enable_https'] as bool? ?? false,
  username: json['username'] as String?,
  password: json['password'] as String?,
  enabled: json['enabled'] as bool? ?? true,
  lastConnectTime: (json['last_connect_time'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$ServerToJson(Server instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'host': instance.host,
  'port': instance.port,
  'enable_https': instance.enableHttps,
  'username': instance.username,
  'password': instance.password,
  'enabled': instance.enabled,
  'last_connect_time': instance.lastConnectTime,
};
