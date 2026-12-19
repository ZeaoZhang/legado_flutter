import 'package:json_annotation/json_annotation.dart';

part 'read_book_config.g.dart';

@JsonSerializable()
class ReadBookConfig {
  // 配置名称
  final String name;

  // 字体大小
  @JsonKey(name: 'text_size')
  final int textSize;

  // 行间距
  @JsonKey(name: 'line_spacing')
  final double lineSpacing;

  // 段间距
  @JsonKey(name: 'paragraph_spacing')
  final double paragraphSpacing;

  // 左边距
  @JsonKey(name: 'padding_left')
  final double paddingLeft;

  // 右边距
  @JsonKey(name: 'padding_right')
  final double paddingRight;

  // 上边距
  @JsonKey(name: 'padding_top')
  final double paddingTop;

  // 下边距
  @JsonKey(name: 'padding_bottom')
  final double paddingBottom;

  // 背景色
  @JsonKey(name: 'bg_color')
  final int bgColor;

  // 文字颜色
  @JsonKey(name: 'text_color')
  final int textColor;

  // 字体路径
  @JsonKey(name: 'text_font')
  final String? textFont;

  // 文字加粗
  @JsonKey(name: 'text_bold')
  final bool textBold;

  // 页面动画
  @JsonKey(name: 'page_anim')
  final int pageAnim;

  // 是否显示标题
  @JsonKey(name: 'show_title')
  final bool showTitle;

  // 是否显示时间
  @JsonKey(name: 'show_time')
  final bool showTime;

  // 是否显示电池
  @JsonKey(name: 'show_battery')
  final bool showBattery;

  // 是否显示进度
  @JsonKey(name: 'show_progress')
  final bool showProgress;

  // 屏幕超时时间
  @JsonKey(name: 'screen_timeout')
  final int screenTimeout;

  const ReadBookConfig({
    this.name = '默认配置',
    this.textSize = 18,
    this.lineSpacing = 1.2,
    this.paragraphSpacing = 8.0,
    this.paddingLeft = 16.0,
    this.paddingRight = 16.0,
    this.paddingTop = 16.0,
    this.paddingBottom = 16.0,
    this.bgColor = 0xFFFBF7E8,
    this.textColor = 0xFF2B2B2B,
    this.textFont,
    this.textBold = false,
    this.pageAnim = 0,
    this.showTitle = true,
    this.showTime = true,
    this.showBattery = true,
    this.showProgress = true,
    this.screenTimeout = 0,
  });

  factory ReadBookConfig.fromJson(Map<String, dynamic> json) =>
      _$ReadBookConfigFromJson(json);

  Map<String, dynamic> toJson() => _$ReadBookConfigToJson(this);

  ReadBookConfig copyWith({
    String? name,
    int? textSize,
    double? lineSpacing,
    double? paragraphSpacing,
    double? paddingLeft,
    double? paddingRight,
    double? paddingTop,
    double? paddingBottom,
    int? bgColor,
    int? textColor,
    String? textFont,
    bool? textBold,
    int? pageAnim,
    bool? showTitle,
    bool? showTime,
    bool? showBattery,
    bool? showProgress,
    int? screenTimeout,
  }) {
    return ReadBookConfig(
      name: name ?? this.name,
      textSize: textSize ?? this.textSize,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      paddingLeft: paddingLeft ?? this.paddingLeft,
      paddingRight: paddingRight ?? this.paddingRight,
      paddingTop: paddingTop ?? this.paddingTop,
      paddingBottom: paddingBottom ?? this.paddingBottom,
      bgColor: bgColor ?? this.bgColor,
      textColor: textColor ?? this.textColor,
      textFont: textFont ?? this.textFont,
      textBold: textBold ?? this.textBold,
      pageAnim: pageAnim ?? this.pageAnim,
      showTitle: showTitle ?? this.showTitle,
      showTime: showTime ?? this.showTime,
      showBattery: showBattery ?? this.showBattery,
      showProgress: showProgress ?? this.showProgress,
      screenTimeout: screenTimeout ?? this.screenTimeout,
    );
  }

  // 获取页面动画类型名称
  String get pageAnimName {
    switch (pageAnim) {
      case 0:
        return '覆盖';
      case 1:
        return '仿真';
      case 2:
        return '滑动';
      case 3:
        return '滚动';
      case 4:
        return '无动画';
      default:
        return '未知';
    }
  }

  // 检查是否使用自定义字体
  bool get hasCustomFont => textFont != null && textFont!.isNotEmpty;

  // 获取屏幕超时描述
  String get screenTimeoutDescription {
    if (screenTimeout == 0) {
      return '跟随系统';
    }
    return '$screenTimeout分钟';
  }

  // 预设配置
  static const ReadBookConfig dayMode = ReadBookConfig(
    name: '日间模式',
    bgColor: 0xFFFBF7E8,
    textColor: 0xFF2B2B2B,
  );

  static const ReadBookConfig nightMode = ReadBookConfig(
    name: '夜间模式',
    bgColor: 0xFF1F1F1F,
    textColor: 0xFFBBBBBB,
  );

  static const ReadBookConfig paperMode = ReadBookConfig(
    name: '护眼模式',
    bgColor: 0xFFCCE8CF,
    textColor: 0xFF333333,
  );

  @override
  String toString() {
    return 'ReadBookConfig(name: $name, textSize: $textSize)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReadBookConfig && other.name == name;
  }

  @override
  int get hashCode => name.hashCode;
}
