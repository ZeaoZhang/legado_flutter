// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'replace_rule_sync.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ReplaceRuleSync _$ReplaceRuleSyncFromJson(Map<String, dynamic> json) =>
    ReplaceRuleSync(
      syncVersion: (json['sync_version'] as num?)?.toInt() ?? 1,
      syncTime: (json['sync_time'] as num).toInt(),
      deviceId: json['device_id'] as String?,
      deviceName: json['device_name'] as String?,
      replaceRules: (json['replace_rules'] as List<dynamic>)
          .map((e) => ReplaceRule.fromJson(e as Map<String, dynamic>))
          .toList(),
      totalCount: (json['total_count'] as num).toInt(),
      enabledCount: (json['enabled_count'] as num).toInt(),
    );

Map<String, dynamic> _$ReplaceRuleSyncToJson(ReplaceRuleSync instance) =>
    <String, dynamic>{
      'sync_version': instance.syncVersion,
      'sync_time': instance.syncTime,
      'device_id': instance.deviceId,
      'device_name': instance.deviceName,
      'replace_rules': instance.replaceRules.map((e) => e.toJson()).toList(),
      'total_count': instance.totalCount,
      'enabled_count': instance.enabledCount,
    };

ReplaceRuleSyncConflict _$ReplaceRuleSyncConflictFromJson(
  Map<String, dynamic> json,
) => ReplaceRuleSyncConflict(
  ruleId: (json['rule_id'] as num).toInt(),
  localRule: json['local_rule'] == null
      ? null
      : ReplaceRule.fromJson(json['local_rule'] as Map<String, dynamic>),
  remoteRule: json['remote_rule'] == null
      ? null
      : ReplaceRule.fromJson(json['remote_rule'] as Map<String, dynamic>),
  conflictType: $enumDecode(_$RuleConflictTypeEnumMap, json['conflict_type']),
  resolution: $enumDecodeNullable(
    _$RuleConflictResolutionEnumMap,
    json['resolution'],
  ),
);

Map<String, dynamic> _$ReplaceRuleSyncConflictToJson(
  ReplaceRuleSyncConflict instance,
) => <String, dynamic>{
  'rule_id': instance.ruleId,
  'local_rule': instance.localRule?.toJson(),
  'remote_rule': instance.remoteRule?.toJson(),
  'conflict_type': _$RuleConflictTypeEnumMap[instance.conflictType]!,
  'resolution': _$RuleConflictResolutionEnumMap[instance.resolution],
};

const _$RuleConflictTypeEnumMap = {
  RuleConflictType.bothModified: 'both_modified',
  RuleConflictType.localOnly: 'local_only',
  RuleConflictType.remoteOnly: 'remote_only',
  RuleConflictType.patternMismatch: 'pattern_mismatch',
};

const _$RuleConflictResolutionEnumMap = {
  RuleConflictResolution.useLocal: 'use_local',
  RuleConflictResolution.useRemote: 'use_remote',
  RuleConflictResolution.merge: 'merge',
  RuleConflictResolution.skip: 'skip',
};
