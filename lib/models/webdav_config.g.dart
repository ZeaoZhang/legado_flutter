// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'webdav_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WebDavConfig _$WebDavConfigFromJson(Map<String, dynamic> json) => WebDavConfig(
  url: json['url'] as String,
  username: json['username'] as String,
  password: json['password'] as String,
  directory: json['directory'] as String?,
);

Map<String, dynamic> _$WebDavConfigToJson(WebDavConfig instance) =>
    <String, dynamic>{
      'url': instance.url,
      'username': instance.username,
      'password': instance.password,
      'directory': instance.directory,
    };
