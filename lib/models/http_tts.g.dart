// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'http_tts.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

HttpTTS _$HttpTTSFromJson(Map<String, dynamic> json) => HttpTTS(
  id: (json['id'] as num).toInt(),
  name: json['name'] as String? ?? '',
  url: json['url'] as String? ?? '',
  contentType: json['content_type'] as String?,
  concurrentRate: json['concurrent_rate'] as String? ?? '0',
  loginUrl: json['login_url'] as String?,
  loginUi: json['login_ui'] as String?,
  header: json['header'] as String?,
  jsLib: json['js_lib'] as String?,
  enabledCookieJar: json['enabled_cookie_jar'] as bool? ?? false,
  loginCheckJs: json['login_check_js'] as String?,
  enabled: json['enabled'] as bool? ?? true,
  lastUpdateTime: (json['last_update_time'] as num).toInt(),
);

Map<String, dynamic> _$HttpTTSToJson(HttpTTS instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'url': instance.url,
  'content_type': instance.contentType,
  'concurrent_rate': instance.concurrentRate,
  'login_url': instance.loginUrl,
  'login_ui': instance.loginUi,
  'header': instance.header,
  'js_lib': instance.jsLib,
  'enabled_cookie_jar': instance.enabledCookieJar,
  'login_check_js': instance.loginCheckJs,
  'enabled': instance.enabled,
  'last_update_time': instance.lastUpdateTime,
};
