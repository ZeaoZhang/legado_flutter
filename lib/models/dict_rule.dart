import 'package:json_annotation/json_annotation.dart';

part 'dict_rule.g.dart';

/// Dictionary rule model matching Android implementation
/// Used for word lookup in multiple dictionary sources
@JsonSerializable()
class DictRule {
  // Name (primary key)
  final String name;

  // URL rule with ${key} placeholder for search word
  @JsonKey(name: 'url_rule')
  final String urlRule;

  // Show rule for extracting content from response (optional)
  // If empty, returns raw response
  @JsonKey(name: 'show_rule')
  final String showRule;

  // Whether enabled
  final bool enabled;

  // Sort order number
  @JsonKey(name: 'sort_number')
  final int sortNumber;

  // Last update timestamp
  @JsonKey(name: 'last_update_time')
  final int lastUpdateTime;

  const DictRule({
    required this.name,
    this.urlRule = '',
    this.showRule = '',
    this.enabled = true,
    this.sortNumber = 0,
    this.lastUpdateTime = 0,
  });

  /// Create a new DictRule
  factory DictRule.create({
    required String name,
    required String urlRule,
    String showRule = '',
    bool enabled = true,
    int sortNumber = 0,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return DictRule(
      name: name,
      urlRule: urlRule,
      showRule: showRule,
      enabled: enabled,
      sortNumber: sortNumber,
      lastUpdateTime: now,
    );
  }

  factory DictRule.fromJson(Map<String, dynamic> json) =>
      _$DictRuleFromJson(json);

  Map<String, dynamic> toJson() => _$DictRuleToJson(this);

  DictRule copyWith({
    String? name,
    String? urlRule,
    String? showRule,
    bool? enabled,
    int? sortNumber,
    int? lastUpdateTime,
  }) {
    return DictRule(
      name: name ?? this.name,
      urlRule: urlRule ?? this.urlRule,
      showRule: showRule ?? this.showRule,
      enabled: enabled ?? this.enabled,
      sortNumber: sortNumber ?? this.sortNumber,
      lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
    );
  }

  /// Update last update time
  DictRule updateLastUpdateTime() {
    return copyWith(lastUpdateTime: DateTime.now().millisecondsSinceEpoch);
  }

  /// Get last update time as DateTime
  DateTime get lastUpdateDateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastUpdateTime);

  /// Get formatted last update time
  String get formattedLastUpdateTime {
    if (lastUpdateTime == 0) {
      return '从未更新';
    }

    final dateTime = lastUpdateDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  /// Check if rule is valid
  bool get isValid => name.isNotEmpty && urlRule.isNotEmpty;

  /// Get display name
  String get displayName => enabled ? name : '$name (已禁用)';

  @override
  String toString() {
    return 'DictRule(name: $name, enabled: $enabled, sortNumber: $sortNumber)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DictRule && other.name == name;
  }

  @override
  int get hashCode => name.hashCode;
}
