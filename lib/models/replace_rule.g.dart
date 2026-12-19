// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'replace_rule.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ReplaceRule _$ReplaceRuleFromJson(Map<String, dynamic> json) =>
    ReplaceRule._internal(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      group: json['group'] as String?,
      pattern: json['pattern'] as String? ?? '',
      replacement: json['replacement'] as String? ?? '',
      scope: json['scope'] as String?,
      scopeTitle: json['scope_title'] as bool? ?? false,
      scopeContent: json['scope_content'] as bool? ?? true,
      excludeScope: json['exclude_scope'] as String?,
      isEnabled: json['is_enabled'] as bool? ?? true,
      isRegex: json['is_regex'] as bool? ?? true,
      timeoutMillisecond:
          (json['timeout_millisecond'] as num?)?.toInt() ?? 3000,
      order: (json['order'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$ReplaceRuleToJson(ReplaceRule instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'group': instance.group,
      'pattern': instance.pattern,
      'replacement': instance.replacement,
      'scope': instance.scope,
      'scope_title': instance.scopeTitle,
      'scope_content': instance.scopeContent,
      'exclude_scope': instance.excludeScope,
      'is_enabled': instance.isEnabled,
      'is_regex': instance.isRegex,
      'timeout_millisecond': instance.timeoutMillisecond,
      'order': instance.order,
    };
