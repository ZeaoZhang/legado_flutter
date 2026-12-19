import 'package:json_annotation/json_annotation.dart';

part 'txt_toc_rule.g.dart';

@JsonSerializable()
class TxtTocRule {
  // ID（主键）
  final int id;

  // 名称
  final String name;

  // 规则
  final String rule;

  // 是否启用
  final bool enable;

  // 序号
  @JsonKey(name: 'serial_number')
  final int serialNumber;

  const TxtTocRule({
    required this.id,
    this.name = '',
    this.rule = '',
    this.enable = true,
    this.serialNumber = 0,
  });

  // 创建新TxtTocRule的便利构造函数
  factory TxtTocRule.create({
    required String name,
    required String rule,
    bool enable = true,
    int serialNumber = 0,
  }) {
    return TxtTocRule(
      id: DateTime.now().millisecondsSinceEpoch,
      name: name,
      rule: rule,
      enable: enable,
      serialNumber: serialNumber,
    );
  }

  factory TxtTocRule.fromJson(Map<String, dynamic> json) =>
      _$TxtTocRuleFromJson(json);

  Map<String, dynamic> toJson() => _$TxtTocRuleToJson(this);

  TxtTocRule copyWith({
    int? id,
    String? name,
    String? rule,
    bool? enable,
    int? serialNumber,
  }) {
    return TxtTocRule(
      id: id ?? this.id,
      name: name ?? this.name,
      rule: rule ?? this.rule,
      enable: enable ?? this.enable,
      serialNumber: serialNumber ?? this.serialNumber,
    );
  }

  // 检查规则是否有效
  bool get isValid => name.isNotEmpty && rule.isNotEmpty;

  // 获取显示名称
  String get displayName => enable ? name : '$name (已禁用)';

  @override
  String toString() {
    return 'TxtTocRule(id: $id, name: $name, enable: $enable)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TxtTocRule && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
