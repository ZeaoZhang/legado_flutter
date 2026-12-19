import 'package:json_annotation/json_annotation.dart';

part 'auto_scroll_config.g.dart';

/// 自动滚动配置
///
/// 管理自动翻页和滚动阅读的配置
@JsonSerializable()
class AutoScrollConfig {
  /// 是否启用自动滚动
  @JsonKey(name: 'enabled')
  final bool enabled;

  /// 滚动速度（秒/页）
  /// 值越小，滚动越快
  @JsonKey(name: 'speed')
  final double speed;

  /// 滚动模式
  /// 0: 翻页模式（到达页底时翻页）
  /// 1: 平滑滚动（连续滚动，无翻页）
  @JsonKey(name: 'mode')
  final int mode;

  /// 是否在章节末尾自动进入下一章
  @JsonKey(name: 'auto_next_chapter')
  final bool autoNextChapter;

  /// 暂停时长（秒）
  /// 在翻页或切换章节后的暂停时间
  @JsonKey(name: 'pause_duration')
  final double pauseDuration;

  const AutoScrollConfig({
    this.enabled = false,
    this.speed = 5.0,
    this.mode = 0,
    this.autoNextChapter = true,
    this.pauseDuration = 1.0,
  });

  /// 从 JSON 反序列化
  factory AutoScrollConfig.fromJson(Map<String, dynamic> json) =>
      _$AutoScrollConfigFromJson(json);

  /// 序列化为 JSON
  Map<String, dynamic> toJson() => _$AutoScrollConfigToJson(this);

  /// 复制并修改配置
  AutoScrollConfig copyWith({
    bool? enabled,
    double? speed,
    int? mode,
    bool? autoNextChapter,
    double? pauseDuration,
  }) {
    return AutoScrollConfig(
      enabled: enabled ?? this.enabled,
      speed: speed ?? this.speed,
      mode: mode ?? this.mode,
      autoNextChapter: autoNextChapter ?? this.autoNextChapter,
      pauseDuration: pauseDuration ?? this.pauseDuration,
    );
  }

  /// 是否是翻页模式
  bool get isPageMode => mode == 0;

  /// 是否是平滑滚动模式
  bool get isSmoothMode => mode == 1;

  /// 获取速度描述
  String get speedDescription {
    if (speed <= 2.0) return '非常快';
    if (speed <= 4.0) return '快';
    if (speed <= 6.0) return '中速';
    if (speed <= 8.0) return '慢';
    return '非常慢';
  }

  /// 默认配置
  static const AutoScrollConfig defaultConfig = AutoScrollConfig();
}
