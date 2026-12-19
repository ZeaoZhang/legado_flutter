// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rule_subscription.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RuleSubscription _$RuleSubscriptionFromJson(Map<String, dynamic> json) =>
    RuleSubscription(
      id: (json['id'] as num?)?.toInt(),
      name: json['name'] as String,
      url: json['url'] as String,
      type: (json['type'] as num?)?.toInt() ?? 0,
      customOrder: (json['custom_order'] as num?)?.toInt() ?? 0,
      autoUpdate: json['auto_update'] == null
          ? false
          : RuleSubscription._intToBool(json['auto_update']),
      updateInterval: (json['update_interval'] as num?)?.toInt() ?? 24,
      lastUpdate: (json['last_update'] as num?)?.toInt(),
      version: json['version'] as String?,
      ruleCount: (json['rule_count'] as num?)?.toInt() ?? 0,
      status: (json['status'] as num?)?.toInt() ?? 0,
      lastError: json['last_error'] as String?,
    );

Map<String, dynamic> _$RuleSubscriptionToJson(RuleSubscription instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'url': instance.url,
      'type': instance.type,
      'custom_order': instance.customOrder,
      'auto_update': RuleSubscription._boolToInt(instance.autoUpdate),
      'update_interval': instance.updateInterval,
      'last_update': instance.lastUpdate,
      'version': instance.version,
      'rule_count': instance.ruleCount,
      'status': instance.status,
      'last_error': instance.lastError,
    };
