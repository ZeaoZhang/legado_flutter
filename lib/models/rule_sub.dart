import 'package:json_annotation/json_annotation.dart';

part 'rule_sub.g.dart';

@JsonSerializable()
class RuleSub {
  // 订阅ID（主键）
  final int id;

  // 订阅名称
  final String name;

  // 订阅URL
  final String url;

  // 订阅类型（0: 书源, 1: RSS源, 2: 替换规则, 3: 其他）
  final int type;

  // 自定义排序
  @JsonKey(name: 'custom_order')
  final int customOrder;

  // 是否自动更新
  @JsonKey(name: 'auto_update')
  final bool autoUpdate;

  // 最后更新时间
  final int update;

  const RuleSub({
    required this.id,
    this.name = '',
    this.url = '',
    this.type = 0,
    this.customOrder = 0,
    this.autoUpdate = false,
    required this.update,
  });

  // 创建新订阅
  factory RuleSub.create({
    required String name,
    required String url,
    int type = 0,
    int customOrder = 0,
    bool autoUpdate = false,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return RuleSub(
      id: now,
      name: name,
      url: url,
      type: type,
      customOrder: customOrder,
      autoUpdate: autoUpdate,
      update: now,
    );
  }

  factory RuleSub.fromJson(Map<String, dynamic> json) =>
      _$RuleSubFromJson(json);

  Map<String, dynamic> toJson() => _$RuleSubToJson(this);

  RuleSub copyWith({
    int? id,
    String? name,
    String? url,
    int? type,
    int? customOrder,
    bool? autoUpdate,
    int? update,
  }) {
    return RuleSub(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      type: type ?? this.type,
      customOrder: customOrder ?? this.customOrder,
      autoUpdate: autoUpdate ?? this.autoUpdate,
      update: update ?? this.update,
    );
  }

  // 更新时间戳
  RuleSub updateTimestamp() {
    return copyWith(update: DateTime.now().millisecondsSinceEpoch);
  }

  // 获取更新时间的 DateTime 对象
  DateTime get updateDateTime => DateTime.fromMillisecondsSinceEpoch(update);

  // 获取格式化的更新时间
  String get formattedUpdateTime {
    final dateTime = updateDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // 获取类型名称
  String get typeName {
    switch (type) {
      case 0:
        return '书源';
      case 1:
        return 'RSS源';
      case 2:
        return '替换规则';
      case 3:
        return 'TXT目录规则';
      case 4:
        return 'HTTP TTS';
      case 5:
        return '字典规则';
      default:
        return '未知类型';
    }
  }

  // 检查是否需要更新（超过24小时）
  bool needsUpdate() {
    if (!autoUpdate) return false;
    final now = DateTime.now();
    final diff = now.difference(updateDateTime);
    return diff.inHours >= 24;
  }

  // 检查URL是否有效
  bool get hasValidUrl {
    if (url.isEmpty) return false;
    try {
      final uri = Uri.parse(url);
      return uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https');
    } catch (e) {
      return false;
    }
  }

  @override
  String toString() {
    return 'RuleSub(id: $id, name: $name, type: $typeName)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RuleSub && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
