// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'websocket_client_info.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WebSocketClientInfo _$WebSocketClientInfoFromJson(Map<String, dynamic> json) =>
    WebSocketClientInfo(
      clientId: json['clientId'] as String,
      deviceName: json['deviceName'] as String?,
      deviceType: json['deviceType'] as String?,
      appVersion: json['appVersion'] as String?,
      ipAddress: json['ipAddress'] as String?,
      connectedAt: (json['connectedAt'] as num).toInt(),
      lastActivity: (json['lastActivity'] as num).toInt(),
      subscriptions:
          (json['subscriptions'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      isAuthenticated: json['isAuthenticated'] as bool? ?? false,
      authToken: json['authToken'] as String?,
      userAgent: json['userAgent'] as String?,
    );

Map<String, dynamic> _$WebSocketClientInfoToJson(
  WebSocketClientInfo instance,
) => <String, dynamic>{
  'clientId': instance.clientId,
  'deviceName': instance.deviceName,
  'deviceType': instance.deviceType,
  'appVersion': instance.appVersion,
  'ipAddress': instance.ipAddress,
  'connectedAt': instance.connectedAt,
  'lastActivity': instance.lastActivity,
  'subscriptions': instance.subscriptions,
  'isAuthenticated': instance.isAuthenticated,
  'authToken': instance.authToken,
  'userAgent': instance.userAgent,
};
