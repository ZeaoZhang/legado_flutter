import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/replace_rule.dart';

part 'replace_rule_sync.g.dart';

/// Replace rule sync wrapper
/// Wraps replace rules with metadata for synchronization
@JsonSerializable()
class ReplaceRuleSync {
  // Sync metadata
  @JsonKey(name: 'sync_version')
  final int syncVersion;

  @JsonKey(name: 'sync_time')
  final int syncTime;

  @JsonKey(name: 'device_id')
  final String? deviceId;

  @JsonKey(name: 'device_name')
  final String? deviceName;

  // Replace rules
  @JsonKey(name: 'replace_rules')
  final List<ReplaceRule> replaceRules;

  // Statistics
  @JsonKey(name: 'total_count')
  final int totalCount;

  @JsonKey(name: 'enabled_count')
  final int enabledCount;

  const ReplaceRuleSync({
    this.syncVersion = 1,
    required this.syncTime,
    this.deviceId,
    this.deviceName,
    required this.replaceRules,
    required this.totalCount,
    required this.enabledCount,
  });

  factory ReplaceRuleSync.create({
    required List<ReplaceRule> replaceRules,
    String? deviceId,
    String? deviceName,
  }) {
    final enabledCount = replaceRules.where((r) => r.isEnabled).length;

    return ReplaceRuleSync(
      syncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      deviceName: deviceName,
      replaceRules: replaceRules,
      totalCount: replaceRules.length,
      enabledCount: enabledCount,
    );
  }

  factory ReplaceRuleSync.fromJson(Map<String, dynamic> json) =>
      _$ReplaceRuleSyncFromJson(json);

  Map<String, dynamic> toJson() => _$ReplaceRuleSyncToJson(this);

  ReplaceRuleSync copyWith({
    int? syncVersion,
    int? syncTime,
    String? deviceId,
    String? deviceName,
    List<ReplaceRule>? replaceRules,
    int? totalCount,
    int? enabledCount,
  }) {
    return ReplaceRuleSync(
      syncVersion: syncVersion ?? this.syncVersion,
      syncTime: syncTime ?? this.syncTime,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      replaceRules: replaceRules ?? this.replaceRules,
      totalCount: totalCount ?? this.totalCount,
      enabledCount: enabledCount ?? this.enabledCount,
    );
  }

  /// Get sync time as DateTime
  DateTime get syncDateTime => DateTime.fromMillisecondsSinceEpoch(syncTime);

  /// Get formatted sync time
  String get formattedSyncTime {
    final dt = syncDateTime;
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Get replace rules by ID (as a map for quick lookup)
  Map<int, ReplaceRule> get rulesById {
    return {for (var rule in replaceRules) rule.id: rule};
  }

  /// Get enabled rules
  List<ReplaceRule> get enabledRules =>
      replaceRules.where((r) => r.isEnabled).toList();

  /// Get disabled rules
  List<ReplaceRule> get disabledRules =>
      replaceRules.where((r) => !r.isEnabled).toList();

  /// Get rules by group
  List<ReplaceRule> getRulesByGroup(String group) {
    return replaceRules.where((r) {
      final ruleGroup = r.group;
      if (ruleGroup == null || ruleGroup.isEmpty) return false;
      return ruleGroup.split(',').map((g) => g.trim()).contains(group);
    }).toList();
  }

  /// Get rules by scope
  List<ReplaceRule> getRulesByScope({bool? scopeTitle, bool? scopeContent}) {
    return replaceRules.where((r) {
      if (scopeTitle != null && r.scopeTitle != scopeTitle) return false;
      if (scopeContent != null && r.scopeContent != scopeContent) return false;
      return true;
    }).toList();
  }

  @override
  String toString() {
    return 'ReplaceRuleSync(syncTime: $formattedSyncTime, totalCount: $totalCount, enabledCount: $enabledCount)';
  }
}

/// Replace rule sync conflict
@JsonSerializable()
class ReplaceRuleSyncConflict {
  // Rule ID (identifier)
  @JsonKey(name: 'rule_id')
  final int ruleId;

  // Local rule
  @JsonKey(name: 'local_rule')
  final ReplaceRule? localRule;

  // Remote rule
  @JsonKey(name: 'remote_rule')
  final ReplaceRule? remoteRule;

  // Conflict type
  @JsonKey(name: 'conflict_type')
  final RuleConflictType conflictType;

  // Resolution
  @JsonKey(name: 'resolution')
  final RuleConflictResolution? resolution;

  const ReplaceRuleSyncConflict({
    required this.ruleId,
    this.localRule,
    this.remoteRule,
    required this.conflictType,
    this.resolution,
  });

  factory ReplaceRuleSyncConflict.fromJson(Map<String, dynamic> json) =>
      _$ReplaceRuleSyncConflictFromJson(json);

  Map<String, dynamic> toJson() => _$ReplaceRuleSyncConflictToJson(this);

  ReplaceRuleSyncConflict copyWith({
    int? ruleId,
    ReplaceRule? localRule,
    ReplaceRule? remoteRule,
    RuleConflictType? conflictType,
    RuleConflictResolution? resolution,
  }) {
    return ReplaceRuleSyncConflict(
      ruleId: ruleId ?? this.ruleId,
      localRule: localRule ?? this.localRule,
      remoteRule: remoteRule ?? this.remoteRule,
      conflictType: conflictType ?? this.conflictType,
      resolution: resolution ?? this.resolution,
    );
  }

  /// Get rule name for display
  String get displayName {
    return localRule?.name ?? remoteRule?.name ?? 'Rule $ruleId';
  }

  /// Check if conflict is resolved
  bool get isResolved => resolution != null;

  /// Get resolved rule based on resolution
  ReplaceRule? get resolvedRule {
    switch (resolution) {
      case RuleConflictResolution.useLocal:
        return localRule;
      case RuleConflictResolution.useRemote:
        return remoteRule;
      case RuleConflictResolution.merge:
        // For replace rules, merge means use remote pattern but keep local settings
        if (localRule == null || remoteRule == null) {
          return localRule ?? remoteRule;
        }
        return localRule?.copyWith(
          pattern: remoteRule?.pattern ?? localRule?.pattern,
          replacement: remoteRule?.replacement ?? localRule?.replacement,
          isRegex: remoteRule?.isRegex ?? localRule?.isRegex,
        );
      case RuleConflictResolution.skip:
      case null:
        return null;
    }
  }

  @override
  String toString() {
    return 'ReplaceRuleSyncConflict(ruleId: $ruleId, type: $conflictType, resolved: $isResolved)';
  }
}

/// Rule conflict type enumeration
enum RuleConflictType {
  @JsonValue('both_modified')
  bothModified,

  @JsonValue('local_only')
  localOnly,

  @JsonValue('remote_only')
  remoteOnly,

  @JsonValue('pattern_mismatch')
  patternMismatch,
}

/// Rule conflict resolution enumeration
enum RuleConflictResolution {
  @JsonValue('use_local')
  useLocal,

  @JsonValue('use_remote')
  useRemote,

  @JsonValue('merge')
  merge,

  @JsonValue('skip')
  skip,
}
