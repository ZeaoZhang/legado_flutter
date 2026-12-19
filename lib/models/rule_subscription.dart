import 'package:json_annotation/json_annotation.dart';

part 'rule_subscription.g.dart';

/// 规则订阅类型枚举
enum RuleSubscriptionType {
  /// 书源订阅
  bookSource(0),

  /// RSS订阅
  rssSource(1),

  /// 替换规则订阅
  replaceRule(2),

  /// TTS订阅
  httpTts(3),

  /// 主题订阅
  theme(4);

  final int value;
  const RuleSubscriptionType(this.value);

  static RuleSubscriptionType fromValue(int value) {
    return RuleSubscriptionType.values.firstWhere(
      (type) => type.value == value,
      orElse: () => RuleSubscriptionType.bookSource,
    );
  }
}

/// 规则订阅模型
///
/// 用于管理各类规则的订阅源，支持自动更新
@JsonSerializable()
class RuleSubscription {
  /// 订阅ID (使用时间戳)
  final int id;

  /// 订阅名称
  final String name;

  /// 订阅URL
  final String url;

  /// 订阅类型 (0: 书源, 1: RSS, 2: 替换规则, 3: HTTP TTS, 4: 主题)
  @JsonKey(name: 'type')
  final int type;

  /// 自定义排序序号
  @JsonKey(name: 'custom_order')
  final int customOrder;

  /// 是否启用自动更新
  @JsonKey(name: 'auto_update', fromJson: _intToBool, toJson: _boolToInt)
  final bool autoUpdate;

  /// 更新间隔(小时), 默认24小时
  @JsonKey(name: 'update_interval')
  final int updateInterval;

  /// 最后更新时间戳
  @JsonKey(name: 'last_update')
  final int lastUpdate;

  /// 订阅源版本号
  final String? version;

  /// 订阅源包含的规则数量
  @JsonKey(name: 'rule_count')
  final int ruleCount;

  /// 订阅状态: 0-正常, 1-更新中, 2-失败
  final int status;

  /// 最后错误信息
  @JsonKey(name: 'last_error')
  final String? lastError;

  RuleSubscription({
    int? id,
    required this.name,
    required this.url,
    this.type = 0,
    this.customOrder = 0,
    this.autoUpdate = false,
    this.updateInterval = 24,
    int? lastUpdate,
    this.version,
    this.ruleCount = 0,
    this.status = 0,
    this.lastError,
  }) : id = id ?? DateTime.now().millisecondsSinceEpoch,
       lastUpdate = lastUpdate ?? DateTime.now().millisecondsSinceEpoch;

  /// 获取订阅类型枚举
  RuleSubscriptionType get typeEnum => RuleSubscriptionType.fromValue(type);

  /// 获取类型显示名称
  String get typeDisplayName {
    switch (typeEnum) {
      case RuleSubscriptionType.bookSource:
        return '书源';
      case RuleSubscriptionType.rssSource:
        return 'RSS';
      case RuleSubscriptionType.replaceRule:
        return '替换规则';
      case RuleSubscriptionType.httpTts:
        return 'HTTP TTS';
      case RuleSubscriptionType.theme:
        return '主题';
    }
  }

  /// 判断订阅类型是否已实现
  ///
  /// 当前已实现的类型：
  /// - 书源 (bookSource)
  /// - RSS (rssSource)
  ///
  /// 未实现的类型：
  /// - 替换规则 (replaceRule)
  /// - HTTP TTS (httpTts)
  /// - 主题 (theme)
  bool get isImplemented {
    switch (typeEnum) {
      case RuleSubscriptionType.bookSource:
      case RuleSubscriptionType.rssSource:
        return true;
      case RuleSubscriptionType.replaceRule:
      case RuleSubscriptionType.httpTts:
      case RuleSubscriptionType.theme:
        return false;
    }
  }

  /// 获取所有已实现的订阅类型
  static List<RuleSubscriptionType> getImplementedTypes() {
    return [RuleSubscriptionType.bookSource, RuleSubscriptionType.rssSource];
  }

  /// 判断指定类型是否已实现
  static bool isTypeImplemented(RuleSubscriptionType type) {
    return getImplementedTypes().contains(type);
  }

  /// 获取状态显示文本
  String get statusText {
    switch (status) {
      case 1:
        return '更新中';
      case 2:
        return '失败';
      default:
        return '正常';
    }
  }

  /// 判断是否需要更新 (根据更新间隔)
  bool get needsUpdate {
    if (!autoUpdate) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final intervalMs = updateInterval * 60 * 60 * 1000;
    return (now - lastUpdate) >= intervalMs;
  }

  /// 获取下次更新时间
  DateTime? get nextUpdateTime {
    if (!autoUpdate) return null;
    final intervalMs = updateInterval * 60 * 60 * 1000;
    return DateTime.fromMillisecondsSinceEpoch(lastUpdate + intervalMs);
  }

  /// 获取最后更新时间
  DateTime get lastUpdateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastUpdate);

  /// 创建副本并修改部分字段
  RuleSubscription copyWith({
    int? id,
    String? name,
    String? url,
    int? type,
    int? customOrder,
    bool? autoUpdate,
    int? updateInterval,
    int? lastUpdate,
    String? version,
    int? ruleCount,
    int? status,
    String? lastError,
  }) {
    return RuleSubscription(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      type: type ?? this.type,
      customOrder: customOrder ?? this.customOrder,
      autoUpdate: autoUpdate ?? this.autoUpdate,
      updateInterval: updateInterval ?? this.updateInterval,
      lastUpdate: lastUpdate ?? this.lastUpdate,
      version: version ?? this.version,
      ruleCount: ruleCount ?? this.ruleCount,
      status: status ?? this.status,
      lastError: lastError ?? this.lastError,
    );
  }

  factory RuleSubscription.fromJson(Map<String, dynamic> json) =>
      _$RuleSubscriptionFromJson(json);

  Map<String, dynamic> toJson() => _$RuleSubscriptionToJson(this);

  @override
  String toString() {
    return 'RuleSubscription(name: $name, url: $url, type: $typeDisplayName)';
  }

  // Helper functions for boolean conversion
  static bool _intToBool(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value is int) return value == 1;
    if (value is String) {
      final intValue = int.tryParse(value);
      return intValue == 1;
    }
    return false;
  }

  static int _boolToInt(bool value) => value ? 1 : 0;
}
